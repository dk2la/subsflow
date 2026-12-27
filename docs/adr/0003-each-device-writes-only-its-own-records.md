# Each device writes only its own iCloud records

The store syncs through SwiftData and the owner's private CloudKit database. When two devices change the same record, CloudKit keeps whichever change arrives last, even if it was made first: a phone that was offline for a week would undo newer edits. Instead, every record carries the name of the device that created it, and only that device changes it. A thing changed on two devices has two records, and every device picks the same one when reading. The rules are in `SyncedRecord`: what the owner did beats what the app assumed, and otherwise the latest wins.

## Consequences

- The latest change wins as a whole. If one device changes the price and another then changes the state, both offline, the earlier change is lost.
- Deleting something saves a record that says so. No record is ever removed, so a thing has at most one record per device that changed it.
- What the app can work out by itself, such as missed renewals, is worked out on reading. It is saved only together with something the owner did.
- A device's name is kept in a file outside the store and outside backups.
