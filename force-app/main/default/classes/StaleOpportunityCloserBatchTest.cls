@IsTest
private class StaleOpportunityCloserBatchTest {

    private static final Integer STALE_COUNT = 200;

    /** An open stage from this org's own setup, so the test works in any org. */
    private static String openStage() {
        return [
            SELECT ApiName FROM OpportunityStage
             WHERE IsActive = true AND IsClosed = false
             ORDER BY SortOrder LIMIT 1
        ].ApiName;
    }

    @TestSetup
    static void setup() {
        Account customer = new Account(Name = 'Batch Test Customer');
        insert customer;

        String stage = openStage();
        List<Opportunity> opportunities = new List<Opportunity>();
        for (Integer i = 0; i < STALE_COUNT; i++) {
            opportunities.add(new Opportunity(
                Name = 'Stale ' + i, AccountId = customer.Id,
                StageName = stage, CloseDate = Date.today().addDays(-120)));
        }
        opportunities.add(new Opportunity(
            Name = 'Recent', AccountId = customer.Id,
            StageName = stage, CloseDate = Date.today().addDays(-10)));
        insert opportunities;
    }

    @IsTest
    static void batch_closesOnlyStaleOpportunities() {
        Test.startTest();
        Database.executeBatch(new StaleOpportunityCloserBatch(90), 200);
        Test.stopTest();

        Assert.areEqual(STALE_COUNT,
            [SELECT COUNT() FROM Opportunity WHERE Name LIKE 'Stale %' AND IsClosed = true AND IsWon = false]);
        Assert.areEqual(1,
            [SELECT COUNT() FROM Opportunity WHERE Name = 'Recent' AND IsClosed = false],
            'Opportunities inside the window must stay open');
    }

    @IsTest
    static void batch_countsResultsAcrossChunks() {
        StaleOpportunityCloserBatch job = new StaleOpportunityCloserBatch(90);
        job.start(null);
        List<Opportunity> scope = [SELECT Id, StageName FROM Opportunity WHERE Name LIKE 'Stale %' LIMIT 50];

        Test.startTest();
        job.execute(null, scope);
        job.finish(null);
        Test.stopTest();

        Assert.areEqual(50, job.closedCount);
        Assert.areEqual(0, job.failedCount);
    }

    @IsTest
    static void findLostStage_returnsClosedLostStage() {
        String stage = StaleOpportunityCloserBatch.findLostStage();
        Assert.isNotNull(stage);
        Assert.areEqual(1, [
            SELECT COUNT() FROM OpportunityStage
             WHERE ApiName = :stage AND IsClosed = true AND IsWon = false
        ]);
    }

    @IsTest
    static void schedule_queuesTheBatch() {
        Test.startTest();
        String jobId = System.schedule('Close stale opportunities test', '0 0 2 * * ?', new StaleOpportunityCloserBatch(90));
        Test.stopTest();

        Assert.isNotNull(jobId);
        Assert.areEqual(1, [SELECT COUNT() FROM CronTrigger WHERE Id = :jobId]);
    }
}
