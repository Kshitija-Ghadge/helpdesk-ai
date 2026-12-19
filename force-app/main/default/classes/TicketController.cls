/**
 * Serves Ticket__c data to the ticketList Lightning web component. Queries run in user mode, so
 * the running user's object, field and record access always applies.
 */
public with sharing class TicketController {
    @TestVisible
    private static final Integer MAX_TICKETS = 100;
    @TestVisible
    private static final String CUSTOMER_LOOKUP_ERROR_MESSAGE =
        'Unable to look up the customer. Check that you have access to customers.';
    @TestVisible
    private static final String COMMENTS_LOAD_ERROR_MESSAGE =
        'Unable to load comments. Check that you have access to ticket comments.';
    private static final String EMAIL_PATTERN = '[^@\\s]+@[^@\\s]+\\.[^@\\s]+';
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
        // The :status and :priority binds below resolve to these method parameters, so filter
        // values are bound, never concatenated into the query string.
        List<String> conditions = new List<String>();
        if (!String.isBlank(status)) {
            conditions.add('Status__c = :status');
        }
        if (!String.isBlank(priority)) {
            conditions.add('Priority__c = :priority');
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
            return (List<Ticket__c>) Database.query(soql);
        } catch (QueryException queryError) {
            AuraHandledException friendlyError = new AuraHandledException(LOAD_ERROR_MESSAGE);
            friendlyError.setMessage(LOAD_ERROR_MESSAGE);
            throw friendlyError;
        }
    }

    /**
     * Creates a ticket for the customer with the given email. The customer is looked up by
     * Email__c and created when missing; a new customer is named after its email address because
     * the form collects no name. If the ticket cannot be saved, a customer created by this call is
     * rolled back too. DML runs in user mode, so the running user needs create access to Customer__c
     * to register a new customer.
     *
     * @param customerEmail Email of the customer raising the ticket
     * @param subject Short summary of the issue
     * @param description Full details of the issue, optional
     * @param priority Priority__c value
     * @return The Id of the new ticket
     * @throws AuraHandledException When an input is invalid or the records cannot be saved
     */
    @AuraEnabled
    public static Id createTicket(
        String customerEmail,
        String subject,
        String description,
        String priority
    ) {
        String email = String.isBlank(customerEmail) ? null : customerEmail.trim().toLowerCase();
        if (String.isBlank(email)) {
            throw buildError('Customer email is required.');
        }
        if (!Pattern.matches(EMAIL_PATTERN, email)) {
            throw buildError('Enter a valid customer email address.');
        }
        if (String.isBlank(subject)) {
            throw buildError('Subject is required.');
        }
        if (String.isBlank(priority)) {
            throw buildError('Priority is required.');
        }

        Savepoint beforeCreate = Database.setSavepoint();
        try {
            Ticket__c ticket = new Ticket__c(
                Customer__c = findOrCreateCustomerId(email),
                Subject__c = subject.trim(),
                Description__c = description,
                Priority__c = priority
            );
            insert as user ticket;
            return ticket.Id;
        } catch (DmlException dmlError) {
            Database.rollback(beforeCreate);
            throw buildError(dmlError.getDmlMessage(0));
        } catch (TypeException accessError) {
            // User-mode DML without object create access, e.g. "DML operation INSERT not allowed on Customer__c"
            Database.rollback(beforeCreate);
            throw buildError(accessError.getMessage());
        } catch (QueryException queryError) {
            Database.rollback(beforeCreate);
            throw buildError(CUSTOMER_LOOKUP_ERROR_MESSAGE);
        }
    }

    /**
     * Returns the comments on a ticket, newest first, up to 100. Runs in user mode, so the comments
     * of tickets the user cannot see are never returned.
     *
     * @param ticketId The ticket whose comments to load; null returns an empty list
     * @return Comments with Body__c, Is_Internal__c, Is_System__c, CreatedDate and author name
     * @throws AuraHandledException When the comments cannot be queried, for example without access
     */
    @AuraEnabled(cacheable=true)
    public static List<Ticket_Comment__c> getComments(Id ticketId) {
        if (ticketId == null) {
            return new List<Ticket_Comment__c>();
        }
        try {
            return [
                SELECT Id, Body__c, Is_Internal__c, Is_System__c, CreatedDate, CreatedBy.Name
                FROM Ticket_Comment__c
                WHERE Ticket__c = :ticketId
                WITH USER_MODE
                ORDER BY CreatedDate DESC, Id DESC
                LIMIT 100
            ];
        } catch (QueryException queryError) {
            throw buildError(COMMENTS_LOAD_ERROR_MESSAGE);
        }
    }

    /**
     * Adds a public comment to a ticket. The comment is never internal or system generated.
     *
     * @param ticketId The ticket to comment on
     * @param body The comment text
     * @return The Id of the new comment
     * @throws AuraHandledException When an input is invalid or the comment cannot be saved
     */
    @AuraEnabled
    public static Id addComment(Id ticketId, String body) {
        if (ticketId == null) {
            throw buildError('Ticket is required.');
        }
        if (String.isBlank(body)) {
            throw buildError('Comment text is required.');
        }
        Ticket_Comment__c comment = new Ticket_Comment__c(
            Ticket__c = ticketId,
            Body__c = body.trim(),
            Is_Internal__c = false
        );
        try {
            insert as user comment;
            return comment.Id;
        } catch (DmlException dmlError) {
            throw buildError(dmlError.getDmlMessage(0));
        } catch (TypeException accessError) {
            throw buildError(accessError.getMessage());
        } catch (SecurityException accessError) {
            // Thrown for user-mode DML on an object the user cannot access at all
            throw buildError(accessError.getMessage());
        }
    }

    /**
     * @param email Normalized (trimmed, lower-case) customer email
     * @return The Id of the customer with that email, creating the customer when none exists
     */
    private static Id findOrCreateCustomerId(String email) {
        List<Customer__c> existing = [
            SELECT Id
            FROM Customer__c
            WHERE Email__c = :email
            WITH USER_MODE
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        Customer__c customer = new Customer__c(Name = email, Email__c = email);
        insert as user customer;
        return customer.Id;
    }

    private static AuraHandledException buildError(String message) {
        AuraHandledException error = new AuraHandledException(message);
        error.setMessage(message);
        return error;
    }
}
