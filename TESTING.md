# How to check a drive

## Automated checks

The Swift package includes a two-hour trace at 20 m/s. Its expected totals are 144 km and 7,200 moving seconds. Shorter fixtures cover irregular sample times, parked drift, implausible jumps, invalid accuracy, stale timestamps, velocity fallback, GPS loss, motion confidence, pause accounting, unit conversion and participation XP.

Database tests reopen a live session, migrate an existing drive, reject a newer schema and verify cascading deletion. One test forces the point insert to fail after the summary update. Reading the record must show the original distance and point count.

The iPhone scheme exercises the production interface with a Debug-only isolated data store. One flow delivers timestamped positions through the simulator's Core Location service. A second uses the replay lab to record, pause, resume, save and inspect a drive. The suite also restarts an interrupted drive, denies location permission, changes themes and inspects the garage. The workflow builds Release separately and saves screenshots as XCTest attachments.

## Device acceptance

A simulator exercises the pipeline with controlled inputs. Real GPS error depends on the receiver, mounting position, surroundings and iOS delivery cadence. Road accuracy, endurance, and locked-screen recording are pending physical-device validation.

| Check | Procedure | Record |
| --- | --- | --- |
| Parked drift | Leave a mounted phone still for ten minutes under open sky, then repeat near tall buildings. | Odometer change, displayed speed distribution, accuracy range |
| Reference route | Use a passenger-operated phone and an independent timestamped reference receiver on a known route. Include stops and turns. | Time-aligned speed error, distance error, peak lag and route deviations |
| GPS loss | Include a covered section. Inspect both the map and GPX afterward. | Gap duration, segment boundaries and resumed fix quality |
| Screen locked | Start in the foreground, lock for at least 20 minutes, then finish. Repeat in airplane mode with location enabled. | Missing points, duration, battery change and exported distance |
| Interruption | Background, terminate, relaunch, resume and save. | Last committed point and the absence of distance across the interruption |
| Motion | Compare mounted and handheld phone runs with a passenger operating the device. | Missing estimates, spurious braking and sign of lateral estimates |

Initial acceptance targets under open sky are at most 10 m of parked distance in ten minutes, route length within 2% of a reference route at least 5 km long, and steady-speed absolute error within 5 km/h for 95% of aligned samples. These are field-test targets. Record the proportion of missing samples separately so that dropping difficult readings cannot make a run look more accurate.

For each run, note the iPhone model, iOS version, mounting position, start/end times and reference instrument. Keep routes private. Check the reference receiver's own uncertainty before interpreting a difference.

