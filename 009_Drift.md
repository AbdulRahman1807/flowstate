# Task 009 — Drift
## FLOWSTATE

---

## Goal

Give the player a momentum-preserving slide: while turning hard at speed, the car breaks rear traction and slides at a slip angle, holding (not scrubbing) speed, charging Flow and Style, then snaps back to facing on release. Drift is the first M5 trick-flow verb — it delivers the *"drift off into the distance"* exit and lets you weave through tight geometry without losing speed.

This is a **deliberate, controllable** drift (not the "emerges naturally" stance the GDD originally took for M1 — see `02_GDD.md` Movement Systems › Drift).

---

## Control Scheme — Brake-to-Drift (DECIDED)

There is **no dedicated drift button.** Drift is initiated by holding **brake** while steering hard at forward speed:

```
drift active  ⇔  brake > drift_brake_threshold
              AND |steer| > drift_steer_threshold
              AND grounded AND not on a wall/ceiling
              AND velocity.dot(forward) >= drift_min_speed   (SIGNED forward speed)
```

Rationale (the keybind count was getting high — WASD + Space + Shift + Q + a drift key):
- Reuses inputs the player is already holding (brake + a committed turn). Universal racing muscle memory.
- Mirrors how reverse already works (`001_Movement_Prototype.md`: "same brake input — no separate key").
- Works identically on keyboard (S/↓ + A/D ←/→) and gamepad (left trigger + stick).

The old `drift` input action (E / RB) was **removed** from `project.godot`. `MovementIntent.drift` survives only as a programmatic/explicit override (used by probes); no input is wired to it.

---

## Requirements

