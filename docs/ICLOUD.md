# Setting up and checking iCloud sync

Without this setup the app works on one device and says that it isn't syncing. On the Mac it also can't connect a
Mailbox, because the same signing gives it iCloud Keychain, where passwords are kept.

## Set up, once

Needs a paid Apple Developer Program membership, and the Account Holder or Admin role in the team.

1. On [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list), open
   **Identifiers** and add an **App ID** (type App) with an explicit bundle id of your own.
2. Add an **iCloud Container**. Its id is `iCloud.` followed by the bundle id. A container can't be deleted later.
3. In the App ID, tick **iCloud**, choose CloudKit support, and assign the container. Tick **Push Notifications**.
4. Create `App/Local.xcconfig`, which git ignores:

   ```
   DEVELOPMENT_TEAM = <team id, from Membership details>
   SUBSFLOW_BUNDLE_ID = <bundle id>
   SUBSFLOW_SYNC = YES
   ```

   If the container has another name, add `SUBSFLOW_ICLOUD_CONTAINER = <container id>`.
5. Run `xcodegen generate` in `App`, open the project in Xcode, and add your Apple Account in Xcode's settings. Xcode
   makes the profiles with automatic signing.
6. Run the app on the iPhone and on the Mac. Both must use the same Apple Account with iCloud turned on, and the iPhone
   needs Developer Mode.

CI will need the same values as GitHub Actions variables once it signs builds: `SUBSFLOW_TEAM_ID`, `SUBSFLOW_BUNDLE_ID`
and, if it differs, `SUBSFLOW_ICLOUD_CONTAINER`.

Builds run from Xcode use CloudKit's development environment. Before the first TestFlight build, save at least one of
every kind of record, then use **Deploy Schema Changes** in the [CloudKit Console](https://icloud.developer.apple.com).
After that, properties can be added but never renamed or removed.

## Check two devices by hand

Use made-up Subscriptions. iCloud usually needs up to a minute, sometimes longer. Keep the app open on both devices and
don't reopen it while waiting: changes must appear by themselves.

1. Neither device shows "Not syncing".
2. Add a Subscription on the iPhone. It appears on the Mac. Repeat from the Mac to the iPhone.
3. Edit its price on the Mac, then mark it as Cancelled on the iPhone. Each change appears on the other device.
4. Add a monthly Subscription that renews today. Tomorrow both devices show one expected Charge. Confirm it on one: it
   becomes confirmed on the other, and there is still only one.
5. Turn on Airplane Mode on the iPhone. It says that it isn't syncing. Change a price there, then change the same price
   to something else on the Mac. Turn Airplane Mode off. Both devices end with the Mac's price, which came later.
6. Quit the app on the iPhone, sign out of iCloud, and open it. The Subscriptions are still there and it says that you
   are signed out. Add one, then sign in again. It reaches the Mac.
7. In the CloudKit Console, look at the records in the private database, zone `com.apple.coredata.cloudkit.zone`. They
   hold no email text, password or key.

If you sign out of iCloud while the app is open, the system clears the app's data on that device, because it belongs to
the account. It returns when you sign in again. Only a change that hadn't synced yet is lost.
