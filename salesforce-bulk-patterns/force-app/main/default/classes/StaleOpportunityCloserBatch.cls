/**
 * StaleOpportunityCloserBatch
 *
 * Batch Apex that closes open Opportunities whose Close Date is long past.
 * Handles any volume (up to 50 million records with a QueryLocator).
 *
 * Patterns shown:
 * - QueryLocator in start() for large data volumes
 * - partial success: one bad record does not fail the whole chunk
 * - Database.Stateful to count results across all chunks
 * - Schedulable in the same class, so one line schedules it
 *
 *   Database.executeBatch(new StaleOpportunityCloserBatch(90), 200);
 *   System.schedule('Close stale opportunities', '0 0 2 * * ?', new StaleOpportunityCloserBatch(90));
 */
public with sharing class StaleOpportunityCloserBatch
        implements Database.Batchable<SObject>, Database.Stateful, Schedulable {

    private static final Integer MAX_ERRORS_KEPT = 20;

    private final Integer daysOverdue;
    private String lostStage;

    // Kept between chunks because the class is Database.Stateful.
    @TestVisible private Integer closedCount = 0;
    @TestVisible private Integer failedCount = 0;
    @TestVisible private List<String> errors = new List<String>();

    public StaleOpportunityCloserBatch(Integer daysOverdue) {
        this.daysOverdue = (daysOverdue == null || daysOverdue < 0) ? 90 : daysOverdue;
    }

    /** Schedulable entry point: starts the batch with chunks of 200 records. */
    public void execute(SchedulableContext context) {
        Database.executeBatch(new StaleOpportunityCloserBatch(daysOverdue), 200);
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        lostStage = findLostStage();
        Date cutoff = Date.today().addDays(-daysOverdue);
        return Database.getQueryLocator([
            SELECT Id, Name, StageName
              FROM Opportunity
             WHERE IsClosed = false
               AND CloseDate < :cutoff
        ]);
    }

    public void execute(Database.BatchableContext context, List<Opportunity> scope) {
        if (lostStage == null) {
            return;
        }
        for (Opportunity record : scope) {
            record.StageName = lostStage;
        }

        // allOrNone = false: save what can be saved, collect the errors.
        List<Database.SaveResult> results = Database.update(scope, false);
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                closedCount++;
            } else {
                failedCount++;
                if (errors.size() < MAX_ERRORS_KEPT) {
                    errors.add(scope[i].Id + ': ' + results[i].getErrors()[0].getMessage());
                }
            }
        }
    }

    public void finish(Database.BatchableContext context) {
        String summary = 'StaleOpportunityCloserBatch finished. Closed: ' + closedCount + ', failed: ' + failedCount;
        if (lostStage == null) {
            summary = 'StaleOpportunityCloserBatch skipped: no active closed-lost stage found.';
        }
        System.debug(LoggingLevel.INFO, summary);
        for (String error : errors) {
            System.debug(LoggingLevel.WARN, error);
        }
    }

    /**
     * Reads the closed-lost stage from the org's own setup instead of hard-coding "Closed Lost".
     */
    @TestVisible
    private static String findLostStage() {
        List<OpportunityStage> stages = [
            SELECT ApiName
              FROM OpportunityStage
             WHERE IsActive = true AND IsClosed = true AND IsWon = false
             ORDER BY SortOrder
             LIMIT 1
        ];
        return stages.isEmpty() ? null : stages[0].ApiName;
    }
}
