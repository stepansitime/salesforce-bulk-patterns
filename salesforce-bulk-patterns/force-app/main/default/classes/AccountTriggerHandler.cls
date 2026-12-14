/**
 * AccountTriggerHandler
 *
 * Bulk-safe trigger logic for Account. Works the same for 1 record or 200:
 * - before insert / update: cleans up Name and Website (no queries, no DML)
 * - after update: when the billing address changes, copies it to the
 *   mailing address of related Contacts with ONE query and ONE update
 *
 * Patterns shown:
 * - collect Ids first, query once, use a Map, update once
 * - compare with Trigger.oldMap so work runs only for records that changed
 * - static guard so the logic does not run twice in the same transaction
 * - a switch to turn the trigger off for data loads
 */
public with sharing class AccountTriggerHandler {

    /** Ids already processed in this transaction (recursion guard). */
    @TestVisible
    private static Set<Id> processedIds = new Set<Id>();

    /** Set to true to skip this handler, for example during a data migration. */
    public static Boolean bypass = false;

    public static void run() {
        if (bypass) {
            return;
        }
        if (Trigger.isBefore && (Trigger.isInsert || Trigger.isUpdate)) {
            normalize((List<Account>) Trigger.new);
        }
        if (Trigger.isAfter && Trigger.isUpdate) {
            syncContactAddresses((List<Account>) Trigger.new, (Map<Id, Account>) Trigger.oldMap);
        }
    }

    /**
     * Before trigger: change the records in memory. No DML needed, Salesforce saves them.
     */
    @TestVisible
    private static void normalize(List<Account> accounts) {
        for (Account record : accounts) {
            if (record.Name != null) {
                record.Name = record.Name.normalizeSpace();
            }
            if (record.Website != null) {
                record.Website = record.Website.trim().toLowerCase();
            }
        }
    }

    /**
     * After trigger: copy a changed billing address to the Contacts of each Account.
     */
    @TestVisible
    private static void syncContactAddresses(List<Account> accounts, Map<Id, Account> oldMap) {
        // 1. Collect only the Accounts whose billing address really changed.
        Map<Id, Account> changed = new Map<Id, Account>();
        for (Account record : accounts) {
            if (processedIds.contains(record.Id)) {
                continue;
            }
            if (billingAddressChanged(record, oldMap.get(record.Id))) {
                changed.put(record.Id, record);
                processedIds.add(record.Id);
            }
        }
        if (changed.isEmpty()) {
            return;
        }

        // 2. One query for all related Contacts, never a query inside the loop.
        List<Contact> contacts = [
            SELECT Id, AccountId
              FROM Contact
             WHERE AccountId IN :changed.keySet()
              WITH USER_MODE
        ];

        // 3. Change the records in memory.
        for (Contact person : contacts) {
            Account parent = changed.get(person.AccountId);
            person.MailingStreet = parent.BillingStreet;
            person.MailingCity = parent.BillingCity;
            person.MailingState = parent.BillingState;
            person.MailingPostalCode = parent.BillingPostalCode;
            person.MailingCountry = parent.BillingCountry;
        }

        // 4. One DML statement for all of them.
        if (!contacts.isEmpty()) {
            Database.update(contacts, true, AccessLevel.USER_MODE);
        }
    }

    @TestVisible
    private static Boolean billingAddressChanged(Account current, Account previous) {
        return current.BillingStreet != previous.BillingStreet
            || current.BillingCity != previous.BillingCity
            || current.BillingState != previous.BillingState
            || current.BillingPostalCode != previous.BillingPostalCode
            || current.BillingCountry != previous.BillingCountry;
    }
}
