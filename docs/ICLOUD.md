# Setting up and checking iCloud sync and widgets

Without this setup the app works on one device and says that it isn't syncing, and its widgets say that they aren't set
up. On the Mac it also can't connect a Mailbox, because the same signing gives it iCloud Keychain, where passwords are
kept.

## Set up, once

Needs a paid Apple Developer Program membership, and the Account Holder or Admin role in the team.

1. On [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list), open
   **Identifiers** and add an **App ID** (type App) with an explicit bundle id of your own.
2. Add an **iCloud Container**. Its id is `iCloud.` followed by the bundle id. A container can't be deleted later.
3. In the App ID, tick **iCloud**, choose CloudKit support, and assign the container. Tick **Push Notifications**.
4. For the widgets, add an **App Group**. Its id is `group.` followed by the bundle id. Then add a second **App ID**,
   which is the first bundle id followed by `.widget`. In both App IDs, tick **App Groups** and assign the group.
5. Create `App/Local.xcconfig`, which git ignores:

   ```
   DEVELOPMENT_TEAM = <team id, from Membership details>
   SUBSFLOW_BUNDLE_ID = <bundle id>
   SUBSFLOW_SYNC = YES
   ```

   If the container has another name, add `SUBSFLOW_ICLOUD_CONTAINER = <container id>`. If the App Group has another
   name, add `SUBSFLOW_APP_GROUP = <group id>`.
6. Run `xcodegen generate` in `App`, open the project in Xcode, and add your Apple Account in Xcode's settings. Xcode
   makes the profiles with automatic signing.
7. Run the app on the iPhone and on the Mac. Both must use the same Apple Account with iCloud turned on, and the iPhone
   needs Developer Mode.

The TestFlight workflow takes the same values from GitHub Actions variables. [README.md](../README.md) lists them.

## Deploy the schema

Builds run from Xcode use CloudKit's development environment. TestFlight and App Store builds use production, which only
knows what was deployed to it. Before a release that adds a kind of record or a property:

1. Build the Mac app with the setup above, and start it once like this. It creates every kind of record in the
   development environment and then quits.

   ```sh
   SUBSFLOW_CREATE_SCHEMA=1 <path to Subsflow.app>/Contents/MacOS/Subsflow
   ```

2. In the [CloudKit Console](https://icloud.developer.apple.com), use **Deploy Schema Changes** and check the list.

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
   hold no email text, password or key. The only exception is the sender and subject of a Receipt that waits in the
   review list because it couldn't be read. Once it has been dealt with, and each device has Scanned again, they are gone.

If you sign out of iCloud while the app is open, the system clears the app's data on that device, because it belongs to
the account. It returns when you sign in again. Only a change that hadn't synced yet is lost.

## Check the widgets by hand

On the iPhone and on the Mac, with made-up Subscriptions:

1. Open the app once, then add the small, medium and large widget. They show the next renewals.
2. Change a price in the app. The widgets show the new price.
3. Tap a row in the medium widget, and then the small widget, once with the app open and once after quitting it. The
   app opens that Subscription.
4. Switch between light and dark. Text is set in Inter, as in the app.
5. Add a daily Subscription that renews today, and quit the app. After midnight the widgets show tomorrow's date
   without the app being opened.

A change from another device reaches the widgets once the app on this device has received it.

## Check Scans in the background by hand

On an iPhone, because the Simulator gives no time in the background. Background App Refresh must be on, and a Mailbox must
have been Scanned once.

1. Leave the app for more than a day without opening it. The Mailbox then shows a last Scan from that time. iOS may take
   longer, and gives no time to an app that the owner closed in the app switcher.
2. To not wait, run the app from Xcode, leave it once and come back. After an hour, pause it in the debugger and enter this
   with the app's bundle id. Then continue.

   ```
   e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"<bundle id>.refresh"]
   ```

   With `_simulateExpirationForTaskWithIdentifier` during the Scan, it stops, and the next one carries on.
