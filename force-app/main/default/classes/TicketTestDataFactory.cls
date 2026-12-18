/**
 * Builds Customer__c, Ticket__c and Ticket_Comment__c records for Apex tests.
 */
@IsTest
public with sharing class TicketTestDataFactory {
    public static final String DEFAULT_PRIORITY = 'Medium';

    /**
     * Creates an active Standard User holding the given permission set. Tests run as this user
     * because API 67.0 DML and SOQL enforce field-level security, which the permission sets grant.
     *
     * @param alias Unique alias for the user (maximum 8 characters)
     * @param permissionSetName API name of the permission set to assign, or blank for none
     * @return The inserted user
     */
    public static User createUserWithPermissionSet(String alias, String permissionSetName) {
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User testUser = new User(
            Alias = alias,
            Email = alias + '@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Helpdesk ' + alias,
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = alias + '.' + UserInfo.getOrganizationId() + '@example.com'
        );
        insert testUser;

        if (!String.isBlank(permissionSetName)) {
            PermissionSet permissionSet = [
                SELECT Id
                FROM PermissionSet
                WHERE Name = :permissionSetName
                LIMIT 1
            ];
            insert new PermissionSetAssignment(
                AssigneeId = testUser.Id,
                PermissionSetId = permissionSet.Id
            );
        }
        return testUser;
    }

    /**
     * @param count Number of customers to build
     * @param doInsert True to insert the customers
     * @return Customers with unique email addresses
     */
    public static List<Customer__c> createCustomers(Integer count, Boolean doInsert) {
        List<Customer__c> customers = new List<Customer__c>();
        for (Integer index = 0; index < count; index++) {
            customers.add(
                new Customer__c(
                    Name = 'Test Customer ' + index,
                    Email__c = 'test.customer' + index + '@example.com'
                )
            );
        }
        if (doInsert) {
            insert customers;
        }
        return customers;
    }

    /**
     * @param count Number of tickets to build
     * @param customerId Customer the tickets belong to
     * @param priority Priority__c value for every ticket
     * @param doInsert True to insert the tickets
     * @return Tickets that satisfy the required-field validation rules
     */
    public static List<Ticket__c> createTickets(
        Integer count,
        Id customerId,
        String priority,
        Boolean doInsert
    ) {
        List<Ticket__c> tickets = new List<Ticket__c>();
        for (Integer index = 0; index < count; index++) {
            tickets.add(
                new Ticket__c(
                    Subject__c = 'Test ticket ' + index,
                    Customer__c = customerId,
                    Priority__c = priority
                )
            );
        }
        if (doInsert) {
            insert tickets;
        }
        return tickets;
    }
}
