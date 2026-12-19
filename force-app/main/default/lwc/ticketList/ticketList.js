import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import getTickets from '@salesforce/apex/TicketController.getTickets';
import TICKET_OBJECT from '@salesforce/schema/Ticket__c';
import STATUS_FIELD from '@salesforce/schema/Ticket__c.Status__c';
import PRIORITY_FIELD from '@salesforce/schema/Ticket__c.Priority__c';

// Combobox sentinel for "no filter". The Apex controller treats a blank value as no filter.
const ALL_VALUE = 'ALL';
const ALL_OPTION = { label: 'All', value: ALL_VALUE };
const GENERIC_ERROR = 'Something went wrong while loading tickets.';

const COLUMNS = [
    { label: 'Name', fieldName: 'Name', type: 'text' },
    { label: 'Subject', fieldName: 'Subject__c', type: 'text' },
    { label: 'Priority', fieldName: 'Priority__c', type: 'text' },
    { label: 'Status', fieldName: 'Status__c', type: 'text' },
    {
        label: 'Due Date',
        fieldName: 'Due_Date__c',
        type: 'date',
        typeAttributes: {
            year: 'numeric',
            month: 'short',
            day: '2-digit',
            hour: '2-digit',
            minute: '2-digit'
        }
    }
];

function reduceError(error) {
    if (!error) {
        return undefined;
    }
    if (Array.isArray(error.body)) {
        return error.body.map((entry) => entry.message).join(', ');
    }
    return error.body?.message || error.message || GENERIC_ERROR;
}

/**
 * Lists Ticket__c records with status and priority filters. Selecting a row fires a
 * `ticketselect` event whose detail is { ticketId }.
 */
export default class TicketList extends LightningElement {
    columns = COLUMNS;

    // Wire parameters. A blank string means "no filter".
    status = '';
    priority = '';

    tickets = [];
    selectedRowIds = [];
    hasLoaded = false;
    ticketsError;
    optionsError;
    statusPicklistOptions = [];
    priorityPicklistOptions = [];
    recordTypeId;
    wiredTicketsResult;

    /** Reloads the tickets for the current filters, e.g. after a ticket is created elsewhere. */
    @api
    async refresh() {
        if (this.wiredTicketsResult) {
            await refreshApex(this.wiredTicketsResult);
        }
    }

    @wire(getObjectInfo, { objectApiName: TICKET_OBJECT })
    wiredObjectInfo({ data, error }) {
        if (data) {
            this.recordTypeId = data.defaultRecordTypeId;
            this.optionsError = undefined;
        } else if (error) {
            this.optionsError = error;
        }
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: STATUS_FIELD })
    wiredStatusValues({ data, error }) {
        if (data) {
            this.statusPicklistOptions = data.values;
        } else if (error) {
            this.optionsError = error;
        }
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: PRIORITY_FIELD })
    wiredPriorityValues({ data, error }) {
        if (data) {
            this.priorityPicklistOptions = data.values;
        } else if (error) {
            this.optionsError = error;
        }
    }

    @wire(getTickets, { status: '$status', priority: '$priority' })
    wiredTickets(result) {
        // Keep the whole result: refreshApex needs it.
        this.wiredTicketsResult = result;
        const { data, error } = result;
        if (data) {
            this.tickets = data;
            this.ticketsError = undefined;
            this.hasLoaded = true;
        } else if (error) {
            this.tickets = [];
            this.ticketsError = error;
            this.hasLoaded = true;
        }
    }

    get statusOptions() {
        return [ALL_OPTION, ...this.statusPicklistOptions];
    }

    get priorityOptions() {
        return [ALL_OPTION, ...this.priorityPicklistOptions];
    }

    get statusValue() {
        return this.status || ALL_VALUE;
    }

    get priorityValue() {
        return this.priority || ALL_VALUE;
    }

    get isLoading() {
        return !this.hasLoaded;
    }

    get hasTickets() {
        return this.tickets.length > 0;
    }

    get showEmptyState() {
        return this.hasLoaded && !this.ticketsError && !this.hasTickets;
    }

    get errorMessage() {
        return reduceError(this.ticketsError) || reduceError(this.optionsError);
    }

    handleStatusChange(event) {
        this.status = event.detail.value === ALL_VALUE ? '' : event.detail.value;
        this.selectedRowIds = [];
    }

    handlePriorityChange(event) {
        this.priority = event.detail.value === ALL_VALUE ? '' : event.detail.value;
        this.selectedRowIds = [];
    }

    handleRowSelection(event) {
        const [selectedRow] = event.detail.selectedRows;
        if (!selectedRow) {
            return;
        }
        this.selectedRowIds = [selectedRow.Id];
        this.dispatchEvent(
            new CustomEvent('ticketselect', {
                detail: { ticketId: selectedRow.Id }
            })
        );
    }
}
