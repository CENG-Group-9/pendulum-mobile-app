# Mobile ↔ ESP32 protocol (DRAFT v0)

Status: **draft, not yet agreed with the embedded team (Module 2).**
Any change here must also be made in the firmware and, if it touches telemetry,
in the PC GUI. Units and signs never change in only one place.

## Transport

| Item | Value |
|---|---|
| Wi-Fi | ESP32-S3 runs its own access point (AP mode) |
| SSID | `Pendulum-G9` (open question: password) |
| ESP32 address | `192.168.4.1` (ESP32 AP default) |
| Socket | WebSocket, `ws://192.168.4.1:80/ws` |
| Encoding | One JSON object per text frame, UTF-8 |
| Telemetry rate | 50 Hz (every 20 ms) |

The phone only observes and requests. The control loop runs on the ESP32 only.

## Coordinates and units

Taken from the module documentation, Module 2.

| Quantity | Field | Unit | Range / sign |
|---|---|---|---|
| Cart position | `cart_position_normalized` | none | -1 … +1. 0 = rail centre, +1 = motor (right) end, as seen from the front |
| Cart velocity | `cart_velocity_normalized_per_second` | 1/s | + = moving right |
| Rod angle | `rod_angle_degrees` | degrees | 0 = upright, ±180 = hanging down. + = rod top moving to the right (clockwise seen from the front). Wrapped to (-180, 180] |
| Rod angular velocity | `rod_angular_velocity_degrees_per_second` | deg/s | same sign as angle |

Physical travel: 840 mm usable of a 1000 mm rail, so ±1 corresponds to ±420 mm.

## ESP32 → phone

### `telemetry` (50 Hz)

```json
{
  "type": "telemetry",
  "time_ms": 123456,
  "cart_position_normalized": 0.12,
  "cart_velocity_normalized_per_second": -0.05,
  "rod_angle_degrees": 1.8,
  "rod_angular_velocity_degrees_per_second": -12.0,
  "target_cart_position_normalized": 0.10,
  "mode": "stabilize",
  "controller": "lqr",
  "fault": null
}
```

- `mode`: `idle` | `swing_up` | `stabilize` | `emergency_stop` | `fault`
- `controller`: `lqr` | `rl` (chosen from the PC GUI only)
- `fault`: `null` or a short string such as `"limit_switch_left"`, `"limit_switch_right"`, `"encoder"`, `"link_lost"`

### `ack`

Sent once for every command, with the same `id`.

```json
{ "type": "ack", "id": 17, "accepted": true, "reason": null }
```

## Phone → ESP32

Every command carries an increasing integer `id`.

| `command` | Extra fields | Effect on ESP32 |
|---|---|---|
| `swing_up` | none | Start swing-up, then switch to `stabilize` |
| `hold_upright` | none | Enter `stabilize` with the target at the current cart position (only accepted when the rod is near upright) |
| `set_target` | `target_cart_position_normalized` | Move the stabilized cart to this position. ESP32 clamps to ±0.9 |
| `idle` | none | Motor off gently, controller stops |
| `emergency_stop` | none | Motor off at once, mode `emergency_stop` until `idle` is sent |

```json
{ "type": "command", "id": 17, "command": "set_target", "target_cart_position_normalized": 0.35 }
```

Left / right buttons (agreed meaning: move the cart while the rod stays upright)
are implemented on the phone as `set_target`: while a button is held the phone
moves the target at a fixed speed and sends `set_target` at 20 Hz. Phone tilt
mode uses the same command.

### `heartbeat`

```json
{ "type": "heartbeat" }
```

Sent every 200 ms. If the ESP32 receives nothing for 1 s, it sets the target to
the current cart position and reports `fault: "link_lost"` (it keeps
stabilizing; it does not drop the rod).

## Safety (firmware side, never the phone's job)

- Limit switches and travel limits are enforced by the ESP32.
- `set_target` is clamped by the ESP32 regardless of what the phone sends.
- Link loss never leaves the cart moving.

## Open questions for the embedded team

1. Wi-Fi password, and AP vs joining the lab network.
2. Is 50 Hz telemetry over Wi-Fi acceptable next to the USB stream to the PC?
3. Cart position source: the mechanical BOM has one encoder (rod) and a stepper
   motor, so cart position comes from step counting + limit-switch homing?
4. Should `hold_upright` be allowed from the phone, or only from the PC?
5. Max cart speed for `set_target` moves.
