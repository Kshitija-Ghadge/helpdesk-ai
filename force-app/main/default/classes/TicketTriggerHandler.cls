/**
 * Implements the Ticket__c before-insert and before-update rules:
 * <ul>
 *   <li>Insert: set Due_Date__c to now plus the SLA hours configured for the ticket's Priority__c
 *       in Ticket_SLA__mdt.</li>
 *   <li>Update: block any change to a ticket whose previous Status__c was Closed.</li>
 * </ul>
 * All logic is bulk safe: SLA configuration is read once per transaction through
 * Ticket_SLA__mdt.getAll() (no SOQL), and there is no DML.
 */
public with sharing class TicketTriggerHandler {
    @TestVisible
    private static final String STATUS_CLOSED = 'Closed';
    @TestVisible
    private static final String CLOSED_TICKET_ERROR = 'Closed tickets cannot be edited';

    /**
     * Transaction-scoped cache of SLA hours keyed by Priority__c value. Loaded lazily from
     * Ticket_SLA__mdt; tests may assign it directly to supply known values.
     */
    @TestVisible
    private static Map<String, Decimal> slaHoursByPriority;

    /**
     * Sets Due_Date__c on new tickets from the SLA hours for their Priority__c. A ticket whose
     * priority is blank, or has no active SLA record, keeps its existing Due_Date__c.
     *
     * @param newTickets The tickets being inserted (Trigger.new)
     */
    public void beforeInsert(List<Ticket__c> newTickets) {
        if (newTickets == null || newTickets.isEmpty()) {
            return;
        }
        assignDueDates(newTickets);
    }

    /**
     * Blocks edits to tickets that were Closed before this update.
     *
     * @param updatedTickets The tickets with their new values (Trigger.new)
     * @param oldTicketsById The tickets with their previous values (Trigger.oldMap)
     */
    public void beforeUpdate(List<Ticket__c> updatedTickets, Map<Id, Ticket__c> oldTicketsById) {
        if (updatedTickets == null || updatedTickets.isEmpty() || oldTicketsById == null) {
            return;
        }
        blockEditsToClosedTickets(updatedTickets, oldTicketsById);
    }

    private void assignDueDates(List<Ticket__c> tickets) {
        Map<String, Decimal> hoursByPriority = getSlaHoursByPriority();
        if (hoursByPriority.isEmpty()) {
            return;
        }

        Datetime currentTime = Datetime.now();
        for (Ticket__c ticket : tickets) {
            if (String.isBlank(ticket.Priority__c)) {
                continue;
            }
            Decimal slaHours = hoursByPriority.get(ticket.Priority__c);
            if (slaHours == null) {
                continue;
            }
            ticket.Due_Date__c = currentTime.addHours(slaHours.intValue());
        }
    }

    private void blockEditsToClosedTickets(
        List<Ticket__c> updatedTickets,
        Map<Id, Ticket__c> oldTicketsById
    ) {
        for (Ticket__c ticket : updatedTickets) {
            Ticket__c previousTicket = oldTicketsById.get(ticket.Id);
            if (previousTicket != null && previousTicket.Status__c == STATUS_CLOSED) {
                ticket.addError(CLOSED_TICKET_ERROR);
            }
        }
    }

    private static Map<String, Decimal> getSlaHoursByPriority() {
        if (slaHoursByPriority == null) {
            slaHoursByPriority = new Map<String, Decimal>();
            for (Ticket_SLA__mdt sla : Ticket_SLA__mdt.getAll().values()) {
                if (!String.isBlank(sla.Priority__c) && sla.Due_Hours__c != null) {
                    slaHoursByPriority.put(sla.Priority__c, sla.Due_Hours__c);
                }
            }
        }
        return slaHoursByPriority;
    }
}
