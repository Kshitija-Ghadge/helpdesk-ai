/**
 * Tests TicketEscalationBatch selection, escalation updates and scheduling entry point. Every test
 * runs as a user holding Support_Manager so field-level security is enforced realistically.
 */
@IsTest
private class TicketEscalationBatchTest {
    private static final String MANAGER_ALIAS = 'hdesc';

    @TestSetup
    static void setupTestData() {
        TicketTestDataFactory.createUserWithPermissionSet(MANAGER_ALIAS, 'Support_Manager');
    }

    private static User getManagerUser() {
        return [SELECT Id FROM User WHERE Alias = :MANAGER_ALIAS LIMIT 1];
    }

    private static Id getEscalationQueueId() {
        return [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = 'Escalation' LIMIT 1].Id;
    }

    /**
     * Inserts tickets (the trigger sets a future due date) then moves their due date into the past.
     */
    private static List<Ticket__c> createOverdueTickets(Integer count) {
        Id customerId = TicketTestDataFactory.createCustomers(1, true)[0].Id;
        List<Ticket__c> tickets = TicketTestDataFactory.createTickets(count, customerId, 'Low', true);
        for (Ticket__c ticket : tickets) {
            ticket.Due_Date__c = Datetime.now().addDays(-2);
        }
        update tickets;
        return tickets;
    }

    private static Ticket__c reload(Id ticketId) {
        return [
            SELECT Id, OwnerId, Escalated__c, Escalated_On__c, Is_Overdue__c, Status__c
            FROM Ticket__c
            WHERE Id = :ticketId
        ];
    }

    @IsTest
    static void shouldEscalateTicket_WhenOpenAndOverdue() {
        System.runAs(getManagerUser()) {
            // Given
            Ticket__c ticket = createOverdueTickets(1)[0];
            Datetime beforeRun = Datetime.now().addSeconds(-1);

            // When
            Test.startTest();
            Database.executeBatch(new TicketEscalationBatch(), TicketEscalationBatch.BATCH_SIZE);
            Test.stopTest();

            // Then
            Ticket__c saved = reload(ticket.Id);
            Assert.isTrue(saved.Escalated__c, 'Ticket should be marked escalated');
            Assert.isNotNull(saved.Escalated_On__c, 'Escalated On should be stamped');
            Assert.isTrue(saved.Escalated_On__c >= beforeRun, 'Escalated On should be the run time');
            Assert.areEqual(getEscalationQueueId(), saved.OwnerId, 'Owner should be the Escalation queue');
            Assert.isTrue(saved.Is_Overdue__c, 'The Overdue formula stays true while the ticket is open and late');
        }
    }

    @IsTest
    static void shouldEscalateAll200Tickets_WhenFullChunkIsOverdue() {
        System.runAs(getManagerUser()) {
            // Given
            createOverdueTickets(200);

            // When
            Test.startTest();
            TicketEscalationBatch batch = new TicketEscalationBatch();
            Database.executeBatch(batch, TicketEscalationBatch.BATCH_SIZE);
            Test.stopTest();

            // Then
            Assert.areEqual(
                200,
                [SELECT COUNT() FROM Ticket__c WHERE Escalated__c = TRUE AND OwnerId = :getEscalationQueueId()],
                'All 200 tickets in the chunk should be escalated to the queue'
            );
        }
    }

    @IsTest
    static void shouldSkipTicket_WhenDueDateIsInTheFuture() {
        System.runAs(getManagerUser()) {
            // Given: a fresh ticket keeps the future due date set by the insert trigger
            Id customerId = TicketTestDataFactory.createCustomers(1, true)[0].Id;
            Ticket__c ticket = TicketTestDataFactory.createTickets(1, customerId, 'Low', true)[0];

            // When
            Test.startTest();
            Database.executeBatch(new TicketEscalationBatch(), TicketEscalationBatch.BATCH_SIZE);
            Test.stopTest();

            // Then
            Assert.isFalse(reload(ticket.Id).Escalated__c, 'A ticket that is not yet due should not escalate');
        }
    }

