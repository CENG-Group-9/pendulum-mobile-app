# Ters Sarkaç mobil uygulaması

Flutter app for the GTU CSE396 (Group 9) inverted pendulum. A cart on a 1 m rail
balances a rod; an ESP32-S3 runs the control loop. The phone shows a live digital
twin (cart and rod in simple 3D perspective) and lets the user move the cart while
the rod stays upright. The phone only observes and requests; the control loop and
all safety limits live on the ESP32.

Protocol (source of truth): [docs/protocol.md](docs/protocol.md) (draft v0).

## Run

Flutter 3.50 / Dart 3.14.

```
flutter pub get
flutter run
```

- Simulation (default): choose "Simülasyon". A built-in cart-pole model runs at 50 Hz
  and behaves like the firmware (idle / swing_up / stabilize / emergency_stop, acks,
  target clamp +-0.9). It starts hanging down: "Sola" / "Sağa" / "Merkeze al" move the cart
  right away (also while hanging), "Swing-up" swings the rod up (from upright it first lets it
  down), "Dik tut" centres the cart and brings the rod upright from any state and switches off
  when pressed again. No hardware needed.
- ESP32: join the Wi-Fi `Pendulum-G9`, then choose "ESP32". The app connects to
  `ws://192.168.4.1:80/ws`, sends a heartbeat every 200 ms and reconnects on loss.

Tilt mode ("Eğim modu") maps phone roll (accelerometer, phone held upright) to the
target, with a dead zone and clamp +-0.9. Right edge down means move right.

## Layout

| Folder | Content |
|---|---|
| `lib/protocol/` | Telemetry, Command, Ack types, JSON encode/decode, validation (parsers return null on bad input) |
| `lib/link/` | `PendulumLink`, `WebSocketLink`, `SimulatedLink`, `CartPoleSimulator` (pure physics, manual time step) |
| `lib/control/` | Hold-to-move target logic and tilt mapping (pure Dart) |
| `lib/app/` | `PendulumSession`: owns the link, turns input into commands |
| `lib/ui/` | Digital twin painter, control panel, status bar, home page (Turkish text) |

## Test

```
flutter analyze
flutter test
flutter build apk --debug
```
