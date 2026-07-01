# Pavlok app — a respectful teardown from the outside

*Three observations from public signals (App Store / Play Store reviews, the
public bug board, the 2.0 release notes) and what I'd do about each. Written
as part of my application — I'd rather show how I think about your product
than only talk about myself.*

## 1. The link layer is carrying the whole brand

A Pavlok that isn't connected is a rubber bracelet. Reviews that say "fails to
detect the watch inches away" or "sleep/steps/alarms lost constantly" aren't
feature requests — they're the product's core promise breaking. Two things I'd
push for:

- **Own reconnection as a state machine, not as retries scattered around the
  codebase.** One component owns "the user wants to be connected" and recovery
  policy (back-off, jitter, attempt caps), and everything else subscribes.
  That's what my sample's `ConnectionManager` demonstrates — including the
  ugly races (a user hitting disconnect mid-handshake; two retry timers alive
  at once) that only surface at scale.
- **Make recovery visible.** Users forgive drops they can see the app fighting;
  they uninstall over silent ones. A "reconnecting — attempt 3" surface plus a
  connection history turns the same underlying flakiness into perceived
  robustness. (It also cuts support tickets: screenshots of the history are
  diagnosable.)

## 2. Durability should be write-ahead, not best-effort

The 2.0 notes mention improved error reporting and Bluetooth bonding fixes —
good signs. The deeper fix is architectural: **persist every intent before
attempting device I/O** (an outbox), then reconcile on reconnect. Once that
exists, "lost my sleep session" and "alarm didn't fire" collapse into one
smaller problem: flush ordering. Two Pavlok-specific wrinkles worth stealing:

- **FIFO with tiebreakers** — programmatic producers (triggers, alarms) can
  enqueue in the same millisecond; deliver in insertion order or beep/zap
  sequences arrive scrambled.
- **A TTL on aversive stimuli.** A zap delivered three minutes after the
  craving passed doesn't correct behavior — it erodes trust in the whole
  aversion mechanism. Expire late stimuli loudly (visible "expired" state)
  rather than delivering them quietly.

## 3. The Android background story is winnable

Play reviews skew harsher than iOS, and the pattern (features missing, battery
complaints, the 2.0 note letting users disable the background service) reads
like the service is fighting Doze instead of cooperating with it. Concretely:

- Foreground service **only while a session needs it** (alarm armed, sleep
  tracking active), with `flutter_foreground_task`-style lifecycle discipline —
  not a permanently resident service users learn to kill.
- Lean on **bonded-device auto-reconnect + CoreBluetooth state restoration**
  (iOS) so the OS does the waking, and treat the app process as disposable —
  which is exactly why the outbox has to be on disk, not in memory.

---

*All of this is inferred from public information; I'm sure some of it is
already true internally or wrong in interesting ways. I'd genuinely enjoy
finding out which. The companion repo (ZapHabit) implements the patterns above
in ~2.5k lines of tested Flutter.*
