/**
 * Tests TicketController.getTickets filtering, limit, ordering, returned fields and security.
 * Tests run as users holding the Support permission sets so field-level security is realistic.
 */
@IsTest
private class TicketControllerTest {
    private static final String MANAGER_ALIAS = 'hdctlm';
    private static final String AGENT_ALIAS = 'hdctla';
    private static final String NO_ACCESS_ALIAS = 'hdctln';

    @TestSetup
    static void setupTestData() {
        TicketTestDataFactory.createUserWithPermissionSet(MANAGER_ALIAS, 'Support_Manager');
        TicketTestDataFactory.createUserWithPermissionSet(AGENT_ALIAS, 'Support_Agent');
        TicketTestDataFactory.createUserWithPermissionSet(NO_ACCESS_ALIAS, null);
    }

    private static User getUser(String alias) {
        return [SELECT Id FROM User WHERE Alias = :alias LIMIT 1];
    }

    private static Id createCustomerId() {
        return TicketTestDataFactory.createCustomers(1, true)[0].Id;
    }

    /** Inserts one Low, one High and one Critical ticket and moves the High one to In Progress. */
    private static void createMixedTickets() {
        Id customerId = createCustomerId();
        List<Ticket__c> tickets = new List<Ticket__c>();
        tickets.addAll(TicketTestDataFactory.createTickets(1, customerId, 'Low', false));
        tickets.addAll(TicketTestDataFactory.createTickets(1, customerId, 'High', false));
        tickets.addAll(TicketTestDataFactory.createTickets(1, customerId, 'Critical', false));
        insert tickets;
        tickets[1].Status__c = 'In Progress';
        update tickets[1];
    }

    @IsTest
    static void shouldReturnAllTickets_WhenFiltersAreNull() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            createMixedTickets();

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets(null, null);
            Test.stopTest();

            // Then
            Assert.areEqual(3, results.size(), 'All three tickets should be returned without filters');
        }
    }

    @IsTest
    static void shouldReturnAllTickets_WhenFiltersAreBlank() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            createMixedTickets();

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets('', '  ');
            Test.stopTest();

            // Then
            Assert.areEqual(3, results.size(), 'Blank filters should behave like no filters');
        }
    }

    @IsTest
    static void shouldFilterByStatus_WhenStatusIsSupplied() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            createMixedTickets();

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets('In Progress', null);
            Test.stopTest();

            // Then
            Assert.areEqual(1, results.size(), 'Only the In Progress ticket should match');
            Assert.areEqual('In Progress', results[0].Status__c, 'The returned ticket should be In Progress');
        }
    }

    @IsTest
    static void shouldFilterByPriority_WhenPriorityIsSupplied() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            createMixedTickets();

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets(null, 'Critical');
            Test.stopTest();

            // Then
            Assert.areEqual(1, results.size(), 'Only the Critical ticket should match');
            Assert.areEqual('Critical', results[0].Priority__c, 'The returned ticket should be Critical');
        }
    }

    @IsTest
    static void shouldFilterByBoth_WhenStatusAndPriorityAreSupplied() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            createMixedTickets();

            // When
            Test.startTest();
            List<Ticket__c> matching = TicketController.getTickets('In Progress', 'High');
            List<Ticket__c> notMatching = TicketController.getTickets('In Progress', 'Low');
            Test.stopTest();

            // Then
            Assert.areEqual(1, matching.size(), 'The In Progress High ticket should match both filters');
            Assert.areEqual(0, notMatching.size(), 'No ticket is both In Progress and Low');
        }
    }

    @IsTest
    static void shouldReturnEmptyList_WhenNothingMatches() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            createMixedTickets();

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets('Closed', null);
            Test.stopTest();

            // Then
            Assert.isTrue(results.isEmpty(), 'No ticket is Closed, so the list should be empty');
        }
    }

    @IsTest
    static void shouldReturnRequestedFields_IncludingCustomerName() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Id customerId = createCustomerId();
            TicketTestDataFactory.createTickets(1, customerId, 'Medium', true);

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets(null, null);
            Test.stopTest();

            // Then
            Assert.areEqual(1, results.size(), 'The single ticket should be returned');
            Ticket__c ticket = results[0];
            Assert.isNotNull(ticket.Id, 'Id should be returned');
            Assert.isTrue(ticket.Name.startsWith('TKT-'), 'Name should be the auto number');
            Assert.areEqual('Test ticket 0', ticket.Subject__c, 'Subject should be returned');
            Assert.areEqual('New', ticket.Status__c, 'Status should default to New');
            Assert.areEqual('Medium', ticket.Priority__c, 'Priority should be returned');
            Assert.isNotNull(ticket.Due_Date__c, 'Due Date should be set by the trigger');
            Assert.areEqual('Test Customer 0', ticket.Customer__r.Name, 'Customer name should be returned');
        }
    }

    @IsTest
    static void shouldOrderBySoonestDueDate_WhenMultipleTicketsExist() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given: Low is due in 72 hours, Critical in 4 hours
            Id customerId = createCustomerId();
            TicketTestDataFactory.createTickets(1, customerId, 'Low', true);
            TicketTestDataFactory.createTickets(1, customerId, 'Critical', true);

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets(null, null);
            Test.stopTest();

            // Then
            Assert.areEqual(2, results.size(), 'Both tickets should be returned');
            Assert.areEqual('Critical', results[0].Priority__c, 'The soonest due ticket should be first');
            Assert.areEqual('Low', results[1].Priority__c, 'The latest due ticket should be last');
        }
    }

    @IsTest
    static void shouldReturnAtMost100Tickets_WhenMoreExist() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            TicketTestDataFactory.createTickets(101, createCustomerId(), 'Low', true);

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets(null, null);
            Test.stopTest();

            // Then
            Assert.areEqual(100, results.size(), 'The result should be capped at 100 tickets');
        }
    }

    @IsTest
    static void shouldReturnOnlyOwnTickets_WhenRunAsAgent() {
        // Given: a manager creates a ticket, then an agent creates another
        Id customerId;
        System.runAs(getUser(MANAGER_ALIAS)) {
            customerId = createCustomerId();
            TicketTestDataFactory.createTickets(1, customerId, 'Low', true);
        }

        System.runAs(getUser(AGENT_ALIAS)) {
            TicketTestDataFactory.createTickets(1, customerId, 'High', true);

            // When
            Test.startTest();
            List<Ticket__c> results = TicketController.getTickets(null, null);
            Test.stopTest();

            // Then
            Assert.areEqual(1, results.size(), 'Record sharing should hide the manager ticket from the agent');
            Assert.areEqual('High', results[0].Priority__c, 'The agent should see the ticket they created');
        }
    }

    @IsTest
    static void shouldThrowFriendlyError_WhenUserHasNoTicketAccess() {
        System.runAs(getUser(NO_ACCESS_ALIAS)) {
            // When
            Test.startTest();
            try {
                TicketController.getTickets(null, null);
                Assert.fail('Expected an AuraHandledException for a user without ticket access');
            } catch (AuraHandledException accessError) {
                // Then
                Assert.areEqual(
                    TicketController.LOAD_ERROR_MESSAGE,
                    accessError.getMessage(),
                    'The user should get the friendly message, not internal details'
                );
            }
            Test.stopTest();
        }
    }
}
