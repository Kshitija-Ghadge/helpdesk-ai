/**
 * Tests the Ticket__c before-insert due date rule and the before-update closed ticket lock
 * implemented by TicketTrigger and TicketTriggerHandler. Every test runs as a user holding the
 * Support_Manager permission set so field-level security is enforced realistically.
 */
@IsTest
private class TicketTriggerHandlerTest {
    private static final String MANAGER_ALIAS = 'hdmgr';
    private static final Map<String, Integer> TEST_SLA_HOURS = new Map<String, Integer>{
        'Critical' => 4,
        'High' => 8,
        'Medium' => 24,
        'Low' => 72
    };

    @TestSetup
    static void setupTestData() {
        TicketTestDataFactory.createUserWithPermissionSet(MANAGER_ALIAS, 'Support_Manager');
    }

    private static User getManagerUser() {
        return [SELECT Id FROM User WHERE Alias = :MANAGER_ALIAS LIMIT 1];
    }

    /**
     * Date/Time fields store whole seconds, so lower-bound assertions compare against the current
     * time with milliseconds removed.
     */
    private static Datetime nowTruncatedToSecond() {
        return Datetime.newInstance((Datetime.now().getTime() / 1000) * 1000);
    }

    private static Id createCustomerId() {
        return TicketTestDataFactory.createCustomers(1, true)[0].Id;
    }

    private static void useTestSlaHours() {
        Map<String, Decimal> slaHours = new Map<String, Decimal>();
        for (String priority : TEST_SLA_HOURS.keySet()) {
            slaHours.put(priority, TEST_SLA_HOURS.get(priority));
        }
        TicketTriggerHandler.slaHoursByPriority = slaHours;
    }

    private static Ticket__c insertClosedTicket(Id customerId) {
        Ticket__c ticket = TicketTestDataFactory.createTickets(1, customerId, 'Low', true)[0];
        ticket.Status__c = 'Closed';
        ticket.Resolution__c = 'Fixed';
        update ticket;
        return ticket;
    }

    // ---- Before insert: due date ----

    @IsTest
    static void shouldSetDueDateFromPriority_WhenTicketInserted() {
        System.runAs(getManagerUser()) {
            // Given
            useTestSlaHours();
            Id customerId = createCustomerId();
            List<Ticket__c> tickets = new List<Ticket__c>();
            for (String priority : TEST_SLA_HOURS.keySet()) {
                tickets.addAll(TicketTestDataFactory.createTickets(1, customerId, priority, false));
            }

            // When
            Datetime beforeInsert = nowTruncatedToSecond();
            Test.startTest();
            insert tickets;
            Test.stopTest();
            Datetime afterInsert = Datetime.now();

            // Then
            List<Ticket__c> saved = [SELECT Priority__c, Due_Date__c FROM Ticket__c];
            Assert.areEqual(4, saved.size(), 'One ticket per priority should be saved');
            for (Ticket__c ticket : saved) {
                Integer hours = TEST_SLA_HOURS.get(ticket.Priority__c);
                Assert.isNotNull(ticket.Due_Date__c, ticket.Priority__c + ' ticket needs a due date');
                Assert.isTrue(
                    ticket.Due_Date__c >= beforeInsert.addHours(hours) &&
                    ticket.Due_Date__c <= afterInsert.addHours(hours),
                    ticket.Priority__c + ' ticket should be due ' + hours + ' hours after creation'
                );
            }
        }
    }

    @IsTest
    static void shouldUseCustomMetadataHours_WhenNoTestOverrideIsSet() {
        System.runAs(getManagerUser()) {
            // Given: the real Ticket_SLA__mdt record for Medium
            Decimal mediumHours;
            for (Ticket_SLA__mdt sla : Ticket_SLA__mdt.getAll().values()) {
                if (sla.Priority__c == 'Medium') {
                    mediumHours = sla.Due_Hours__c;
                }
            }
            Assert.isNotNull(mediumHours, 'A Ticket_SLA__mdt record for Medium must exist');
            Id customerId = createCustomerId();

            // When
            Datetime beforeInsert = nowTruncatedToSecond();
            Test.startTest();
            TicketTestDataFactory.createTickets(1, customerId, 'Medium', true);
            Test.stopTest();
            Datetime afterInsert = Datetime.now();

            // Then
            Ticket__c saved = [SELECT Due_Date__c FROM Ticket__c LIMIT 1];
            Assert.isTrue(
                saved.Due_Date__c >= beforeInsert.addHours(mediumHours.intValue()) &&
                saved.Due_Date__c <= afterInsert.addHours(mediumHours.intValue()),
                'Due date should come from the Ticket_SLA__mdt hours for Medium'
            );
        }
    }

