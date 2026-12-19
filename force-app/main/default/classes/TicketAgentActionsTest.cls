@IsTest
private class TicketAgentActionsTest {

    @TestSetup
    static void setup() {
        Customer__c c = new Customer__c(Name = 'Test Customer', Email__c = 'agent.test@example.com');
        insert c;

        List<Ticket__c> tickets = new List<Ticket__c>{
            new Ticket__c(Subject__c = 'Login issue',   Priority__c = 'High', Customer__c = c.Id),
            new Ticket__c(Subject__c = 'Billing issue', Priority__c = 'Low',  Customer__c = c.Id)
        };
        insert tickets;
    }

    @IsTest
    static void returnsOpenTicketsForKnownCustomer() {
        TicketAgentActions.Request req = new TicketAgentActions.Request();
        req.customerEmail = 'agent.test@example.com';

        Test.startTest();
        List<TicketAgentActions.Result> results = TicketAgentActions.getTicketStatus(
            new List<TicketAgentActions.Request>{ req }
        );
        Test.stopTest();

        System.assertEquals(1, results.size(), 'One result per request');
        System.assert(results[0].summary.contains('Login issue'), 'Should list the first ticket');
        System.assert(results[0].summary.contains('Billing issue'), 'Should list the second ticket');
    }

    @IsTest
    static void returnsMessageWhenNoTickets() {
        TicketAgentActions.Request req = new TicketAgentActions.Request();
        req.customerEmail = 'nobody@example.com';

        Test.startTest();
        List<TicketAgentActions.Result> results = TicketAgentActions.getTicketStatus(
            new List<TicketAgentActions.Request>{ req }
        );
        Test.stopTest();

        System.assertEquals('No open tickets found for this email.', results[0].summary);
    }

    @IsTest
    static void handlesBulkRequests() {
        List<TicketAgentActions.Request> reqs = new List<TicketAgentActions.Request>();
        for (Integer i = 0; i < 50; i++) {
            TicketAgentActions.Request r = new TicketAgentActions.Request();
            r.customerEmail = (i == 0) ? 'agent.test@example.com' : 'user' + i + '@example.com';
            reqs.add(r);
        }

        Test.startTest();
        List<TicketAgentActions.Result> results = TicketAgentActions.getTicketStatus(reqs);
        Test.stopTest();

        System.assertEquals(50, results.size(), 'One result per request');
    }
}