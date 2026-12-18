/**
 * Serves Ticket__c data to the ticketList Lightning web component. Queries run in user mode, so
 * the running user's object, field and record access always applies.
 */
public with sharing class TicketController {
    @TestVisible
    private static final Integer MAX_TICKETS = 100;
    @TestVisible
    private static final String LOAD_ERROR_MESSAGE =
        'Unable to load tickets. Check that you have access to the ticket fields.';

    /**
     * Returns up to 100 tickets, soonest due date first, optionally filtered by status and priority.
     * A blank filter means "no filter" for that field.
     *
     * @param status Status__c value to match, or blank for any status
     * @param priority Priority__c value to match, or blank for any priority
     * @return Matching tickets with Id, Name, Subject__c, Status__c, Priority__c, Due_Date__c and
     *         Customer__r.Name
     * @throws AuraHandledException When the tickets cannot be queried, for example without access
     */
    @AuraEnabled(cacheable=true)
    public static List<Ticket__c> getTickets(String status, String priority) {
        List<String> conditions = new List<String>();
        Map<String, Object> binds = new Map<String, Object>();
        if (!String.isBlank(status)) {
            conditions.add('Status__c = :status');
            binds.put('status', status);
        }
        if (!String.isBlank(priority)) {
            conditions.add('Priority__c = :priority');
            binds.put('priority', priority);
        }

        String soql =
            'SELECT Id, Name, Subject__c, Status__c, Priority__c, Due_Date__c, Customer__r.Name ' +
            'FROM Ticket__c';
        if (!conditions.isEmpty()) {
            soql += ' WHERE ' + String.join(conditions, ' AND ');
        }
        soql +=
            ' WITH USER_MODE ORDER BY Due_Date__c ASC NULLS LAST, Name ASC LIMIT ' + MAX_TICKETS;

        try {
            return (List<Ticket__c>) Database.queryWithBinds(soql, binds, AccessLevel.USER_MODE);
        } catch (QueryException queryError) {
            AuraHandledException friendlyError = new AuraHandledException(LOAD_ERROR_MESSAGE);
            friendlyError.setMessage(LOAD_ERROR_MESSAGE);
            throw friendlyError;
        }
    }
}
