import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getComments from '@salesforce/apex/TicketController.getComments';
import addComment from '@salesforce/apex/TicketController.addComment';

const GENERIC_ERROR = 'Something went wrong while saving the comment.';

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
 * Shows one ticket with its comments and lets the user add a public comment.
 * Works on the Ticket__c record page (recordId is injected) or inside another component that sets it.
 */
export default class TicketDetail extends LightningElement {
    @api recordId;

    comments = [];
    commentsError;
    newComment = '';
    isSaving = false;
    wiredCommentsResult;

    @wire(getComments, { ticketId: '$recordId' })
    wiredComments(result) {
        // Keep the whole result: refreshApex needs it after a comment is saved.
        this.wiredCommentsResult = result;
        const { data, error } = result;
        if (data) {
            this.comments = data.map((comment) => ({
                id: comment.Id,
                body: comment.Body__c,
                isInternal: comment.Is_Internal__c,
                visibilityLabel: comment.Is_Internal__c ? 'Internal' : 'Public',
                badgeClass: comment.Is_Internal__c ? 'slds-badge slds-theme_warning' : 'slds-badge',
                author: comment.CreatedBy?.Name,
                createdDate: comment.CreatedDate
            }));
            this.commentsError = undefined;
        } else if (error) {
            this.comments = [];
            this.commentsError = reduceError(error);
        }
    }

    get hasComments() {
        return this.comments.length > 0;
    }

    handleCommentChange(event) {
        this.newComment = event.target.value;
    }

    async handleAddComment() {
        const textarea = this.template.querySelector('lightning-textarea');
        if (this.isSaving || !textarea.reportValidity()) {
            return;
        }

        this.isSaving = true;
        try {
            await addComment({ ticketId: this.recordId, body: this.newComment });
            this.newComment = '';
            await refreshApex(this.wiredCommentsResult);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Comment added',
                    message: 'Your comment was saved.',
                    variant: 'success'
                })
            );
        } catch (error) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Could not add comment',
                    message: reduceError(error),
                    variant: 'error'
                })
            );
        } finally {
            this.isSaving = false;
        }
    }
}