    @IsTest
    static void shouldSkipTickets_WhenResolvedOrClosed() {
        System.runAs(getManagerUser()) {
            // Given
            List<Ticket__c> tickets = createOverdueTickets(2);
            tickets[0].Status__c = 'Resolved';
            tickets[0].Resolution__c = 'Fixed';
            tickets[1].Status__c = 'Closed';
            tickets[1].Resolution__c = 'Fixed';
            update tickets;

            // When
            Test.startTest();
            Database.executeBatch(new TicketEscalationBatch(), TicketEscalationBatch.BATCH_SIZE);
            Test.stopTest();

            // Then
            Assert.areEqual(
                0,
                [SELECT COUNT() FROM Ticket__c WHERE Escalated__c = TRUE],
                'Resolved and Closed tickets should never be escalated'
            );
        }
    }

    @IsTest
    static void shouldNotReEscalate_WhenAlreadyEscalated() {
        System.runAs(getManagerUser()) {
            // Given
            Ticket__c ticket = createOverdueTickets(1)[0];
            Datetime originalEscalatedOn = Datetime.now().addDays(-1);
            ticket.Escalated__c = true;
            ticket.Escalated_On__c = originalEscalatedOn;
            update ticket;

            // When
            Test.startTest();
            Database.executeBatch(new TicketEscalationBatch(), TicketEscalationBatch.BATCH_SIZE);
            Test.stopTest();

            // Then
            Ticket__c saved = reload(ticket.Id);
            Assert.areEqual(
                originalEscalatedOn,
                saved.Escalated_On__c,
                'An already escalated ticket should keep its original escalation time'
            );
            Assert.areNotEqual(getEscalationQueueId(), saved.OwnerId, 'Owner should not be reassigned again');
        }
    }

    @IsTest
    static void shouldEscalateOverdueTickets_WhenStartedFromSchedulableEntryPoint() {
        System.runAs(getManagerUser()) {
            // Given
            Ticket__c ticket = createOverdueTickets(1)[0];

            // When
            Test.startTest();
            new TicketEscalationBatch().execute((SchedulableContext) null);
            Test.stopTest();

            // Then
            Assert.isTrue(reload(ticket.Id).Escalated__c, 'The schedulable entry point should run the batch');
        }
    }

    @IsTest
    static void shouldCountEscalatedTickets_WhenExecuteIsCalledDirectly() {
        System.runAs(getManagerUser()) {
            // Given
            List<Ticket__c> tickets = createOverdueTickets(3);
            TicketEscalationBatch batch = new TicketEscalationBatch();

            // When
            Test.startTest();
            batch.execute(null, tickets);
            Test.stopTest();

            // Then
            Assert.areEqual(3, batch.escalatedCount, 'Three tickets should be counted as escalated');
            Assert.areEqual(0, batch.failedCount, 'No tickets should fail');
        }
    }

    @IsTest
    static void shouldEscalateOnlyOverdueOpenTickets_WhenMixedTicketsExist() {
        System.runAs(getManagerUser()) {
            // Given: five tickets, only the first is open, overdue and not yet escalated
            Id customerId = TicketTestDataFactory.createCustomers(1, true)[0].Id;
            List<Ticket__c> tickets = TicketTestDataFactory.createTickets(5, customerId, 'Low', true);
            Datetime past = Datetime.now().addDays(-2);

            Ticket__c overdueOpen = tickets[0];
            Ticket__c notYetDue = tickets[1];
            Ticket__c overdueResolved = tickets[2];
            Ticket__c overdueClosed = tickets[3];
            Ticket__c alreadyEscalated = tickets[4];

            overdueOpen.Due_Date__c = past;
            overdueResolved.Due_Date__c = past;
            overdueResolved.Status__c = 'Resolved';
            overdueResolved.Resolution__c = 'Fixed';
            overdueClosed.Due_Date__c = past;
            overdueClosed.Status__c = 'Closed';
            overdueClosed.Resolution__c = 'Fixed';
            alreadyEscalated.Due_Date__c = past;
            alreadyEscalated.Escalated__c = true;
            alreadyEscalated.Escalated_On__c = past;
            update tickets;

            Id queueId = getEscalationQueueId();
            Id originalOwnerId = UserInfo.getUserId();
            Datetime runStart = Datetime.now().addSeconds(-1);

            // When
            Test.startTest();
            Database.executeBatch(new TicketEscalationBatch(), TicketEscalationBatch.BATCH_SIZE);
            Test.stopTest();

            // Then
            Assert.areEqual(
                1,
                [SELECT COUNT() FROM Ticket__c WHERE OwnerId = :queueId],
                'Exactly one ticket should have moved to the Escalation queue'
            );
            Ticket__c escalated = reload(overdueOpen.Id);
            Assert.isTrue(escalated.Escalated__c, 'The overdue open ticket should be escalated');
            Assert.isTrue(escalated.Escalated_On__c >= runStart, 'Escalated On should be the run time');

            for (Ticket__c skipped : new List<Ticket__c>{ notYetDue, overdueResolved, overdueClosed }) {
                Ticket__c saved = reload(skipped.Id);
                Assert.isFalse(saved.Escalated__c, saved.Status__c + ' or not-yet-due ticket should not escalate');
                Assert.areEqual(originalOwnerId, saved.OwnerId, 'Skipped ticket should keep its owner');
            }
            Ticket__c unchanged = reload(alreadyEscalated.Id);
            Assert.isTrue(unchanged.Escalated_On__c < runStart, 'An already escalated ticket is left alone');
            Assert.areEqual(originalOwnerId, unchanged.OwnerId, 'An already escalated ticket keeps its owner');
        }
    }

