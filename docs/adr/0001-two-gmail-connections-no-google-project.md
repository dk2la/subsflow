# Two ways to connect Gmail, and no Google project of our own

The app reads several Gmail mailboxes belonging to one person. Google's Personal mode authorizes only the account that created the project, and an unverified External project adds setup and warning screens. Instead, each Mailbox connects through either an app password (IMAP) or Composio (its own Google sign-in), and the owner can switch between them at any time.

## Consequences

- An app password gives broad access to the mailbox but stays on the owner's devices. With Composio, its servers hold full mailbox access by default and emails pass through them, even when extraction is on-device.
- Both connections must identify an email by the same Gmail message id, so switching never creates duplicates.
- Google doesn't explicitly promise that app passwords work for custom apps, so this must be tested first.
- Access that is no longer used is given up. After a switch or a disconnection, the app password leaves the Keychain, or the connection is deleted from Composio and Google's permission revoked. Whatever can't be given up is shown to the owner.
- Google revokes a permission for all of Composio's connections to one Google account. So a connection that is only replaced, or that was made with the wrong account, is deleted without revoking.
- One Composio key serves every Mailbox. A key of another Composio project can't use the existing connections, so it isn't accepted while they still work.
