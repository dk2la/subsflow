# Each device writes only its own iCloud records

The store syncs through SwiftData and the owner's private CloudKit database. When two devices change the same record, CloudKit keeps whichever change arrives last, even if it was made first: a phone that was offline for a week would undo newer edits. Instead, every record carries the name of the device that created it, and only that device changes it. A thing changed on two devices has two records, and every device picks the same one when reading. The rules are in `SyncedRecord`: what the owner did beats what the app assumed, and otherwise the latest wins.

## Consequences

- The latest change wins as a whole. If one device changes the price and another then changes the state, both offline, the earlier change is lost.
- Deleting something saves a record that says so. No record is ever removed, so a thing has at most one record per device that changed it.
- What the app can work out by itself, such as missed renewals, is worked out on reading. It is saved only together with something the owner did.
- What later Receipts change is also worked out on reading (`Reconciliation`), from the Receipts, which sync. A Scan therefore never writes to a Subscription, and it makes no difference which device ran it or when. Each Subscription keeps the day the owner last decided its price, renewal and state, and only later Receipts change them. Undoing brings back what was stored before, and the Receipts found since still count.
- What the owner corrects while confirming a Finding is kept with the item's source, not in the Receipt, so another device's record of the same email can't replace it.
- A merge is one new Subscription that lists the ones it replaces. Those stay as they were and no longer count, so a merge can't arrive in part, an edit of one of them on another device can't bring it back, and undoing only takes the new one away. Its id follows from theirs, so the same merge on two devices is one. If two devices merged one Subscription with different others, all of them become one. Charges from before the merge are worked out from the ones it replaced. So are its price, interval, next renewal and state, until the owner changes them.
- A device's name is kept in a file outside the store and outside backups.