    @IsTest
    static void shouldSetDueDateOnAllTickets_WhenBulkInserted() {
        System.runAs(getManagerUser()) {
            // Given
            useTestSlaHours();
            List<Ticket__c> tickets = TicketTestDataFactory.createTickets(
                251,
                createCustomerId(),
                'High',
                false
            );

            // When
            Test.startTest();
            insert tickets;
            Test.stopTest();

            // Then
            Assert.areEqual(
                251,
                [SELECT COUNT() FROM Ticket__c WHERE Due_Date__c != NULL],
                'Every ticket in a 251 record insert should get a due date'
            );
        }
    }

    @IsTest
    static void shouldOverwriteSuppliedDueDate_WhenPriorityHasSla() {
        System.runAs(getManagerUser()) {
            // Given
            useTestSlaHours();
            Ticket__c ticket = TicketTestDataFactory.createTickets(
                1,
                createCustomerId(),
                'Low',
                false
            )[0];
            ticket.Due_Date__c = Datetime.now().addDays(-10);

            // When
            Datetime beforeInsert = nowTruncatedToSecond();
            Test.startTest();
            insert ticket;
            Test.stopTest();

            // Then
            Ticket__c saved = [SELECT Due_Date__c FROM Ticket__c WHERE Id = :ticket.Id];
            Assert.isTrue(
                saved.Due_Date__c >= beforeInsert.addHours(72),
                'A due date supplied on insert should be replaced by the SLA due date'
            );
        }
    }

    @IsTest
    static void shouldLeaveDueDateBlank_WhenPriorityHasNoSla() {
        System.runAs(getManagerUser()) {
            // Given
            TicketTriggerHandler.slaHoursByPriority = new Map<String, Decimal>();
            Ticket__c ticket = TicketTestDataFactory.createTickets(
                1,
                createCustomerId(),
                'High',
                false
            )[0];

            // When
            Test.startTest();
            insert ticket;
            Test.stopTest();

            // Then
            Ticket__c saved = [SELECT Due_Date__c FROM Ticket__c WHERE Id = :ticket.Id];
            Assert.isNull(saved.Due_Date__c, 'No SLA record means no due date is calculated');
        }
    }

    @IsTest
    static void shouldDoNothing_WhenInsertListIsNull() {
        System.runAs(getManagerUser()) {
            // When
            Test.startTest();
            new TicketTriggerHandler().beforeInsert(null);
            Test.stopTest();

            // Then
            Assert.areEqual(0, [SELECT COUNT() FROM Ticket__c], 'No tickets should be created');
        }
    }

    @IsTest
    static void shouldDoNothing_WhenInsertListIsEmpty() {
        System.runAs(getManagerUser()) {
            // Given
            List<Ticket__c> noTickets = new List<Ticket__c>();

            // When
            Test.startTest();
            new TicketTriggerHandler().beforeInsert(noTickets);
            Test.stopTest();

            // Then
            Assert.isTrue(noTickets.isEmpty(), 'An empty list should stay empty');
        }
    }

    // ---- Before update: closed ticket lock ----

    @IsTest
    static void shouldBlockEdit_WhenTicketWasClosed() {
        System.runAs(getManagerUser()) {
            // Given
            Ticket__c ticket = insertClosedTicket(createCustomerId());
            ticket.Subject__c = 'Edited after close';

            // When
            Test.startTest();
            Database.SaveResult result = Database.update(ticket, false);
            Test.stopTest();

            // Then
            Assert.isFalse(result.isSuccess(), 'Editing a closed ticket should fail');
            Assert.areEqual(
                'Closed tickets cannot be edited',
                result.getErrors()[0].getMessage(),
                'The closed ticket error message should be returned'
            );
            Assert.areNotEqual(
                'Edited after close',
                [SELECT Subject__c FROM Ticket__c WHERE Id = :ticket.Id].Subject__c,
                'The closed ticket should not be changed'
            );
        }
    }

