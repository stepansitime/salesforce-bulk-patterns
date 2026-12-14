# Salesforce Bulk Patterns

Bulk-safe Apex you can copy into real projects: a trigger that handles 200 records with one query and one DML, and a Batch Apex job for millions of records, both with tests that prove it.

Uses only **standard objects** (Account, Contact, Opportunity), so it deploys to any org with no setup.

## What's inside

| File | Pattern |
|---|---|
| `AccountTrigger` + `AccountTriggerHandler` | One trigger per object, logic in a handler, change detection with `Trigger.oldMap`, one query + one DML for any number of records, recursion guard, bypass switch |
| `StaleOpportunityCloserBatch` | Batch Apex with a `QueryLocator`, partial-success DML, `Database.Stateful` counters across chunks, and a built-in scheduler |
| `AccountTriggerHandlerTest` | Updates **200 Accounts** at once and asserts the number of queries and DML statements stays flat |
| `StaleOpportunityCloserBatchTest` | Runs the batch over **200 Opportunities** and checks only the right ones are closed |

## The rules, with examples

### 1. Never query inside a loop

```apex
// ❌ One query per record: fails at 101 records (SOQL limit 100)
for (Account acc : Trigger.new) {
    List<Contact> contacts = [SELECT Id FROM Contact WHERE AccountId = :acc.Id];
}

// ✅ One query for all records
Set<Id> accountIds = Trigger.newMap.keySet();
List<Contact> contacts = [SELECT Id, AccountId FROM Contact WHERE AccountId IN :accountIds];
```

### 2. Never run DML inside a loop

```apex
// ❌ One DML per record: fails at 151 records (DML limit 150)
for (Contact c : contacts) {
    c.MailingCity = 'Kyiv';
    update c;
}

// ✅ Change records in memory, then one DML
for (Contact c : contacts) {
    c.MailingCity = 'Kyiv';
}
update contacts;
```

### 3. Use maps to connect parent and child records

```apex
Map<Id, Account> accountsById = new Map<Id, Account>(accounts);
for (Contact c : contacts) {
    Account parent = accountsById.get(c.AccountId);
    c.MailingCity = parent.BillingCity;
}
```

### 4. Only work on records that actually changed

```apex
for (Account acc : Trigger.new) {
    Account old = Trigger.oldMap.get(acc.Id);
    if (acc.BillingCity != old.BillingCity) {
        changed.add(acc);
    }
}
```

This avoids needless queries, DML and cascades of other automation.

### 5. In before triggers, just change the record

```apex
// No DML needed: Salesforce saves Trigger.new after the before trigger
for (Account acc : Trigger.new) {
    acc.Name = acc.Name.normalizeSpace();
}
```

### 6. Let good records save when some fail

```apex
List<Database.SaveResult> results = Database.update(records, false);
for (Integer i = 0; i < results.size(); i++) {
    if (!results[i].isSuccess()) {
        // log records[i].Id and results[i].getErrors()[0].getMessage()
    }
}
```

### 7. Use Batch Apex for large volumes

A `QueryLocator` can return up to 50 million records. Salesforce splits them into chunks (200 by default), and every chunk gets fresh governor limits.

```apex
Database.executeBatch(new StaleOpportunityCloserBatch(90), 200);
System.schedule('Close stale opportunities', '0 0 2 * * ?', new StaleOpportunityCloserBatch(90));
```

## Deploy and run the tests

```bash
sf org login web --alias my-org
sf project deploy start --target-org my-org
sf apex run test --class-names AccountTriggerHandlerTest StaleOpportunityCloserBatchTest --result-format human --target-org my-org
```

The tests use your org's own Opportunity stages, so they work with custom sales processes. The query and DML count checks assume no other automation runs on Account or Contact; in an org with existing triggers or flows on those objects, adjust the expected numbers.

## Notes

- `StaleOpportunityCloserBatch` finds the closed-lost stage from your org's setup instead of hard-coding "Closed Lost".
- Set `AccountTriggerHandler.bypass = true` in Apex to skip the handler during data migrations.

## License

MIT. See [LICENSE](LICENSE).

---

Built by **[Secret Agent 24](https://secretagent24.com)**: Salesforce consulting, development and AI integrations.

*Salesforce and Apex are trademarks of Salesforce, Inc. This project is independent and not affiliated with Salesforce.*
