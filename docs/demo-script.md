# Loom demo script (~2.5 min)

Target: a Pavlok reviewer who will give this 3 minutes. Every beat maps a real
user complaint to a visible fix. Record on the emulator (or a phone) in dark
mode; keep the cursor/finger visible.

## Beat 0 — Cold open (0:00–0:20)

> "I read through Pavlok's app reviews before applying. The #1 complaint isn't
> features — it's the Bluetooth link: won't stay connected, won't reconnect,
> loses data. So instead of cloning your app, I built the connection layer I'd
> ship to fix that — inside a working habit app. Everything you'll see runs
> against a simulated Pavlok that reproduces real BLE failure modes; the real
> flutter_blue_plus driver is one line away, and there's ESP32 firmware in the
> repo that speaks the same GATT profile."

Show: Habits home — seeded streaks, connected pill.

## Beat 1 — The product face (0:20–0:45)

- Tap "I slipped" on a habit → zap snackbar. "Slips have consequences — through
  the same delivery pipeline you'll see in a second."
- Triggers tab: "Pavlok's core loop is stimulus control. Instagram opens → zap
  40%. Watch." → tap **Open Instagram** → activity row appears.
  "Per-rule cooldown so app-switching can't machine-gun you. And the honest
  platform note is right there: Android usage-access, Screen Time on iOS."

## Beat 2 — Shock Clock (0:45–1:10)

- Alarm tab → **Demo: ring in 5s** → let it climb: beep ✓ → vibe ✓ → ZAP NOW.
- "The ladder repeats the last rung until you dismiss. And note — every one of
  those stimuli went through the same durable outbox."
- Tap **I'M UP**.

## Beat 3 — The money shot: kill the link (1:10–2:00)

- Device tab. "Here's the part your reviews complain about."
- Tap SIMULATOR badge → demo sheet: "Induce the failures this app exists to
  survive." → **Go out of range for 6s**.
- Point at the status card: "Attempt 2 · retrying in 0.3s — exponential
  back-off with jitter, live. Past delays right there: watch them grow."
- While it's down: fire **Vibe**, hold **Zap** → "Offline? They queue — with a
  visible state, persisted to SQLite. Kill the app, they survive."
- Reconnects on its own → queue drains → "all delivered", FIFO order.
- "One more product decision: if a queued zap gets older than 60 seconds it
  **expires** instead of firing late. A punishment after the moment has passed
  just teaches you to distrust the device." (Tap the ⓘ on Delivery queue.)

## Beat 4 — The engineering under it (2:00–2:30)

Cut to the repo README architecture diagram.

> "Everything above the PavlokDevice interface is identical with or without
> hardware — that's what let me build and test all of this before owning a
> device. 32 tests, including regression tests for the nasty races:
> double-delivery on concurrent flushes, zombie connects after a user stop,
> leaked retry timers. The reliability layer is the résumé. Happy to walk
> through any of it."

## Recording checklist

- [ ] Fresh install (`adb uninstall com.rishavnaskar.zaphabit` first) so seeds are clean
- [ ] Dark mode, do-not-disturb on the recording device
- [ ] Chaos mode OFF (drops must look deliberate)
- [ ] Pre-open the README in a browser tab for Beat 4
