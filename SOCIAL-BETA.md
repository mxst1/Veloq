# Private two-iPhone beta

Veloq's recorder and garage remain usable without an account. Crew is opt-in. The hosted beta IPA is configured for the owner's free Supabase HTTPS project; no PC or VPN is required. This does not establish production uptime or physical-device acceptance. The private Python development service remains a separate self-hosted option.

## Before inviting anyone

- Install the same tested hosted-beta IPA on two consenting users' iPhones by their own signing method. Use disposable test Veloq credentials and do not reuse passwords.
- The hosted beta is invite-only. Ask the organizer for a separately provisioned Auth account; sign in before choosing a handle and display name. Public signup is disabled on the service and in this app build. Never share a tester's password. A future email-confirmed signup build may be enabled using `VELOQ_HOSTED_SIGNUP_ENABLED=YES` only with a corresponding authorized service change and working confirmation-email delivery. Built-in delivery has limits; no paid SMTP service is assumed.
- Check the managed schema and the active 30-second clean-up job before testing real location sharing. See [Supabase setup and gates](supabase/README.md). Never include a database password, service-role key or Auth token in a build.

### Separate self-hosted Python option

For a development build without hosted project configuration, keep the Python service on loopback on your Windows PC. For cross-device testing, give only intended devices access through an authenticated private network with trusted HTTPS. Do not open a router port, use a public tunnel, or disable certificate verification.
- One zero-cost beta option is a Tailscale Personal network with Tailscale Serve; it requires the owner and testers to install/sign in to Tailscale, approve HTTPS configuration, and restrict access to the intended Veloq server and port only. A free tier is for private beta access, not a public app deployment. Your PC must stay awake and connected.
- For that option, follow the [private dev server guide](https://tailscale.com/docs/use-cases/application-testing/share-local-dev-server-with-team) and [access control documentation](https://tailscale.com/docs/features/access-control). Use Serve rather than Funnel. Prefer a dedicated device or strictly scoped access rules; do not share your entire PC or home network with testers. Keep service authentication enabled. Use a trusted HTTPS hostname and ensure the proxy does not log credentials, invite codes or location data. See [server/README.md](server/README.md) for service configuration.
- Self-hosted accounts are independent of hosted Auth accounts. Building a self-hosted Veloq app does not set up a private network or VPN.

## Real-device acceptance (setup while parked)

1. For the hosted beta, the organizer provisions two separate authorized disposable accounts; on each iPhone open Crew, sign in and create a profile. For the self-hosted option, start the development server with a fresh private test database; choose the same HTTPS origin and create two disposable handle/password accounts.
2. Send a friend request from A and accept on B; verify both lists refresh. An unrelated account must be unable to view friend-only profiles or party positions.
3. Add or choose a vehicle on A, then inspect A's profile on B before publishing: no local vehicle should appear. Explicitly publish just a chosen label/make/model; verify B now sees it, and verify unpublishing restores the empty view. Repeat with removal of friendship. Confirm local garage and drive history still exist.
4. A creates a party; B previews its private code before joining. Confirm roster and expiry. Joining must not publish either phone's location. Replay data must never be eligible for sharing.
5. On an active recorded trip, have a passenger operate the devices for testing. With participants' consent, turn on location sharing for A only. B should see A's latest accepted pin; A should not see a location for B until B explicitly opts in. Do not use live positions for navigation or unsafe driving decisions.
6. Stop sharing, pause or finish the drive, background the app, and leave the party. Each should stop local publication. At 30 seconds after the last fix it is no longer readable; after 60 seconds without a fresh publish, the sharing lease expires. The hosted 30-second cron job clears stale coordinates and expired rows even without client polling; failed jobs can delay physical cleanup without making a stale pin readable. Relaunching must never auto-enable sharing.
7. Confirm export, sign out, and delete the disposable test account. Check the other account no longer sees shared vehicle details or live party positions. Confirm local trips remain untouched. For self-hosted testing only, remove a disposable test database after stopping the service and obtaining tester consent; never delete a shared hosted project as a substitute for account deletion.
8. While disconnected, verify the recorder, History, Driver record and garage still work. Reconnect and repeat the explicit sharing consent flow.

Record build revision, device/iOS versions, observed steps, and errors (do not capture real locations, credentials, invite codes or identifiable private routes). Backend integration and simulated UI tests alone do not certify cross-device operation.
