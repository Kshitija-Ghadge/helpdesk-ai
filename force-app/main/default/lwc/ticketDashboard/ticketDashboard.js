import { LightningElement } from 'lwc';

/**
 * Helpdesk dashboard: a ticket list and a new-ticket form on the left, the selected ticket on the
 * right. Selecting a row shows that ticket's detail, and creating a ticket refreshes the list.
 */
export default class TicketDashboard extends LightningElement {
    selectedTicketId;

    handleTicketSelect(event) {
        this.selectedTicketId = event.detail.ticketId;
    }

    handleTicketCreated() {
        this.refs.ticketList.refresh();
    }
}
