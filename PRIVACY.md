# Where a drive goes

Veloq writes routes and vehicle photos into its iOS application container. The logbook folder is excluded from device backups and uses file protection that allows a recording to continue after the first unlock. Settings are stored in app preferences.

**Location** is requested at Start Drive. The app enables background location for an active recording and stops its location and motion sessions on pause or finish. A denied permission leaves the record button idle. Approximate location can prevent the recorder from obtaining usable fixes.

**Motion** helps screen estimates during recording. **Vehicle photos** come from the system picker; the selected image is downsampled and re-encoded for the garage.

**Maps** can use Apple MapKit or Veloq's native MapLibre styles (Midnight, Mono and Pulse) with OpenFreeMap/OpenStreetMap data. Midnight is the proposed default for new installs, but custom tiles require confirmation through the welcome screen's map-provider disclosure or the explicit setting in Settings. A default preference, an older record or a settings reset alone is not consent. Apple Maps is used instead while consent is missing, for selected Apple appearances, or when the custom renderer cannot show a map. Selecting an Apple appearance or switching off OpenFreeMap stops future custom tile requests; it cannot recall earlier requests. Re-enabling the provider after opting out requires another affirmative setting change.

Map providers receive requests for the areas you view, along with ordinary network details such as your IP address and request time. Requests as the camera follows a drive or displays a saved route may reveal the surrounding area; they are **not** uploads of your recorded GPX, track points, speed series, notes or trip database. Veloq draws its recorded route locally over the basemap. Basemap detail depends on the tiles available on the device and provider availability. The instrument recorder and inspection of saved numbers do not require a basemap or a network connection. The debug local-map UI fixture does not request external OpenFreeMap tiles.

**Exports** include precise locations and timestamps. Choosing GPX or CSV in Drive actions opens the system file exporter. The destination is up to the person exporting. Deleting a drive removes its samples and recalculates the driver record. Copies previously exported are managed at their destination.

The local-only workflow has no account requirement, analytics SDK or ad network. Its privacy manifest declares app-local preferences and the clock used to check motion sample age. [Apple’s required-reason API reference](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)


## Optional private connection

Social is disabled unless a service is explicitly configured. The development identity is a user-selected handle, display name and salted password verifier; authentication tokens are stored in the device Keychain. Accounts and friendship do not expose saved drives. Garage sharing is separate: only an explicitly published vehicle label, make and model are visible to accepted friends. The service stores an opaque vehicle identifier to update or remove that card. Unpublishing or ending the friendship removes future access; independent copies cannot be recalled. Photos, modifications, VINs, routes and exact vehicle history remain local. The service stores relationships and ephemeral private party memberships. The host and invite code are visible to party members; a join preview excludes locations.

Live sharing is off by default and requires affirmative consent for each session. Only a recent accepted coordinate and timestamp from an ongoing drive are sent while the app is foreground-active; no speed or recorded route is transmitted. Pausing, leaving, expiry, sign-out or backgrounding stops local publication. Offline revocation may not reach the server immediately, so the last pin expires within 30 seconds, and its sharing lease expires after 60 seconds. Server memory holds only the latest pin; no account can retrieve a pin history. A screenshot or recipient copy cannot be recalled.

The optional summary vault sends only user-selected dates, durations and distances; no routes, speed series, vehicle data or photos in summary records. Local recordings are independent of accounts and the service. Account export/deletion affects data on the service, not independent device records or previously exported files. The development service stores SQLite data on its host and does not constitute an approved production privacy or security system. Secure deployment, verified identities, policy and review are required before a public release.

Foreground auto-start watches vehicle motion only when explicitly armed for a single trip, and starts normal location recording after sustained motion. It does not silently run after the app closes. Private authorized-course estimates are derived on-device from the designated recording.
