# No server, and on-device extraction by default

Receipts are private financial data, so the app has no server of its own: each device reads Gmail directly and syncs through the owner's private iCloud. Details are extracted by Apple's on-device model by default. OpenRouter, with the owner's API key and chosen model, is an explicit opt-in for better accuracy, and it receives only emails that look like receipts. Email text is not stored, only the extracted details and a link to the original.
