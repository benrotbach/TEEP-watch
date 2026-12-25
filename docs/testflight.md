# To the phone and the watch, through TestFlight

Done once, by the owner of the Apple account. No key or password goes into this repository.

1. **developer.apple.com → Identifiers → App Groups:** `group.com.teepapp.app`.
2. **Identifiers → App IDs (type App, explicit):**
   - `com.teepapp.teep`: HealthKit
   - `com.teepapp.teep.watchkitapp`: HealthKit, App Groups (the group above)
   - `com.teepapp.teep.watchkitapp.face`: App Groups (the group above)
   - `com.teepapp.teep.lock`: nothing to tick. The workflow makes it when it is missing
3. **appstoreconnect.apple.com → Apps → New App:** iOS, Hebrew, bundle ID `com.teepapp.teep`. The name has to be free in the whole App Store.
4. **Users and Access → Integrations → App Store Connect API:** a key with the role App Manager. The file can be downloaded once.
5. **Codemagic → Developer Portal → Manage keys:** the key from step 4, under the name `teep`.
6. **Codemagic → the app → Environment variables:** `CERTIFICATE_PRIVATE_KEY`, group `signing`, marked Secret. A new RSA private key of 2048 bits, in PEM form.
7. Start the workflow "Send to TestFlight". Each build is for internal testers only.
8. **App Store Connect → TestFlight → Internal Testing:** a group with the owner in it, automatic distribution on.