    @IsTest
    static void shouldCountFailure_WhenTicketCannotBeUpdated() {
        System.runAs(getManagerUser()) {
            // Given: a closed ticket is locked by TicketTrigger, so escalating it must fail
            Ticket__c ticket = createOverdueTickets(1)[0];
            ticket.Status__c = 'Closed';
            ticket.Resolution__c = 'Fixed';
            update ticket;
            List<Ticket__c> scope = [
                SELECT Id, Status__c, Due_Date__c, Escalated__c, Escalated_On__c, OwnerId
                FROM Ticket__c
                WHERE Id = :ticket.Id
            ];
            TicketEscalationBatch batch = new TicketEscalationBatch();

            // When
            Test.startTest();
            batch.execute(null, scope);
            Test.stopTest();

            // Then
            Assert.areEqual(0, batch.escalatedCount, 'The locked ticket should not count as escalated');
            Assert.areEqual(1, batch.failedCount, 'The locked ticket should count as failed');
            Assert.isFalse(reload(ticket.Id).Escalated__c, 'The closed ticket should stay unescalated');
        }
    }

    @IsTest
    static void shouldCountAllAsFailed_WhenEscalationQueueIsMissing() {
        Ticket__c ticket;
        List<Ticket__c> scope;
        System.runAs(getManagerUser()) {
            ticket = createOverdueTickets(2)[0];
            scope = [
                SELECT Id, Status__c, Due_Date__c, Escalated__c, Escalated_On__c, OwnerId
                FROM Ticket__c
            ];
        }
        // Setup object DML is kept in its own runAs block to avoid a mixed DML error.
        // The delete is rolled back when the test finishes, so the real queue is not lost.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            delete [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = 'Escalation'];
        }
        TicketEscalationBatch batch = new TicketEscalationBatch();

        System.runAs(getManagerUser()) {
            // When
            Test.startTest();
            batch.execute(null, scope);
            Test.stopTest();

            // Then
            Assert.areEqual(0, batch.escalatedCount, 'Nothing can escalate without the queue');
            Assert.areEqual(2, batch.failedCount, 'Every ticket in the chunk should count as failed');
            Assert.isFalse(reload(ticket.Id).Escalated__c, 'The ticket should not change without the queue');
        }
    }

    @IsTest
    static void shouldDoNothing_WhenScopeIsEmpty() {
        System.runAs(getManagerUser()) {
            // Given
            TicketEscalationBatch batch = new TicketEscalationBatch();

            // When
            Test.startTest();
            batch.execute(null, new List<Ticket__c>());
            batch.execute(null, null);
            Test.stopTest();

            // Then
            Assert.areEqual(0, batch.escalatedCount, 'Nothing should be escalated');
            Assert.areEqual(0, batch.failedCount, 'Nothing should fail');
        }
    }
}
