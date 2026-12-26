# 018 — Handling and Boost

**Status:** implemented (2026-12-25) and driven by the dev, who asked for a sharper drift; drift and course reworked 2026-12-26, not driven by the dev yet. Where an older doc gives a different number for speed, grip, landings, wall speed or boost, this one wins.

## Direction
Weighty arcade. The car has mass and limited grip, and what it does in the air can be explained, but loops, wall rides and big jumps still work. It is not a simulation.

**Stunts should be the fast way round.** Boost is the only way past top speed, and only stunts fill it.

## Car
| Export (`VehiclePhysics`) | Value | Effect |
|---|---|---|
| `max_speed` | 39 | 140 km/h |
| `acceleration` / `acceleration_fade` | 15 / 0.7 | 0–100 km/h in 3.2 s; the pull fades towards top speed |
| `brake_force` | 22 | |
| `lateral_grip` | 26 | Turning radius = speed² / grip: 28 m at 27 m/s, 58 m at top speed |
| `drift_lateral_grip` | 72 | A drift bends the path nearly three times as hard as gripping, and costs no speed: 45–65° in the first half second. Details in `009_Drift.md` |
| `corner_drag` | 6 | Flat-out full lock settles at about 26 m/s |
| `air_lateral_accel` | 10 | How far steering can bend a jump |
| `air_drag` | 0.01 | Jumps no longer bleed speed |
| `jump_max_rise` | 14 | A ramp's lift and the jump don't fully add up |

## Barriers
- Touching a barrier turns the car along it (`barrier_align_rate` 12) and costs only the speed that went into it: a 20° brush at 34 m/s keeps 32, a 45° one keeps about half.
- Steeper than `barrier_glance_deg` (55°) is a crash.
- Without this, touching two segments of a curved barrier in one frame stopped the car dead, because Godot's `move_and_slide()` zeroes all motion on a second wall.

## Air and landings
- The car flies nearly flat (`air_pitch_max_deg` 8). It used to follow its fall by up to 55°.
- A landing is judged by how square the **wheels** are, not by the angle of the fall. Level also counts as flat, so jumping into a loop isn't punished.
- Wheels down costs nothing. Tilted past `landing_flat_dot` costs speed. So does falling faster than `hard_landing_speed` (24 m/s, about a 16 m drop).
- **Perfect landing:** within 14° of flat, from a real drop (falling at 14–24 m/s). A jump on flat ground is too small to count.
- A flip, roll or spin held through a flat jump lands clean. In a bigger jump, let go in time: a held trick levels itself only in the last 0.15 s, which saves small errors.

## Walls
- Taking a wall keeps all your speed along it. The old 22 m/s cap and forced 45° climb are gone.
- Up and down is separate and bounded (`wall_climb_min` 5.5, `wall_climb_max` 7.5), so a fast entry can't launch the car high.
- The ride is an arc: up, over, and back onto the road by itself. Steering into the wall climbs, steering away comes down.
- Q or jump leaves the wall, keeping full speed.

## Boost
Charge runs 0 to 1, starts empty, and drains at 0.4 per second while Shift is held. It pushes up to 52 m/s (187 km/h). The bar is bottom-center on the HUD.

| Move | Charge |
|---|---|
| Drift | 0.25 per second |
| Wall ride | 0.25 per second |
| Wall jump | 0.2 |
| Clean trick | 0.35 per full turn |
| Loop / ceiling | 0.6 |
| Wall save | 0.4 |

- Repeating the same one-off move halves its pay each time, until a different one is done.
- Charging lives in `VehiclePhysics` and `WallRiding`, never in `ScoreSystem`. The ghost has no `ScoreSystem`, so its boost would differ and it would leave its recording.
- `RunManager` empties the charge at every run start.

## The course (rebuilt 2026-12-26)
Built by `CircuitBuilder._build`, about 2.1 km, 8 checkpoints. Every stunt lands into the next one.

1. Launch straight, banked drift bend, first ramp jump.
2. Linked drift straight into loop 1.
3. **Fork:** the road drifts round the drop; a ride wall crosses it.
4. Hairpin into the broken road: slabs with 28 m drops between two ride walls. Jump from slab to slab, or ride and hop.
5. **Fork:** the road drifts round; a ramp jumps straight over.
6. Climbing drift, then a 10 m drop.
7. Linked drift into loop 2, a last banked drift, and a long straight to burn the boost.

Rules it follows:
- **Bends** are 30–38 m radius. Gripping has to slow down for them; a drift at full speed doesn't.
- **Loops** can't be skipped. The axis is turned slightly, so driving straight brings the car out one lane over (`_cork_loop`). No jump in, no road underneath.
- **Forks** (`_fork`) are optional. The road is always safe. Falling off a shortcut puts the car back at the checkpoint just before it.
- **Landings** are straight for as far as a boosted jump can carry (about 95 m off a ramp, 52 m off a wall).
- Every checkpoint can be driven on from at respawn speed, with no boost.
- `NeonBuilder` spreads its reflection probes so they never pass the project's limit (20). Going over it crashes Godot.

## Measured (scripted driver, no falls)
| Lap | Time | Score |
|---|---|---|
| Plain driving, no shortcuts | 68.0 s | 8,495 |
| Drifts only | 56.4 s | 9,981 |
| Everything | 50.0 s | 14,034 |
| Everything except drifts | 58.1 s | 11,987 |
| Everything except the wall shortcut | 52.4 s | 14,183 |
| Everything except the ramp shortcut | 51.6 s | 14,075 |
| Everything except tricks | 50.8 s | 12,341 |
| Everything except the corridor walls | 49.9 s | 13,674 |

The base score is paid by the metre, not by the second. Before, a slow lap could outscore a fast one.
