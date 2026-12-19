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

    // ---- createTicket ----

    private static void assertCreateTicketFails(
        String email,
        String subject,
        String priority,
        String expectedMessage
    ) {
        try {
            TicketController.createTicket(email, subject, 'Details', priority);
            Assert.fail('Expected an AuraHandledException for: ' + expectedMessage);
        } catch (AuraHandledException inputError) {
            Assert.areEqual(expectedMessage, inputError.getMessage(), 'Unexpected error message');
        }
    }

    @IsTest
    static void shouldCreateTicketForExistingCustomer_WhenEmailMatches() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Customer__c customer = TicketTestDataFactory.createCustomers(1, true)[0];

            // When
            Test.startTest();
            Id ticketId = TicketController.createTicket(
                customer.Email__c,
                'Printer is down',
                'It jams on every page',
                'High'
            );
            Test.stopTest();

            // Then
            Ticket__c ticket = [
                SELECT Customer__c, Subject__c, Description__c, Priority__c, Status__c, Due_Date__c
                FROM Ticket__c
                WHERE Id = :ticketId
                LIMIT 1
            ];
            Assert.areEqual(customer.Id, ticket.Customer__c, 'The ticket should link to the existing customer');
            Assert.areEqual('Printer is down', ticket.Subject__c, 'Subject should be saved');
            Assert.areEqual('It jams on every page', ticket.Description__c, 'Description should be saved');
            Assert.areEqual('High', ticket.Priority__c, 'Priority should be saved');
            Assert.areEqual('New', ticket.Status__c, 'Status should default to New');
            Assert.isNotNull(ticket.Due_Date__c, 'The trigger should set the due date from the SLA');
            Assert.areEqual(1, [SELECT COUNT() FROM Customer__c], 'No new customer should be created');
        }
    }

    @IsTest
    static void shouldMatchExistingCustomer_WhenEmailDiffersInCaseAndSpaces() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Customer__c customer = TicketTestDataFactory.createCustomers(1, true)[0];

            // When
            Test.startTest();
            Id ticketId = TicketController.createTicket(
                '  ' + customer.Email__c.toUpperCase() + ' ',
                'Case check',
                null,
                'Low'
            );
            Test.stopTest();

            // Then
            Ticket__c ticket = [SELECT Customer__c FROM Ticket__c WHERE Id = :ticketId LIMIT 1];
            Assert.areEqual(customer.Id, ticket.Customer__c, 'The padded, upper-case email should still match');
            Assert.areEqual(1, [SELECT COUNT() FROM Customer__c], 'No duplicate customer should be created');
        }
    }

    @IsTest
    static void shouldCreateCustomerAndTicket_WhenEmailIsNew() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // When
            Test.startTest();
            Id ticketId = TicketController.createTicket(
                'New.Person@Example.com',
                'First request',
                null,
                'Medium'
            );
            Test.stopTest();

            // Then
            List<Customer__c> customers = [SELECT Id, Name, Email__c FROM Customer__c LIMIT 10];
            Assert.areEqual(1, customers.size(), 'One customer should be created');
            Assert.areEqual('new.person@example.com', customers[0].Email__c, 'Email should be stored lower-case');
            Assert.areEqual('new.person@example.com', customers[0].Name, 'The customer should be named after the email');
            Ticket__c ticket = [SELECT Customer__c FROM Ticket__c WHERE Id = :ticketId LIMIT 1];
            Assert.areEqual(customers[0].Id, ticket.Customer__c, 'The ticket should link to the new customer');
        }
    }

    @IsTest
    static void shouldRejectBlankEmail_WhenCreatingTicket() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            Test.startTest();
            assertCreateTicketFails(null, 'Subject', 'Low', 'Customer email is required.');
            assertCreateTicketFails('   ', 'Subject', 'Low', 'Customer email is required.');
            Test.stopTest();

            Assert.areEqual(0, [SELECT COUNT() FROM Ticket__c], 'No ticket should be created');
        }
    }

    @IsTest
    static void shouldRejectMalformedEmail_WhenCreatingTicket() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            Test.startTest();
            assertCreateTicketFails('not-an-email', 'Subject', 'Low', 'Enter a valid customer email address.');
            Test.stopTest();

            Assert.areEqual(0, [SELECT COUNT() FROM Customer__c], 'No customer should be created');
        }
    }

    @IsTest
    static void shouldRejectBlankSubject_WhenCreatingTicket() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            Test.startTest();
            assertCreateTicketFails('a@example.com', ' ', 'Low', 'Subject is required.');
            Test.stopTest();

            Assert.areEqual(0, [SELECT COUNT() FROM Customer__c], 'No customer should be created');
        }
    }

    @IsTest
    static void shouldRejectBlankPriority_WhenCreatingTicket() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            Test.startTest();
            assertCreateTicketFails('a@example.com', 'Subject', null, 'Priority is required.');
            Test.stopTest();

            Assert.areEqual(0, [SELECT COUNT() FROM Customer__c], 'No customer should be created');
        }
    }

    @IsTest
    static void shouldRollBackNewCustomer_WhenTicketCannotBeSaved() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // When: the priority is not a valid picklist value, so the ticket insert fails
            Test.startTest();
            try {
                TicketController.createTicket('rollback@example.com', 'Subject', null, 'Not A Priority');
                Assert.fail('Expected an AuraHandledException for an invalid priority');
            } catch (AuraHandledException saveError) {
                Assert.isFalse(String.isBlank(saveError.getMessage()), 'The user should get an error message');
            }
            Test.stopTest();

            // Then
            Assert.areEqual(0, [SELECT COUNT() FROM Ticket__c], 'No ticket should be saved');
            Assert.areEqual(0, [SELECT COUNT() FROM Customer__c], 'The customer created by this call should be rolled back');
        }
    }

    @IsTest
    static void shouldCreateTicketForExistingCustomer_WhenRunAsAgent() {
        // Given: a manager registers the customer, then an agent raises a ticket for it
        Customer__c customer;
        System.runAs(getUser(MANAGER_ALIAS)) {
            customer = TicketTestDataFactory.createCustomers(1, true)[0];
        }

        System.runAs(getUser(AGENT_ALIAS)) {
            // When
            Test.startTest();
            Id ticketId = TicketController.createTicket(customer.Email__c, 'Agent ticket', null, 'Critical');
            Test.stopTest();

            // Then
            Ticket__c ticket = [SELECT Customer__c FROM Ticket__c WHERE Id = :ticketId LIMIT 1];
            Assert.areEqual(customer.Id, ticket.Customer__c, 'An agent can raise a ticket for an existing customer');
        }
    }

    @IsTest
    static void shouldFailWithFriendlyError_WhenAgentCannotCreateCustomer() {
        System.runAs(getUser(AGENT_ALIAS)) {
            // When: Support_Agent has read-only access to Customer__c
            Test.startTest();
            try {
                TicketController.createTicket('unknown@example.com', 'Subject', null, 'Low');
                Assert.fail('Expected an AuraHandledException when the agent cannot create customers');
            } catch (AuraHandledException accessError) {
                Assert.isTrue(
                    accessError.getMessage().contains('Customer__c'),
                    'The message should say which object the agent cannot create: ' + accessError.getMessage()
                );
            }
            Test.stopTest();

            // Then
            Assert.areEqual(0, [SELECT COUNT() FROM Customer__c], 'No customer should be created');
            Assert.areEqual(0, [SELECT COUNT() FROM Ticket__c], 'No ticket should be created');
        }
    }

    @IsTest
    static void shouldFailWithFriendlyError_WhenUserHasNoCustomerAccess() {
        System.runAs(getUser(NO_ACCESS_ALIAS)) {
            // When
            Test.startTest();
            try {
                TicketController.createTicket('a@example.com', 'Subject', null, 'Low');
                Assert.fail('Expected an AuraHandledException for a user without customer access');
            } catch (AuraHandledException accessError) {
                Assert.isFalse(String.isBlank(accessError.getMessage()), 'The user should get an error message');
            }
            Test.stopTest();
        }
    }

    // ---- getComments and addComment ----

    private static Id createTicketId() {
        return TicketTestDataFactory.createTickets(1, createCustomerId(), 'Medium', true)[0].Id;
    }

    private static Ticket_Comment__c insertComment(Id ticketId, String body, Boolean isInternal) {
        Ticket_Comment__c comment = new Ticket_Comment__c(
            Ticket__c = ticketId,
            Body__c = body,
            Is_Internal__c = isInternal
        );
        insert comment;
        return comment;
    }

    @IsTest
    static void shouldReturnOnlyCommentsOfRequestedTicket_WhenGettingComments() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Id customerId = createCustomerId();
            Id ticketId = TicketTestDataFactory.createTickets(1, customerId, 'Medium', true)[0].Id;
            Id otherTicketId = TicketTestDataFactory.createTickets(1, customerId, 'Low', true)[0].Id;
            insertComment(ticketId, 'First', false);
            insertComment(ticketId, 'Second', true);
            insertComment(otherTicketId, 'Elsewhere', false);

            // When
            Test.startTest();
            List<Ticket_Comment__c> results = TicketController.getComments(ticketId);
            Test.stopTest();

            // Then
            Assert.areEqual(2, results.size(), 'Only the two comments on the requested ticket should return');
            for (Ticket_Comment__c comment : results) {
                Assert.areNotEqual('Elsewhere', comment.Body__c, 'Comments of other tickets must not leak');
            }
        }
    }

    @IsTest
    static void shouldReturnRequestedFieldsNewestFirst_WhenGettingComments() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Id ticketId = createTicketId();
            Ticket_Comment__c older = insertComment(ticketId, 'Older', false);
            Ticket_Comment__c newer = insertComment(ticketId, 'Newer', true);
            Test.setCreatedDate(older.Id, Datetime.now().addDays(-2));
            Test.setCreatedDate(newer.Id, Datetime.now().addDays(-1));

            // When
            Test.startTest();
            List<Ticket_Comment__c> results = TicketController.getComments(ticketId);
            Test.stopTest();

            // Then
            Assert.areEqual(2, results.size(), 'Both comments should be returned');
            Assert.areEqual(newer.Id, results[0].Id, 'The newest comment should come first');
            Assert.areEqual('Newer', results[0].Body__c, 'Body should be returned');
            Assert.isTrue(results[0].Is_Internal__c, 'Is_Internal__c should be returned');
            Assert.isNotNull(results[0].CreatedDate, 'CreatedDate should be returned');
            Assert.isNotNull(results[0].CreatedBy.Name, 'The author name should be returned');
            Assert.areEqual(older.Id, results[1].Id, 'The oldest comment should come last');
        }
    }

    @IsTest
    static void shouldReturnEmptyList_WhenTicketIdIsNullOrHasNoComments() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Id ticketId = createTicketId();

            // When
            Test.startTest();
            List<Ticket_Comment__c> forNull = TicketController.getComments(null);
            List<Ticket_Comment__c> forEmpty = TicketController.getComments(ticketId);
            Test.stopTest();

            // Then
            Assert.isTrue(forNull.isEmpty(), 'A null ticket id should return no comments');
            Assert.isTrue(forEmpty.isEmpty(), 'A ticket without comments should return no comments');
        }
    }

    @IsTest
    static void shouldThrowFriendlyError_WhenUserCannotReadComments() {
        // Given
        Id ticketId;
        System.runAs(getUser(MANAGER_ALIAS)) {
            ticketId = createTicketId();
        }

        System.runAs(getUser(NO_ACCESS_ALIAS)) {
            // When
            Test.startTest();
            try {
                TicketController.getComments(ticketId);
                Assert.fail('Expected an AuraHandledException for a user without comment access');
            } catch (AuraHandledException accessError) {
                // Then
                Assert.areEqual(
                    TicketController.COMMENTS_LOAD_ERROR_MESSAGE,
                    accessError.getMessage(),
                    'The user should get the friendly message'
                );
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void shouldSaveTrimmedPublicComment_WhenAddingComment() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Id ticketId = createTicketId();

            // When
            Test.startTest();
            Id commentId = TicketController.addComment(ticketId, '  We are looking into it.  ');
            Test.stopTest();

            // Then
            Ticket_Comment__c saved = [
                SELECT Ticket__c, Body__c, Is_Internal__c, Is_System__c
                FROM Ticket_Comment__c
                WHERE Id = :commentId
                LIMIT 1
            ];
            Assert.areEqual(ticketId, saved.Ticket__c, 'The comment should belong to the ticket');
            Assert.areEqual('We are looking into it.', saved.Body__c, 'The body should be trimmed');
            Assert.isFalse(saved.Is_Internal__c, 'Comments added from the UI are public');
            Assert.isFalse(saved.Is_System__c, 'Comments added from the UI are not system comments');
        }
    }

    @IsTest
    static void shouldRejectBlankBodyAndMissingTicket_WhenAddingComment() {
        System.runAs(getUser(MANAGER_ALIAS)) {
            // Given
            Id ticketId = createTicketId();

            // When / Then
            Test.startTest();
            try {
                TicketController.addComment(ticketId, '   ');
                Assert.fail('Expected an error for a blank comment');
            } catch (AuraHandledException blankError) {
                Assert.areEqual('Comment text is required.', blankError.getMessage(), 'Unexpected message for blank body');
            }
            try {
                TicketController.addComment(null, 'Text');
                Assert.fail('Expected an error for a missing ticket');
            } catch (AuraHandledException missingError) {
                Assert.areEqual('Ticket is required.', missingError.getMessage(), 'Unexpected message for missing ticket');
            }
            Test.stopTest();

            Assert.areEqual(0, [SELECT COUNT() FROM Ticket_Comment__c], 'No comment should be saved');
        }
    }

    @IsTest
    static void shouldAddComment_WhenAgentOwnsTheTicket() {
        // Given: the agent creates, and can therefore see, their own ticket
        Id customerId;
        System.runAs(getUser(MANAGER_ALIAS)) {
            customerId = createCustomerId();
        }

        System.runAs(getUser(AGENT_ALIAS)) {
            Id ticketId = TicketTestDataFactory.createTickets(1, customerId, 'High', true)[0].Id;

            // When
            Test.startTest();
            Id commentId = TicketController.addComment(ticketId, 'Agent reply');
            List<Ticket_Comment__c> comments = TicketController.getComments(ticketId);
            Test.stopTest();

            // Then
            Assert.isNotNull(commentId, 'The comment should be saved');
            Assert.areEqual(1, comments.size(), 'The agent should read back their comment');
        }
    }

    @IsTest
    static void shouldFailWithFriendlyError_WhenUserCannotAddComment() {
        // Given
        Id ticketId;
        System.runAs(getUser(MANAGER_ALIAS)) {
            ticketId = createTicketId();
        }

        System.runAs(getUser(NO_ACCESS_ALIAS)) {
            // When
            Test.startTest();
            try {
                TicketController.addComment(ticketId, 'Not allowed');
                Assert.fail('Expected an AuraHandledException for a user without comment access');
            } catch (AuraHandledException accessError) {
                Assert.isFalse(String.isBlank(accessError.getMessage()), 'The user should get an error message');
            }
            Test.stopTest();
        }
    }
}
