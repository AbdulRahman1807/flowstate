# Task 017 — Visual Overhaul: Neon / Realism / Brutalism
## FLOWSTATE — migration plan, v2 (audited and consolidated)

**Status:** rolled out to the full main track. 60 fps target met on wall power.

---

## 1. The short version

**The look:** a rain-wet concrete megastructure at night, lit by its own neon, driven through at 50 m/s.

**The approach:** prove it on one short, finished section before touching the rest of the game. You judge that section against agreed target images. If it isn't right after two revision rounds, we stop, and the comic version is still intact.

**The three things most likely to decide whether it looks incredible:**

1. **Vertical scale.** The flat floor is gone, so structures can now drop away below the track into fog and light.
2. **Light that moves.** Neon has to slide across the car and streak in the wet road. Glowing lines alone will look like the current build with better materials.
3. **Composed moments.** Each section gets one signature structure and one target image, instead of evenly scattered props.

---

## Build status

`Track_Circuit.tscn` (main scene) is the full course in the new look. `Track_Neon.tscn` inherits it and builds only the short section. The comic version is in git.

- `scripts/neon/NeonBuilder.gd` extends `CircuitBuilder`: same triggers, new visuals. Scenery has no collision.
- `scripts/neon/NeonCarFX.gd`: car lights, headlight beams, tail-light streaks, wheels, rain, spray, splashes. Everything it adds sits under `AE86/FXRig`, which the ghost removes.
- `tools/build_kit.py`, `tools/build_car.py`: rebuild `assets/neon/kit.glb` (bevels, baked occlusion, eight seeded towers) and `car.glb` with Blender.
- Reflections come from probes plus streaks in the road shader. SSAO (+1.5 ms) and SSR (+2.2 ms) are off: occlusion is baked in, and SSR showed no visible gain at this camera angle.
- **Frame time: about 10 ms at 1920x1200** on the M2 Air, on wall power, steady over four minutes. A full driven lap with vsync on held 60 fps, with 0.25% of frames late. Biggest single costs: towers 1.6 ms, shadows 1.0 ms. An earlier 34 ms reading is void: a leftover game window was using the graphics chip at the time. Not re-measured in Low Power Mode.
- The portals after the two hop corridors use a taller piece (`PortalTall`), because the car leaves the walls up to about 18 m high.
- **Collision changes:** the bottom front slabs of the loops are thin (`loop_lip_height`, `loop_lip_thickness`), so a car at normal ride height clears them on the way out. The deck through each loop now has side barriers.
- **Handling fixes made along the way** (`VehiclePhysics`): a grounded car that touches nothing now sinks onto the road (`settle_speed`), instead of floating up to 0.8 m above it. Slopes up to `max_road_angle_deg` (65) count as road, so jumping into a loop no longer stops the car dead.

---

## 2. Decisions I need from you

### Decision 1: the floor under the track — DECIDED, DONE

Removed. Leaving the lane or missing a gap is now a fall, with a respawn at the last checkpoint. Respawns face along the track, and ghosts replay runs that include falls exactly.

### Decision 2: hardware target — DECIDED: 60 fps, M2 Air, 1920x1200 output

**Recommended: keep 60 fps on your M2 Air, at 1920x1200 output.** It is the machine you build and judge on. A higher target would mean designing visuals you can't see running properly.

### Decision 3: the car — DECIDED: keep the AE86 for now, optimised

**Recommended: keep the AE86 for now, heavily optimised, and decide on an original car before anything goes public.** It is a recognisable Toyota with Trueno badges, and `04` currently rules out licensed cars. The model's licence (CC-BY 4.0) requires credit. The file itself names Martin Trafas (Bexxie), but `013` credits "FoG Ryû", so that needs correcting either way.

### Decision 4: tools and downloads — DECIDED, DONE

**Recommended: yes to all three.** Install Blender (free), download CC0 concrete, asphalt and metal textures, and use Git LFS for new large files. Git LFS is already installed on your Mac; the repo is 142 MB and doesn't use it yet. I'd ask before each download.

### Decision 5: the external playtest — DECIDED: dev runs it

`07` puts visual polish after M5, and M5 still needs an outside tester. **Recommended: do a quick playtest on the current build while Phase 0 runs.** If the driving isn't fun to a stranger, it's better to know before the art is built around this track.

---

## 3. The look

| Word | Means | Does not mean |
|---|---|---|
| Brutalism | Monumental raw concrete, repeated fins, deep overhangs, visible structure, board marks and tie holes | Grey boxes with a texture |
| Realism | Believable materials and light: wet asphalt, steel, soft shadow, reflections, filmic exposure | Copying real places or traditional motorsport |
| Neon | The light source and the wayfinding. The only strong colour in the frame | Outlines on everything |

**Frame balance:** roughly 80% dark concrete, 15% light spilled from neon, 5% neon itself.

**Colour language:**

