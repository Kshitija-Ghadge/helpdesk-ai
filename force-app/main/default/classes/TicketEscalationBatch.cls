/**
 * Escalates open Ticket__c records that are past their Due_Date__c and not yet escalated.
 * Each qualifying ticket gets Escalated__c = true, Escalated_On__c = now, and is reassigned to the
 * Escalation queue. Resolved and Closed tickets are never selected.
 *
 * Runs as a Database.Batchable in chunks of 200 and as a Schedulable, which only starts the batch.
 * The job runs as the user who schedules it, so that user needs edit access to Escalated__c and
 * Escalated_On__c (for example through the Support_Manager permission set).
 */
public with sharing class TicketEscalationBatch implements Database.Batchable<SObject>, Database.Stateful, Schedulable {
    /** Records per execute() chunk. */
    public static final Integer BATCH_SIZE = 200;

    @TestVisible
    private static final String ESCALATION_QUEUE_DEVELOPER_NAME = 'Escalation';
    @TestVisible
    private static final List<String> CLOSED_STATUSES = new List<String>{ 'Resolved', 'Closed' };

    private Id escalationQueueId;
    private Boolean queueLookupDone = false;

    /** Tickets successfully escalated across all chunks. */
    public Integer escalatedCount { get; private set; }
    /** Tickets that could not be escalated across all chunks. */
    public Integer failedCount { get; private set; }

    /**
     * Creates a batch with zeroed counters.
     */
    public TicketEscalationBatch() {
        escalatedCount = 0;
        failedCount = 0;
    }

    /**
     * Selects open, overdue, not-yet-escalated tickets.
     *
     * @param context Batch context supplied by the platform
     * @return Query locator over the tickets to escalate
     */
    public Database.QueryLocator start(Database.BatchableContext context) {
        Datetime cutoff = Datetime.now();
        return Database.getQueryLocator(
            [
                SELECT Id, Status__c, Due_Date__c, Escalated__c, Escalated_On__c, OwnerId
                FROM Ticket__c
                WHERE Status__c NOT IN :CLOSED_STATUSES
                AND Due_Date__c < :cutoff
                AND Escalated__c = FALSE
                WITH USER_MODE
            ]
        );
    }

    /**
     * Escalates one chunk of tickets. Failures on individual records do not stop the chunk.
     *
     * @param context Batch context supplied by the platform
     * @param scope The tickets in this chunk
     */
    public void execute(Database.BatchableContext context, List<Ticket__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        Id queueId = getEscalationQueueId();
        if (queueId == null) {
            failedCount += scope.size();
            return;
        }

        Datetime escalatedOn = Datetime.now();
        List<Ticket__c> ticketsToUpdate = new List<Ticket__c>();
        for (Ticket__c ticket : scope) {
            ticket.Escalated__c = true;
            ticket.Escalated_On__c = escalatedOn;
            ticket.OwnerId = queueId;
            ticketsToUpdate.add(ticket);
        }

        List<Database.SaveResult> results = Database.update(ticketsToUpdate, false, AccessLevel.USER_MODE);
        for (Database.SaveResult result : results) {
            if (result.isSuccess()) {
                escalatedCount++;
            } else {
                failedCount++;
            }
        }
    }

    /**
     * Writes a one-line summary of the run.
     *
     * @param context Batch context supplied by the platform
     */
    public void finish(Database.BatchableContext context) {
        System.debug(
            LoggingLevel.INFO,
            'TicketEscalationBatch finished. Escalated: ' + escalatedCount + ', failed: ' + failedCount
        );
    }

    /**
     * Starts the batch. Schedule this class to run it on a timetable.
     *
     * @param context Schedulable context supplied by the platform
     */
    public void execute(SchedulableContext context) {
        Database.executeBatch(new TicketEscalationBatch(), BATCH_SIZE);
    }

    private Id getEscalationQueueId() {
        if (!queueLookupDone) {
            List<Group> queues = [
                SELECT Id
                FROM Group
                WHERE Type = 'Queue' AND DeveloperName = :ESCALATION_QUEUE_DEVELOPER_NAME
                WITH USER_MODE
                LIMIT 1
            ];
            escalationQueueId = queues.isEmpty() ? null : queues[0].Id;
            queueLookupDone = true;
        }
        return escalationQueueId;
    }
}
