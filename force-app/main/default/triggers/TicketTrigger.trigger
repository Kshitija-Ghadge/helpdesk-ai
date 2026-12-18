/**
 * Routes Ticket__c trigger events to TicketTriggerHandler. Contains no business logic.
 */
trigger TicketTrigger on Ticket__c(before insert, before update) {
    TicketTriggerHandler handler = new TicketTriggerHandler();

    if (Trigger.isBefore && Trigger.isInsert) {
        handler.beforeInsert(Trigger.new);
    } else if (Trigger.isBefore && Trigger.isUpdate) {
        handler.beforeUpdate(Trigger.new, Trigger.oldMap);
    }
}
