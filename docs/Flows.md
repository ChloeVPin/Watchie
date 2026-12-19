# From Stats to Watchie

Count a flow once per user goal and entry point, regardless of the metric, scroll position or widget variant. The Stats 3.1.4 capture index and samples 02, 09 and 30 suggest 12 flows. Watchie covers seven of these flows. Keep Awake adds a separate eighth goal. This counts navigation paths, not clicks or measured task time.

| Stats goal | Images | Watchie destination | Decision |
| --- | --- | --- | --- |
| Read the strip, scan the dashboard (2) | 00, 12–13 | 1. Read the selected menu values, 2. Open overview | Essential for quick checks |
| Inspect a popup, explore a full module (2) | 01–07, 14–16, 23–25, 30–32, 38–40, 53–56 | 3. Open history, 4. Identify heavy processes | Consolidate detail and load attribution in one panel |
| Enable modules, customize widgets, configure popups (3) | 08–10, 17–21, 26–28, 33–36, 41–45, 47–51, 57–62 | 5. Choose the two featured metrics, visible rows and menu values | Consolidate duplicate controls, defer extra layouts until needed |
| Set global preferences (1) | 71–74 | 6. Adjust refresh, login and appearance | Essential, shared settings |
| Configure alerts (1) | 11, 22, 29, 37, 46, 52, 63 | 7. Set thresholds in Alerts | Opt in through macOS and send a test notification |
| Manage accessories, clocks, remote access (3) | 64–70 | Deferred | Revisit with paired devices, time zone use cases and an account security review |

A process list is part of Stats inspection in 02. Watchie counts it separately as a destination within detail. No connected-device or authenticated flows were inferred. Raw probes without supported access stay unavailable.

## Remaining scope

| Item | Status | What would change it |
| --- | --- | --- |
| Remote monitoring and accounts | Explicitly deferred | A requirement for remote access and a review of authentication and data handling |
| Connected Bluetooth devices | Explicitly deferred | A paired-device workflow and a permission and battery reporting test |
| Clock and world clocks | Explicitly deferred | A time-zone task the system clock cannot cover |
| Every Stats widget and popup template | Explicitly deferred | A specific task the current menu readings, featured cards and charts cannot support |


The overview and detail screens cover the current local monitoring tasks. A separate dashboard would duplicate these entry points. There is no account, telemetry service, privileged helper or notarization step. See [validation limits](Build.md#coverage-limits) for checks still outstanding.
