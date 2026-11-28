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

### Hardware assumed by the simulator and the 3D twin (team shopping list, 2026-11-28)

Values marked "assumption" are placeholders until the rig is measured. The simulator and the
twin follow the new hardware; the wire protocol is unchanged.

| Part | Value |
|---|---|
| Motor | JGB37-520 12 V, 1000 RPM, 1:10 gearbox, Hall encoder (11 pulses/rev), driver BTS7960 (PWM, ±12 V). No datasheet found: stall current 3 A is an assumption; Kt = Ke (ideal motor) from the 1000 RPM no-load speed gives Kt = Ke = 0.115 N·m/A and a derived stall torque of 0.34 N·m. Motor voltage ramps at most 12 V in 25 ms (assumed PWM ramp) |
| Cart position sensor | Motor Hall encoder: 11 × 10 × 4 = 440 counts per output revolution (assumption), 0.09 mm per count; `cart_position_normalized` is quantised to it |
| Drive | GT2 20-tooth pulley (pitch radius 6.37 mm), 6 mm GT2 belt; top cart speed about 0.67 m/s at 12 V no load |
| Rail and cart | 20×40 V-slot, 3D-printed 2040 gantry plate on 4 V-wheels; cart mass 0.3 kg (assumption, includes the angle encoder) |
| Rail length and travel | 1.0 m total, ±0.42 m travel (assumption), limit switches at ±0.42 m (assumption) |
| Motor rotor inertia | 1.0e-6 kg·m² (assumption, 520-size rotor; gearbox inertia ignored). Through the 1:10 gearbox and the 6.37 mm pulley it acts like 2.5 kg of extra cart mass (J·N²/r²) |
| Rod | 33 cm, Ø6 mm aluminium, uniform, no tip disc, about 25 g |
| Angle encoder | E6B2-CWZ6C, 600 P/R × 4 = 2400 counts per revolution |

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
| `swing_up` | none | Start swing-up, then switch to `stabilize`. Accepted from `idle` and `stabilize` too: from upright the catch is disarmed until the rod has been below horizontal (abs(angle) > 90 deg) once, so the rod is let down and first swings at low energy (about 90 deg from hanging, 4 passes through the bottom) with no loop over the top, then is pumped up and caught again at the centre. Near the top (within about 25 deg) pumping stops and the cart is braked, and the catch only happens when the cart is slow (< 0.3 m/s) and near the centre (within ±0.3 m), so the controller has enough voltage headroom (simulator values, to be tuned on the rig) |
| `hold_upright` | none | Accepted in every mode except `emergency_stop` / `fault` (`not_idle`). Stabilizing: target set to 0. Rod near upright (15 deg or less): enter `stabilize`, target 0. Otherwise: `swing_up` with a centring phase first (cart moves to 0 with a gentle speed- and acceleration-limited controller, about 0.3 m/s and 0.6 m/s^2, until it is at rest and the rod has settled), then the normal swing-up (it also starts after the cart has sat centred for 5 s even if the rod has not settled); the catch enters `stabilize` with target 0 |
| `set_target` | `target_cart_position_normalized` | In `stabilize`: move the stabilized cart to this position. In `idle`: jog, the cart moves there with the same gentle controller and the rod hangs free, mode stays `idle`; the motor stays energised holding the jog target until `idle` (Stop) or `emergency_stop` is sent again (an idle cart that never received a target keeps the motor off). Rejected with `not_stabilizing` in `swing_up`, `emergency_stop`, `fault`. ESP32 clamps to ±0.9 |
| `idle` | none | Motor off gently, controller stops |
| `emergency_stop` | none | Motor off at once, mode `emergency_stop` until `idle` is sent |

```json
{ "type": "command", "id": 17, "command": "set_target", "target_cart_position_normalized": 0.35 }
```

Left / right buttons (move the cart, in `idle` and in `stabilize`)
are implemented on the phone as `set_target`: while a button is held the phone
moves the target at a fixed speed and sends `set_target` at 20 Hz. In `idle` the
target starts from the current cart position. Phone tilt mode and "Center"
use the same command. All of them are blocked in `swing_up` ("Swing-up in progress"),
and released when the mode leaves `idle` / `stabilize`.

"Hold upright" is a toggle on the phone: while the mode is `stabilize` or `swing_up`
pressing it sends `idle` (status line "Hold upright off"); in any other mode it sends
`hold_upright`. Nothing restarts by itself after `idle`.

**App-side tilt control.** Tilt is the primary way to move the cart: in portrait, the phone roll (right edge down is positive) is low-pass filtered (time constant 0.15 s), has the "Set level" zero offset subtracted, and maps to an absolute `set_target` (4 degree dead zone, linear to full scale at 25 degrees, clamped to +-0.9), sent at 20 Hz. The switch "Tilt control" turns it on and off, and it turns on automatically when telemetry first reports `stabilize` (if the phone has an accelerometer and the user has not switched it off in this session). Switching tilt on, and "Set level" while tilt is on, never makes the target jump: the target starts at the reported cart position and glides toward the tilt target at no more than 0.4 normalized units per second. Tilt is released on leaving `idle`/`stabilize`, on disconnect, on stale telemetry (500 ms), when the app is paused, and on e-stop. Left/Right are then disabled ("Tilt control is on"), and Center switches tilt off and sends target 0. If no accelerometer event arrives within 1 s (web, desktop, emulator), the app shows "Tilt sensor not available — use the buttons" and the Left/Right buttons are the control.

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
- Jogging in `idle` is limited to the gentle speed and acceleration, and stops with `idle`
  or `emergency_stop`. A swing-up from upright cannot be caught before the rod has been
  below horizontal once.

## Open questions for the embedded team

1. Wi-Fi password, and AP vs joining the lab network.
2. Is 50 Hz telemetry over Wi-Fi acceptable next to the USB stream to the PC?
3. Cart position source: the motor's Hall encoder (counts) plus limit-switch homing?
4. Should `hold_upright` be allowed from the phone, or only from the PC?
5. Max cart speed for `set_target` moves (the simulator's motor tops out at 0.67 m/s with no load).
6. Is jogging in idle (`set_target` while `idle`) OK for the firmware, or should it be a separate mode? In particular: (a) the motor stays energised holding the jog target in `idle` until `idle` / Stop is sent again, and (b) the centring phase of `hold_upright` has a 5 s timeout (swing-up starts after the cart has sat centred that long even if the rod is still swinging).
7. Telemetry `target_cart_position_normalized`: the simulator reports 0 during centring and `swing_up` (where the catch will hold it), the jog target while jogging, and the current cart position in `idle` without a jog. Same in the firmware?
8. Motor encoder: how many counts per output revolution (11 pulses × gear ratio × 4 edges; is the gearbox really 1:10)?
9. PWM voltage limit: full 12 V (100 % duty) or a lower cap, and does the driver add a dead band?
10. Rail length (the simulator assumes 1.0 m).
11. Limit switch positions (the simulator assumes ±0.42 m).
12. Motor stall current, stall torque, no-load current and rotor inertia from a bench measurement. The simulator assumes only a 3 A stall current and a 1.0e-6 kg·m² rotor inertia (about 2.5 kg of reflected cart mass); with the 1000 RPM no-load speed and Kt = Ke it derives Kt = Ke = 0.115 N·m/A and a stall torque of 0.34 N·m. A measured stall torque far below that means the motor is weaker and the swing-up and gains need re-tuning.
