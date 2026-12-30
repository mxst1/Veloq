# Where a drive goes

Veloq writes routes and vehicle photos into its iOS application container. The logbook folder is excluded from device backups and uses file protection that allows a recording to continue after the first unlock. Settings are stored in app preferences.

**Location** is requested at Start Drive. The app enables background location for an active recording and stops its location and motion sessions on pause or finish. A denied permission leaves the record button idle. Approximate location can prevent the recorder from obtaining usable fixes.

**Motion** helps screen estimates during recording. **Vehicle photos** come from the system picker; the selected image is downsampled and re-encoded for the garage.

**Maps** use Apple MapKit. Apple supplies the basemap and may receive the region being viewed. The stored route overlay is drawn by Veloq. Recording and inspection of saved numbers work offline. Basemap detail depends on the tiles available on the device.

**Exports** include precise locations and timestamps. Choosing GPX or CSV in Drive actions opens the system file exporter. The destination is up to the person exporting. Deleting a drive removes its samples and recalculates the driver record. Copies previously exported are managed at their destination.

Stage 1 has no account, analytics SDK, ad network or location-sharing service. Its privacy manifest declares app-local preferences and the clock used to check motion sample age. [Apple’s required-reason API reference](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)