| Colour | Meaning | Change from today |
|---|---|---|
| Cyan | Edge of the drivable lane | Same, but no longer used on checkpoints |
| Magenta | Walls you can ride | Today it tops every wall, including low barriers |
| Amber | Gap, launch, hazard | New |
| White | Start, checkpoint, finish | Replaces green, cyan and yellow |

Low barriers become plain concrete with no neon top. Decorative signs near the lane never use these colours.

**Rhythm:** squeeze, then release. A tight tunnel opens onto a huge void, with a landmark visible from each checkpoint. Two or three lit structures per view, and the rest falls into darkness.

---

## 4. What the tests showed

**Current state**
- One directional light, flat ambient light, no textures, no glow, no reflections. Large see-through panels block the view at the start and checkpoints.
- About 900–1,200 draw calls for a nearly empty world.
- The car has 706,000 triangles and an 87 MB file. Its wheels don't spin.
- The game opens at 1152x648 because no resolution is set.

**Performance at 1920x1200** (comic effects removed, still camera, runs with a hidden window discarded):

| Setup | Valid median frame times |
|---|---|
| Base scene | 8.0, 16.5 ms |
| Glow | 16.7 ms |
| Glow + MSAA 2x | 16.6, 16.8 ms |
| Glow + TAA | 32.9 ms |
| Glow + SSAO | 19.5, 21.1 ms |
| Glow + SSR | 18.1, 22.5 ms |
| Glow + SDFGI | 23.2 ms, about 390 MB more video memory |
| Glow + SSR + fog, MetalFX spatial upscaling | 16.2, 23.0 ms |
| Glow + SSR + fog, MetalFX temporal upscaling | 24.6, 26.3 ms |
| Everything on | 39.4 ms |

**How far to trust this:** only as a rough guide. The Mac was on battery, results varied between runs, and many values near 16.7 ms are probably the 60 Hz display limit rather than the real cost. The scene also had no wet or textured surfaces.

**What I take from it:** running every effect live is very unlikely to reach 60 fps. Baked and faked lighting is the best route, but that is **a theory until the test section proves it**.

---

## 5. How it will be built

### Lighting

| Job | Method |
|---|---|
| Large structures | Baked lightmaps, one section at a time |
| Neon spill on road and walls | Calculated in the concrete and asphalt shaders from the distance to the neon line. Cheap, needs no bake, and can react to Flow |
| Neon on the car | 2–4 shadowless lights that follow the nearest neon as you drive |
| Wet road reflections | SSR, reflection probes near key structures, and streaks drawn in the shader so they don't vanish at screen edges |
| Sky | Overcast night with faint city glow, so "up" stays clear when inverted |

Baked light can't change while playing, so Flow intensity runs through the shader spill, car lights, exposure and colour grade.

### Materials and architecture

- Modular Blender kit with proper UVs, so board marks and panel joints line up. World-space projection is used only for stains and large variation.
- Start with 5–6 pieces: pillar, fin wall, overhang, portal, loop cradle, deck edge. Add more only after the test section passes.
- Neon is modelled as tubes in housings with brackets, with a minimum on-screen width to limit flicker.
- Start, checkpoint and finish panels become concrete portals with neon frames.

### Car

- 60,000–100,000 triangles, interior mostly stripped, smaller textures.
- Clear-coat paint, glass, working lights, spinning and steering wheels.
- A separate simple mesh for the ghost, which today duplicates the full car.

### Keeping the driving safe

1. **Collision stays exactly as it is** from here on. Exceptions made during the rollout: thin front lips on the loops, and side barriers on the deck through them.
2. **Scenery has no collision.** The camera, ground-snap and wall sensor rays hit every layer, so an extra collider would change gameplay.
3. **Keep-out zone.** Because scenery has no collision, the camera could pass through it. Nothing may enter the space swept by recorded car and camera paths, including jumps and loops.
4. **Visual surfaces match collision** within 2 cm vertically on roads and loops. Curved walls stay faceted, because smoothing them would drift up to about 16 cm from the real wall.
5. **Visuals become a saved scene** with a layout fingerprint. A check fails if the track changes and the visuals don't.
6. **The ghost** copies everything attached to the car, so new lights and effects must be stripped from it.

### Comfort

Evenly spaced lights flash as you pass: at 50 m/s, lights 5 m apart flash 10 times a second. Spacing is wide and varied, full-screen flashes are limited, and there's a reduced-flash switch.

---

## 6. Frame budget

Starting targets, corrected with real measurements in Phase 1:

| Part | Budget |
|---|---|
| Solid geometry and lighting | 5.0 ms |
| Shadows | 1.5 ms |
| SSR | 1.5 ms |
| Fog and transparent effects | 1.5 ms |
| Glow, anti-aliasing, grade | 2.5 ms |
| Spare | 1.0 ms |
| **Total GPU** | **13.0 ms** (the 60 fps limit is 16.7) |

