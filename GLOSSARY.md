# Subsflow

A personal app for one person to keep track of what they pay for, found by reading receipts in their email or entered by hand.

## Language

### What is paid for

**Subscription**:
A service or obligation that renews automatically until it is cancelled, at any interval. Includes free trials that convert to paid, and rent or utilities when they renew this way.
_Avoid_: Plan, membership, recurring payment

**Usage-based Service**:
An ongoing service charged by consumption, with no fixed amount per period.
_Avoid_: Pay-as-you-go, metered subscription

**Charge**:
A single amount taken for a Subscription or Usage-based Service on a date. It is confirmed when a Receipt or the owner supports it, and expected when the renewal date passed without evidence.
_Avoid_: Payment, transaction

**Category**:
The area of life something paid for belongs to, such as Entertainment, Work, AI Tools or Home. Each item has one.
_Avoid_: Tag, type

### Subscription states

**Trial**:
A Subscription that is free or discounted for now and will convert to its regular price.

**Active**:
A Subscription that will renew at its next renewal date.

**Cancelled**:
A Subscription that will not renew but remains usable until its paid period finishes. The owner cancels with the provider; the app only records it.
_Avoid_: Inactive, expired

**Ended**:
A Subscription that is no longer usable or charged.
_Avoid_: Cancelled, archived

### Detection

**Mailbox**:
An email account the owner has connected so its receipts can be read.
_Avoid_: Account, inbox

**Receipt**:
An email that is evidence of a charge, a renewal or the start of a trial.
_Avoid_: Invoice, bill

**Scan**:
A search of one or more Mailboxes for Receipts within a chosen time range.
_Avoid_: Import, sync

**Finding**:
Something a Scan believes is newly paid for, waiting for the owner to confirm, edit or dismiss it. It is not tracked until confirmed.
_Avoid_: Suggestion, candidate, detected subscription

**Notice**:
Something unusual that a later Receipt showed about a Subscription: a price change, a Charge after it was Cancelled, or a new Trial after it Ended. It stays until the owner has seen it.
_Avoid_: Alert, notification, warning