### Functional
- Holding brake + hard steer at forward speed kicks the nose out to its slide angle in about 0.2 s (`drift_max_slip_deg` at full lock, less for less steering).
- **Speed is preserved** while drifting — the brake's normal deceleration/reverse is *suppressed* during drift.
- The path bends hard while the nose hangs out: 45–65° in the first half second at 27–39 m/s (`drift_lateral_grip`, `drift_turn_max`).
- With the brake still held, steering the other way swings the slide straight across; letting the steering go ends it once the nose is within `drift_end_slip_deg` of straight.
- Releasing the drift shoots the car off **where the nose points**, at the current speed. The turn takes up to 0.2 s (`drift_exit_turn_max`), so tapping the brake can't out-turn holding a slide.
- Jumping out of a drift and landing still sideways slides straight without losing speed.
- Drift charges **Flow** while active + steering.
- Drift accrues **Style** points while active (shown in the run's style breakdown).
- Drift is **forward-motion only** — it must never engage while reversing.
- Drift never engages while attached to a wall or ceiling.

### Non-Functional
- All tuning values are `@export` (see Constants Reference).
- No frame-snapping — slip builds and releases smoothly.
- Must not regress reverse, ground steering, wall riding, or the gravity/loop systems (see probe suite).

---

## Acceptance Criteria

| Criteria | How to Test |
|----------|-------------|
| Slip angle builds while drifting | `_DriftProbe.gd`: slip_angle > 5° after holding brake+steer at speed (24° at half steer) |
| Sharp | `_DriftProbe.gd`: path turned ≥ 35° in 1 s at half steer (59° measured), speed ≥ 95% |
| Speed is preserved | `_DriftProbe.gd`: speed ≥ 60% of pre-drift speed (currently 100%) |
| Flow charges during drift | `_DriftProbe.gd`: flow gained > 0.05 over the drift |
| Velocity snaps to facing on release | `_DriftProbe.gd`: alignment angle < 10° a few frames after release (currently 3°) |
| Reverse + steer does NOT drift | `_ReverseProbe.gd` reaches −max_reverse_speed; backing up while turning builds clean reverse, never flips forward |
| Style credited for drift | `ScoreSystem` style breakdown contains a `"drift"` entry after drifting in a run |
| No new keybind | `project.godot` has no `drift` input action |

---

## Implementation Notes

### The Jolt re-alignment bypass (critical)
Jolt's `CharacterVirtual` runs an automatic physics step **between** frames that re-aligns `velocity` to the character's facing — which would erase the lateral drift before the next frame uses it. Workaround in `VehiclePhysics`:
- `_drift_vel_xz: Vector2` stores the intended world-space XZ velocity **after** the step-6 grip lerp.
- At the start of step 5 next frame, restore `velocity.x/z` from `_drift_vel_xz` (overriding Jolt's re-alignment).

### Per-frame flow (apply_intent)
- Step 6: the nose and the path turn separately. The slide angle (`_drift_slip`) moves towards `steer * drift_max_slip_deg` at `drift_kick_rate`; the path bends at `min(drift_lateral_grip / speed, drift_turn_max)`, scaled by how far out the nose is. Velocity is rebuilt from the nose and the slide angle, so speed never changes. Then save `_drift_vel_xz`.
- Step 4: brake deceleration/reverse is gated `if intent.brake > 0.0 and not _is_drifting` — this is what preserves momentum.
- Release: `_drift_exiting` closes the slide angle at `drift_exit_rate` (capped by `drift_exit_turn_max`). A sideways landing uses the same path.

### Signed forward-speed gate (do not "simplify")
The speed gate MUST use **`velocity.dot(forward)`** (signed forward speed), not `velocity.length()`. With unsigned length, holding brake+steer to reverse-and-turn tripped drift once reverse speed passed `drift_min_speed`, and the grip lerp flipped the backward velocity toward facing → reverse/forward oscillation.

### Signals & accessors
- `signal drift_started`, `signal drift_ended` (emitted on transition).
- `func is_drifting() -> bool` — read by `ScoreSystem` (style) and `DynamicCamera` (travel-follow).

### Camera
While `is_drifting()`, `DynamicCamera` blends the follow-behind direction toward the **direction of travel** (velocity) instead of the hard-yawing car facing (`drift_travel_follow`), so the camera stays steady on where you're heading and the car slides sideways in frame. (Camera is observer-only — `002_Dynamic_Camera.md`.)

### Scoring (no double-count)
- **Flow** is owned by `VehiclePhysics` (`drift_flow_per_second`). `ScoreSystem` must NOT also add drift flow (`06_Architecture` / ScoreSystem header: physics-owned flow triggers are not re-added here).
- **Style** is owned by `ScoreSystem` (`drift_points_per_sec`), accrued live while `is_drifting()`, mirroring wall-ride.

---

## Constants Reference (all `@export`)

### `VehiclePhysics.gd`
| Param | Default | Meaning |
|-------|---------|---------|
| `drift_lateral_grip` | 72 | How hard the path bends at full slide (m/s²) |
| `drift_max_slip_deg` | 48 | Nose angle at full lock |
| `drift_kick_rate` | 11 | How fast the nose swings out, and across to the other side (1/s) |
| `drift_turn_max` | 2.9 | Fastest the path bends at low speed (rad/s) |
| `drift_exit_rate` / `drift_exit_turn_max` | 20 / 4.0 | How fast travel catches up with the nose on release (1/s, rad/s) |
| `drift_end_slip_deg` | 10 | With the brake held, the slide lasts until the nose is this straight |
| `drift_min_speed` | 8.0 | Minimum **forward** speed to enter/sustain drift |
| `drift_flow_per_second` | 1.3 | Flow per second while drifting + steering |
| `drift_brake_threshold` | 0.5 | Brake input above this (with steer) initiates drift |
| `drift_steer_threshold` | 0.3 | `|steer|` above this (with brake) initiates drift |

### `ScoreSystem.gd`
| Param | Default | Meaning |
|-------|---------|---------|
| `drift_points_per_sec` | 100.0 | Style points per second while drifting |

### `DynamicCamera.gd`
| Param | Default | Meaning |
|-------|---------|---------|
| `drift_travel_follow` | 1.0 | Blend of follow-direction toward travel vs facing during drift (0 = facing, 1 = travel) |

---

## Test Assets
- `scenes/tests/Test_Drift.tscn` + `scripts/tests/DriftPlaygroundBuilder.gd` — 96×96 arena (perimeter walls, pillars, diagonal walls, ramps) for feel-testing.
- `scripts/tests/_DriftProbe.gd` — headless regression probe (speed preserved, slip angle, flow, snap-on-release).

---

## Status
Reworked 2026-12-26 after the dev found the drift too conservative under the new grip limit: sharper kick, harder turn, no speed lost. Not yet re-driven by the dev.

Implemented and dev feel-confirmed (2026-06-20). Brake-to-drift, reverse oscillation fixed, camera travel-follow, Flow + Style wired. Probe suite green.

## Future Considerations
*Not in this task.*
- Drift-boost / charge-and-release payoff (Mario-Kart-style mini-turbo) could be explored after the other M5 verbs.
- Comic VFX for the slide is part of the parked `ComicPostFX` pass (M5 VFX), not here.