Existing limits from `05` still apply: under 2 GB memory, 5 s load, 500 MB build.

---

## 7. Phases

### Phase 0: Direction and safety net
- Tag the current build and work on a branch.
- Rewrite `04`; mark `013`, `014` and `016` as superseded where they conflict; update `05` and `07`. `01` lists "Polished UI" as a must-not-have, so the HUD work needs that line changed.
- Pick reference images, then agree **one target image per test shot**.
- Save the collision fingerprint and a full recorded run. Replays only exist in memory today, so this needs a small test tool.
- Make the probes trustworthy. All 38 finish with a success code even when a check fails, and `_M2Probe` (floor to wall to ceiling) currently reports failure. I haven't diagnosed whether that's a stale test or a real bug.
- Build a repeatable performance test: plugged in, moving camera, 10 minutes warm.

**Gate:** you approve the target images and rewritten docs.

### Phase 1: Test section
A separate, hand-dressed scene of about 300 m: straight, curve, 16 m ride wall, loop, gap and portal. It uses the optimised car and final-quality everything.

It also settles the open technical questions:
- Anti-aliasing: MSAA, TAA or MetalFX
- Colour: AgX washed the cyan and magenta out in my test, so compare tonemappers
- Bake time and memory on 8 GB
- Whether physics interpolation smooths the camera

**Gate, all of these:**
1. Five fixed shots match their target images, in your judgement. They include upside down in the loop, on the wall and at top speed.
2. 13 ms GPU or less, after 10 minutes warm.
3. The next turn is obvious in a still taken at top speed.
4. 3–5 people outside the project prefer it to the current build.

**Two revision rounds at most, then stop or change direction.**

### Phase 2: Pipeline
Split visuals from collision in `CircuitBuilder`, then build the tool that places the kit and saves the scene. Baking needs a manual button press in the Godot editor, as this version has no script call for it. Two loop probes call builder functions directly and must keep working.

**Gate:** fingerprint and recorded run match; the whole track is dressed roughly.

### Phase 3: Full track
Dress section by section, each with its target image and signature structure.

**Gate:** performance holds over the full run; you approve one shot per section.

### Phase 4: Motion and effects
Sparks, tyre spray, tail-light trails, boost and landing. Rain, volumetric fog and motion blur only if the budget allows.

**Gate:** a drift, loop, wall ride and wall save each make a clip you'd post.

### Phase 5: HUD
New Flow, score, timer, start and summary screens. This comes before teardown because the comic multiplier is the only Flow display right now. It goes into `Test_Playground` too.

**Gate:** readable at top speed.

### Phase 6: Teardown
Remove the comic system and update `CLAUDE.md`:
- `ComicPostFX` script, scene and shader, and its driver
- `scripts/fx/panel/` (19 scripts) and `EventPopups.gd`
- Comic fonts, `textures/sfx/` and `textures/sketch/` (nothing uses the sketch folder today)
- The comic, panel and popup probes
- Their nodes in `Track_Circuit`, `Test_Playground` and `Test_WallRiding`

**Not included:** audio, and restyling the other test scenes, which stay grey-box.

---

## 8. Main risks

| Risk | How we find out early |
|---|---|
| It looks like a generic dark night scene | Target images and outside opinions in Phase 1 |
| It can't reach 60 fps | Performance is part of the Phase 1 gate |
| Bakes are too slow or crash on 8 GB | Timed in Phase 1. Fallback: shader spill plus simple ambient light |
| Thin neon flickers at speed | Anti-aliasing test in motion in Phase 1 |
| The asset workload is too big for one person | Small kit first, and no pipeline work until the look passes |

---

## Appendix: what the audit changed

An independent Opus agent reviewed the draft against the code. Verdict: **approve with changes**, with three blockers. All three are resolved above.

| Audit finding | Result |
|---|---|
| Blocker: the floor makes "megastructure" impossible | Floor removed |
| Blocker: the test section skipped the hard parts and its gate was only taste | Phase 1 rewritten |
| Blocker: the safety checks didn't exist and one probe fails | Added to Phase 0; I re-ran the probe and confirmed the failure |
| Benchmarks overclaimed | Reworded as a theory; new test planned |
| Baked neon can't react to Flow | Neon spill moved into shaders |
| The car would look pasted in | Moving lights added |
| No anti-aliasing plan, frame budget or photosensitivity rules | Added |
| World-space texturing would smear concrete detail | Kit uses proper UVs |
| Car too heavy, wheels don't spin | Optimised car moved into Phase 1 |
| Visual scene could go out of date | Layout fingerprint added |
| Rollback came too late | Tag and branch moved to Phase 0 |
| Kit too big; rain, fog and blur too early | Reduced and postponed |
| Panel folder has 15 scripts, not 19 | **Rejected:** it has 19 including the `prim/` subfolder |

**Added after the audit:** the ghost replay problem in Decision 1.
