# Each device writes only its own iCloud records

The store syncs through SwiftData and the owner's private CloudKit database. When two devices change the same record, CloudKit keeps whichever change arrives last, even if it was made first: a phone that was offline for a week would undo newer edits. Instead, every record carries the name of the device that created it, and only that device changes it. A thing changed on two devices has two records, and every device picks the same one when reading. The rules are in `SyncedRecord`: what the owner did beats what the app assumed, and otherwise the latest wins.

## Consequences

- The latest change wins as a whole. If one device changes the price and another then changes the state, both offline, the earlier change is lost.
- Deleting something saves a record that says so. No record is ever removed, so a thing has at most one record per device that changed it.
- What the app can work out by itself, such as missed renewals, is worked out on reading. It is saved only together with something the owner did.
- What later Receipts change is also worked out on reading (`Reconciliation`), from the Receipts, which sync. A Scan therefore never writes to a Subscription, and it makes no difference which device ran it or when. The result depends only on the Receipts and on what the owner decided.
- For that, a stored Subscription keeps the details it started with and a list of everything the owner decided about its price, interval, next renewal and state since (`OwnerChange`), each with the time and day. `Reconciliation` goes through these and the Receipts in the order in which they happened, not in which they were found. So a new interval doesn't change how older Receipts are matched, and a period that was paid before cancelling stays usable even if its Receipt is found later.
- Undoing removes only that decision, and sets back a name, Category, link or reminder only if nothing has changed it since. What another device did meanwhile stays.
- Two devices may read one email differently before they sync. The reading that the owner confirmed or filled in counts, whichever is the latest. If each device confirmed another one, both count.
- A dismissal hides Receipts only from the review list. It never takes a Charge from something tracked, because the device where the owner dismissed it may not have known of that yet. Only Receipts dismissed before the item was confirmed stay out of it, and the item keeps the date of the newest of those.
- Two devices may have connected one Gmail address in two spellings. Findings, emails and dismissals are matched by one form of the address, whatever was stored.
- What the owner corrects while confirming a Finding is kept with the item's source, not in the Receipt, so another device's record of the same email can't replace it.
- A merge is one new Subscription that lists the ones it replaces. Those stay as they were and no longer count, so a merge can't arrive in part, an edit of one of them on another device can't bring it back, and undoing only takes the new one away. Its id follows from theirs, so the same merge on two devices is one. If two devices merged one Subscription with different others, all of them become one. Charges from before the merge are worked out from the ones it replaced. So are its price, interval, next renewal and state, until the owner changes them.
- A device's name is kept in a file outside the store and outside backups.
