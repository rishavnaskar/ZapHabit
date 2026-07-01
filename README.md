# ZapHabit ⚡

**Pavlok's #1 user complaint is BLE reliability — "it won't stay connected, it won't reconnect, it loses my data." This is the connection layer I'd ship to fix that, wrapped in a working habit app.**

Built as a focused engineering artifact for Pavlok's Flutter Developer role: not a feature-for-feature clone, but a deep attack on the hardest problem in the product — keeping a phone↔wearable link trustworthy — plus enough product surface (habits, stimulus-control triggers, an escalating Shock Clock) to show the reliability layer serving a real app.

| Habits | Trigger fires | Shock Clock | Back-off, visible | Recovered |
|---|---|---|---|---|
| ![](docs/screenshots/habits.png) | ![](docs/screenshots/trigger-fired.png) | ![](docs/screenshots/alarm-ringing.png) | ![](docs/screenshots/reconnecting-backoff.png) | ![](docs/screenshots/recovered.png) |

## The thesis

Reading the [App Store reviews](https://apps.apple.com/us/app/pavlok/id1537943606?see-all=reviews), [Play Store reviews](https://play.google.com/store/apps/details?id=com.pavlok3.core) and Pavlok's public bug board, the same failure keeps coming back:

| Real user complaint | What answers it here |
|---|---|
| "Doesn't stay connected / can't reconnect" | `ConnectionManager` — a reconnection state machine with exponential back-off + full jitter that owns the *intent* to stay connected ([lib/device/connection_manager.dart](lib/device/connection_manager.dart)) |
| "Sleep / steps / alarms lost constantly" | Write-ahead outbox: every command is persisted **before** delivery is attempted, queues while offline, flushes on reconnect ([lib/data/sync/sync_service.dart](lib/data/sync/sync_service.dart)) |
| "App crashed while I was being zapped" | The delivery pipeline treats device I/O as always-failable; a mid-send drop leaves a durable pending entry, never a crash or a lost command |
| "Zapped me twice" (double-delivery) | `flush()` is serialized — concurrent reconnect flushes chain instead of interleaving (regression-tested) |
| A zap arriving minutes late is worse than none | Queued stimuli carry a TTL and **expire rather than deliver late** — a punishment after the moment has passed just teaches you to distrust the device |

## Architecture

```mermaid
flowchart TD
    subgraph UI
        H[Habits] ; T[Triggers] ; A[Shock Clock] ; D[Device]
    end
    TE[TriggerEngine<br/>app-open rules + cooldown]
    AC[AlarmController<br/>beep→vibe→zap ladder]
    SS[SyncService<br/>write-ahead dispatch, serialized flush, TTL]
    OB[(OutboxStore<br/>SQLite)]
    CM[ConnectionManager<br/>state machine, backoff + jitter]
    PD{{PavlokDevice interface}}
    MOCK[MockPavlokDevice<br/>simulator: drops, out-of-range,<br/>chaos mode, telemetry]
    BLE[BlePavlokDevice<br/>flutter_blue_plus driver]
    FW[ESP32 firmware<br/>hardware/]

    H --> SS ; T --> TE --> SS ; A --> AC --> SS
    SS <--> OB
    SS -->|sendStimulus| PD
    CM -->|connect / recover| PD
    CM -->|onConnected → flush| SS
    PD --- MOCK
    PD --- BLE ---|GATT fe60/fe61/fe62| FW
```

The load-bearing decision: **everything above `PavlokDevice` is identical with or without hardware.** The simulator reproduces the real failure modes (spontaneous drops, out-of-range windows spanning several attempts, battery drain, RSSI jitter, a chaos mode), which is what let the reliability layer be built, tested, and demoed before a device exists. Swapping to real Bluetooth is a one-line change in `pavlokDeviceProvider`; the ESP32 sketch in [`hardware/`](hardware/pavlok_sim_esp32/pavlok_sim_esp32.ino) advertises the same GATT profile for an end-to-end physical demo.

## What's demonstrable right now

- **Auto-reconnect you can watch**: Device tab → SIMULATOR badge → "Go out of range for 6s". The status card shows each attempt, the live back-off countdown, and the grown delays (250ms → 451ms → 1050ms…) until `Reconnected ✓`.
- **Offline durability**: disconnect, fire stimuli — they queue with visible state; reconnect and the queue drains in FIFO order. Kill the app in between: the queue is SQLite, it survives.
- **Stimulus control (Pavlok's core loop)**: rules like *Instagram → zap 40%*; simulated app-open events fire through the same pipeline, with a per-rule cooldown so app-switching can't machine-gun the user.
- **Shock Clock**: escalating beep → vibe → zap ladder that repeats the last rung until dismissed — and its zaps ride the same outbox as everything else.
- **Safety UX**: zap requires press-and-hold; intensity is a first-class slider; the aversive stimulus is the only saturated-red element on screen.

## Engineering notes a reviewer might care about

- **Race-hardened**: concurrent-flush double-delivery, stop-during-handshake zombie connects, leaked retry timers, and dispose-during-flush are all fixed and pinned by [regression tests](test/review_regression_test.dart) with deterministic, gate-controlled fakes (no sleep-and-hope).
- **Contract-first device layer**: `PavlokDevice.connect()` has a documented failure contract (throw, don't emit) so retry ownership is unambiguous between driver and manager.
- **32 tests** across the state machine, sync engine, trigger engine, alarm ladder, and streak math. `flutter analyze` clean.
- **Honest platform limits, in the UI**: real app-open detection needs Android's usage-access permission (iOS doesn't expose it — Screen Time is the path there); production alarms belong to `AlarmManager` with the ladder mirrored on-device. Both constraints are stated in the app rather than papered over.

## Run it

```bash
flutter pub get
flutter test                                   # 32 tests
flutter run                                    # emulator-friendly: simulator device, no BLE needed
flutter build apk --debug --target-platform android-arm64 --split-per-abi
```

iOS builds equally — the app is pure Dart above the device interface. For real hardware: flash [`hardware/pavlok_sim_esp32`](hardware/pavlok_sim_esp32/pavlok_sim_esp32.ino) onto any ESP32 dev board and change one line in [`lib/state/providers.dart`](lib/state/providers.dart) to `BlePavlokDevice()`.

## What I'd build next

1. Android foreground service + iOS CoreBluetooth state restoration, so recovery survives Doze and background kills — the production version of what `ConnectionManager` proves in-process.
2. Real `UsageStatsManager` poller behind `AppEventSource` (the interface is already there).
3. `AlarmManager`-backed alarms with on-device ladder mirroring.
4. Sleep tracking + IFTTT-style webhooks, both of which reduce to "more producers into the same outbox".

---

*Built by Rishav Naskar. The reliability layer is the résumé.*
