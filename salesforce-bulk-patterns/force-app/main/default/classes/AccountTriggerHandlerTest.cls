@IsTest
private class AccountTriggerHandlerTest {

    private static final Integer RECORD_COUNT = 200;

    @TestSetup
    static void setup() {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < RECORD_COUNT; i++) {
            accounts.add(new Account(Name = 'Bulk Account ' + i, BillingCity = 'Old City'));
        }
        insert accounts;

        List<Contact> contacts = new List<Contact>();
        for (Account record : accounts) {
            contacts.add(new Contact(LastName = 'Contact of ' + record.Name, AccountId = record.Id));
        }
        insert contacts;
    }

    @IsTest
    static void bulkAddressChange_updatesAllContacts_withFewQueries() {
        List<Account> accounts = [SELECT Id FROM Account];
        for (Account record : accounts) {
            record.BillingStreet = '1 Market St';
            record.BillingCity = 'Kyiv';
            record.BillingCountry = 'Ukraine';
        }

        Test.startTest();
        update accounts;
        Integer queriesUsed = Limits.getQueries();
        Integer dmlUsed = Limits.getDmlStatements();
        Test.stopTest();

        // 200 Accounts, but only one query and two DML statements (Accounts + Contacts).
        Assert.isTrue(queriesUsed <= 2, 'Expected at most 2 queries, used ' + queriesUsed);
        Assert.isTrue(dmlUsed <= 2, 'Expected at most 2 DML statements, used ' + dmlUsed);

        Integer synced = [SELECT COUNT() FROM Contact WHERE MailingCity = 'Kyiv' AND MailingCountry = 'Ukraine'];
        Assert.areEqual(RECORD_COUNT, synced, 'Every Contact should get the new address');
    }

    @IsTest
    static void unrelatedChange_doesNotTouchContacts() {
        List<Account> accounts = [SELECT Id FROM Account];
        for (Account record : accounts) {
            record.Description = 'No address change';
        }

        Test.startTest();
        update accounts;
        Integer dmlUsed = Limits.getDmlStatements();
        Test.stopTest();

        Assert.areEqual(1, dmlUsed, 'Only the Account update itself should run');
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE MailingCity != null]);
    }

    @IsTest
    static void bypass_skipsAllLogic() {
        Account record = [SELECT Id FROM Account LIMIT 1];
        record.BillingCity = 'Lviv';

        Test.startTest();
        AccountTriggerHandler.bypass = true;
        update record;
        AccountTriggerHandler.bypass = false;
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE MailingCity = 'Lviv']);
    }

    @IsTest
    static void insert_normalizesNameAndWebsite() {
        Account record = new Account(Name = '  Acme    Corp ', Website = ' WWW.ACME.COM ');

        Test.startTest();
        insert record;
        Test.stopTest();

        Account saved = [SELECT Name, Website FROM Account WHERE Id = :record.Id];
        Assert.areEqual('Acme Corp', saved.Name);
        Assert.areEqual('www.acme.com', saved.Website);
    }

    @IsTest
    static void billingAddressChanged_detectsEachField() {
        Account before = new Account(BillingCity = 'A');
        Assert.isFalse(AccountTriggerHandler.billingAddressChanged(new Account(BillingCity = 'A'), before));
        Assert.isTrue(AccountTriggerHandler.billingAddressChanged(new Account(BillingCity = 'B'), before));
        Assert.isTrue(AccountTriggerHandler.billingAddressChanged(new Account(BillingCity = 'A', BillingPostalCode = '01001'), before));
    }
}