    @IsTest
    static void shouldBlockReopen_WhenTicketWasClosed() {
        System.runAs(getManagerUser()) {
            // Given
            Ticket__c ticket = insertClosedTicket(createCustomerId());
            ticket.Status__c = 'In Progress';

            // When
            Test.startTest();
            Database.SaveResult result = Database.update(ticket, false);
            Test.stopTest();

            // Then
            Assert.isFalse(result.isSuccess(), 'A closed ticket cannot be reopened by editing it');
            Assert.areEqual(
                'Closed',
                [SELECT Status__c FROM Ticket__c WHERE Id = :ticket.Id].Status__c,
                'The ticket should stay Closed'
            );
        }
    }

    @IsTest
    static void shouldAllowClosingTicket_WhenTicketWasOpen() {
        System.runAs(getManagerUser()) {
            // Given
            Ticket__c ticket = TicketTestDataFactory.createTickets(
                1,
                createCustomerId(),
                'Low',
                true
            )[0];
            ticket.Status__c = 'Closed';
            ticket.Resolution__c = 'Fixed';

            // When
            Test.startTest();
            Database.SaveResult result = Database.update(ticket, false);
            Test.stopTest();

            // Then
            Assert.isTrue(result.isSuccess(), 'Moving an open ticket to Closed should be allowed');
        }
    }

    @IsTest
    static void shouldAllowEdit_WhenTicketIsNotClosed() {
        System.runAs(getManagerUser()) {
            // Given
            Ticket__c ticket = TicketTestDataFactory.createTickets(
                1,
                createCustomerId(),
                'Low',
                true
            )[0];
            ticket.Status__c = 'Resolved';
            ticket.Resolution__c = 'Fixed';
            update ticket;
            ticket.Subject__c = 'Edited while resolved';

            // When
            Test.startTest();
            Database.SaveResult result = Database.update(ticket, false);
            Test.stopTest();

            // Then
            Assert.isTrue(result.isSuccess(), 'A Resolved ticket can still be edited');
            Assert.areEqual(
                'Edited while resolved',
                [SELECT Subject__c FROM Ticket__c WHERE Id = :ticket.Id].Subject__c,
                'The edit should be saved'
            );
        }
    }

    @IsTest
    static void shouldBlockOnlyClosedTickets_WhenBulkUpdated() {
        System.runAs(getManagerUser()) {
            // Given: 250 open tickets and 1 closed ticket
            Id customerId = createCustomerId();
            List<Ticket__c> allTickets = TicketTestDataFactory.createTickets(
                250,
                customerId,
                'Low',
                true
            );
            Ticket__c closedTicket = insertClosedTicket(customerId);
            allTickets.add(closedTicket);
            for (Ticket__c ticket : allTickets) {
                ticket.Subject__c = 'Bulk edit';
            }

            // When
            Test.startTest();
            List<Database.SaveResult> results = Database.update(allTickets, false);
            Test.stopTest();

            // Then
            Integer failures = 0;
            for (Integer index = 0; index < results.size(); index++) {
                if (!results[index].isSuccess()) {
                    failures++;
                    Assert.areEqual(
                        closedTicket.Id,
                        allTickets[index].Id,
                        'Only the closed ticket should fail'
                    );
                }
            }
            Assert.areEqual(1, failures, 'Exactly one record, the closed ticket, should be rejected');
            Assert.areEqual(
                250,
                [SELECT COUNT() FROM Ticket__c WHERE Subject__c = 'Bulk edit'],
                'All 250 open tickets should be updated'
            );
        }
    }

    @IsTest
    static void shouldDoNothing_WhenUpdateInputsAreNull() {
        System.runAs(getManagerUser()) {
            // Given
            List<Ticket__c> tickets = TicketTestDataFactory.createTickets(
                1,
                createCustomerId(),
                'Low',
                false
            );

            // When
            Test.startTest();
            new TicketTriggerHandler().beforeUpdate(null, null);
            new TicketTriggerHandler().beforeUpdate(tickets, null);
            Test.stopTest();

            // Then
            Assert.isFalse(tickets[0].hasErrors(), 'No errors should be added when inputs are null');
        }
    }
}
