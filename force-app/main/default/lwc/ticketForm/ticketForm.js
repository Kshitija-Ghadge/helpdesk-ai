import { LightningElement, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import createTicket from '@salesforce/apex/TicketController.createTicket';
import TICKET_OBJECT from '@salesforce/schema/Ticket__c';
import PRIORITY_FIELD from '@salesforce/schema/Ticket__c.Priority__c';

const GENERIC_ERROR = 'Something went wrong while creating the ticket.';

function reduceError(error) {
    if (!error) {
        return GENERIC_ERROR;
    }
    if (Array.isArray(error.body)) {
        return error.body.map((entry) => entry.message).join(', ');
    }
    return error.body?.message || error.message || GENERIC_ERROR;
}

/**
 * Form for raising a ticket. Calls TicketController.createTicket imperatively, shows a toast and
 * fires `ticketcreated` with detail { ticketId } on success.
 */
export default class TicketForm extends LightningElement {
    customerEmail = '';
    subject = '';
    description = '';
    priority = '';

    isSaving = false;
    priorityOptions = [];
    recordTypeId;

    @wire(getObjectInfo, { objectApiName: TICKET_OBJECT })
    wiredObjectInfo({ data }) {
        if (data) {
            this.recordTypeId = data.defaultRecordTypeId;
        }
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: PRIORITY_FIELD })
    wiredPriorityValues({ data }) {
        if (data) {
            this.priorityOptions = data.values;
        }
    }

    handleChange(event) {
        const { name, value } = event.target;
        this[name] = value;
    }

    /** Runs reportValidity on every input so all problems show at once, not just the first. */
    validateInputs() {
        return [...this.template.querySelectorAll('[data-field]')].reduce(
            (allValid, input) => input.reportValidity() && allValid,
            true
        );
    }

    async handleSubmit() {
        if (this.isSaving || !this.validateInputs()) {
            return;
        }

        this.isSaving = true;
        try {
            const ticketId = await createTicket({
                customerEmail: this.customerEmail,
                subject: this.subject,
                description: this.description,
                priority: this.priority
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Ticket created',
                    message: 'The ticket was created successfully.',
                    variant: 'success'
                })
            );
            this.resetForm();
            this.dispatchEvent(new CustomEvent('ticketcreated', { detail: { ticketId } }));
        } catch (error) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Could not create ticket',
                    message: reduceError(error),
                    variant: 'error'
                })
            );
        } finally {
            this.isSaving = false;
        }
    }

    resetForm() {
        this.customerEmail = '';
        this.subject = '';
        this.description = '';
        this.priority = '';
    }
}
