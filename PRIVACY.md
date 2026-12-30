# Where a drive goes

Veloq writes routes and vehicle photos into its iOS application container. The logbook folder is excluded from device backups and uses file protection that allows a recording to continue after the first unlock. Settings are stored in app preferences.

**Location** is requested at Start Drive. The app enables background location for an active recording and stops its location and motion sessions on pause or finish. A denied permission leaves the record button idle. Approximate location can prevent the recorder from obtaining usable fixes.

**Motion** helps screen estimates during recording. **Vehicle photos** come from the system picker; the selected image is downsampled and re-encoded for the garage.

**Maps** use Apple MapKit. Apple supplies the basemap and may receive the region being viewed. The stored route overlay is drawn by Veloq. Recording and inspection of saved numbers work offline. Basemap detail depends on the tiles available on the device.

**Exports** include precise locations and timestamps. Choosing GPX or CSV in Drive actions opens the system file exporter. The destination is up to the person exporting. Deleting a drive removes its samples and recalculates the driver record. Copies previously exported are managed at their destination.

The local-only workflow has no account requirement, analytics SDK or ad network. Its privacy manifest declares app-local preferences and the clock used to check motion sample age. [Apple’s required-reason API reference](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)


## Optional private connection

Social is disabled unless a service is explicitly configured. The development identity is a user-selected handle, display name and salted password verifier; authentication tokens are stored in the device Keychain. Accounts and friendship do not expose saved drives. The service stores relationships and ephemeral private party memberships. The host and invite code are visible to party members; a join preview excludes locations.

Live sharing is off by default and requires affirmative consent for each session. Only a recent accepted coordinate and timestamp from an ongoing drive are sent while the app is foreground-active; no speed or recorded route is transmitted. Pausing, leaving, expiry, sign-out or backgrounding stops local publication. Offline revocation may not reach the server immediately, so the last pin expires within 30 seconds, and its sharing lease expires after 60 seconds. Server memory holds only the latest pin; no account can retrieve a pin history. A screenshot or recipient copy cannot be recalled.

The optional summary vault sends only user-selected dates, durations and distances; no routes, speed series, vehicle data or photos. Local recordings are independent of accounts and the service. Account export/deletion affects data on the service, not independent device records or previously exported files. The development service stores SQLite data on its host and does not constitute an approved production privacy or security system. Secure deployment, verified identities, policy and review are required before a public release.

Foreground auto-start watches vehicle motion only when explicitly armed for a single trip, and starts normal location recording after sustained motion. It does not silently run after the app closes. Private authorized-course estimates are derived on-device from the designated recording.