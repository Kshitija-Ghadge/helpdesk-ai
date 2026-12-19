public with sharing class TicketAgentActions {

    public class Request {
        @InvocableVariable(label='Customer Email' description='Email address of the customer' required=true)
        public String customerEmail;
    }

    public class Result {
        @InvocableVariable(label='Ticket Summary' description='List of open tickets, or a message if none')
        public String summary;
    }

    @InvocableMethod(
        label='Get Customer Ticket Status'
        description='Returns the open tickets of a customer, found by email address'
    )
    public static List<Result> getTicketStatus(List<Request> requests) {
        Set<String> emails = new Set<String>();
        for (Request r : requests) {
            if (r.customerEmail != null) {
                emails.add(r.customerEmail.trim().toLowerCase());
            }
        }

        Map<String, List<String>> byEmail = new Map<String, List<String>>();
        for (Ticket__c t : [
            SELECT Name, Subject__c, Status__c, Priority__c, Due_Date__c, Customer__r.Email__c
            FROM Ticket__c
            WHERE Customer__r.Email__c IN :emails
            AND Status__c != 'Closed'
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 50
        ]) {
            String key = t.Customer__r.Email__c.toLowerCase();
            if (!byEmail.containsKey(key)) {
                byEmail.put(key, new List<String>());
            }
            String due = t.Due_Date__c == null ? 'no due date' : 'due ' + t.Due_Date__c.format();
            byEmail.get(key).add(
                t.Name + ': ' + t.Subject__c + ' [' + t.Status__c + ', ' + t.Priority__c + ', ' + due + ']'
            );
        }

        List<Result> results = new List<Result>();
        for (Request r : requests) {
            Result res = new Result();
            String key = r.customerEmail == null ? null : r.customerEmail.trim().toLowerCase();
            List<String> lines = key == null ? null : byEmail.get(key);
            res.summary = (lines == null || lines.isEmpty())
                ? 'No open tickets found for this email.'
                : String.join(lines, '; ');
            results.add(res);
        }
        return results;
    }
}