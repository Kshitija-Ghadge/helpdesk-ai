# Helpdesk Ticket System with AI Assistant (Salesforce)

A support ticket system built on Salesforce with SLA-based due dates, auto-escalation and an AI agent.

## Features
- Custom objects: Customer, Ticket, Ticket Comment (master-detail)
- SLA hours configured with Custom Metadata (Ticket_SLA__mdt)
- Apex trigger (handler pattern) that sets the due date from SLA and blocks edits on closed tickets
- Batch + Schedulable job for ticket escalation
- LWC dashboard: ticket list with filters, new ticket form, ticket detail with comments
- Agentforce agent that answers ticket status questions through an Apex invocable action
- Permission sets, queues and a Helpdesk Lightning app

## Tech
Apex, LWC, Custom Metadata, Agentforce, SFDX

## Built with
Agentforce Vibes (AI-assisted), reviewed and tested manually.
