# Art Direction
## FLOWSTATE — Pre-Prototype Stage

---

## Visual Identity Statement

FLOWSTATE is a rain-wet concrete megastructure at night, lit by its own neon, driven through at 50 m/s. Three words: **brutalism** (monumental raw concrete, repeated fins, deep overhangs), **realism** (believable materials and light) and **neon** (the light source and the wayfinding). It does not reference military or traditional motorsport.

This replaces the earlier comic / graffiti direction. Plan and build status: `017_Visual_Overhaul_Plan.md`.

---

## Color Direction

Roughly 80% dark concrete, 15% light spilled from neon, 5% neon itself. On the track, each colour has one meaning:

| Colour | Meaning |
|--------|---------|
| Cyan | Edge of the drivable lane |
| Magenta | A wall you can ride |
| Amber | Gap or hazard |
| White | Start, checkpoint, finish |

Low barriers are plain concrete with no neon top. Building signs use only red, violet or green, so they never read as a track signal.

What is locked: **dark background, strong contrast, and neon as the only strong colour.**

---

## Materials and Light

- Concrete shows board marks, panel joints, tie holes, rain streaks and worn, bevelled edges
- Roads are wet: puddles, streaked neon reflections, tail lights smeared down the road
- Occlusion is baked into the meshes. Screen-space AO and reflections stay off; reflections come from probes and the road shader
- Buildings are generated from seeds, with lit rooms behind the glass

---

## Vehicle Design Direction

The AE86 stays for now, optimised. It is a recognisable real car, so an original design is needed before anything goes public.

- Silhouette is instantly readable
- Clear-coat paint, glass, working lights, spinning and steering wheels
- Emissive elements respond to speed, boost and braking
- The car picks up the colour of the neon it drives past

---

## Speed Representation

Speed must be felt, not just seen on a speedometer.

### Methods (in priority order for prototype):

**1. Motion Blur / Speed Lines**
Neon, wet reflections and rain streaking past carry most of the sense of speed. Any blur or speed lines on top stay subtle.

**2. Dynamic FOV**
FOV expands as speed increases. Subtle at low speed, significant at top speed. Snaps back quickly on deceleration. Range: approximately 70° idle → 82° max speed, 87° on boost (dev: the camera must stay controlled).

**3. Camera Lag**
Camera follows with a slight speed-dependent lag that creates a sensation of being pulled forward.

**4. Particle Trails**
Emissive particle trail from the vehicle. Scale with speed. Persist briefly.

**5. Screen Distortion (Stretch)**
At boost or peak speed: brief chromatic aberration or lens distortion on the edges. Use sparingly — 2–3 seconds maximum.

---

## Surface Feedback

Each surface type should have distinct visual language:

| Surface | Visual Cue |
|---------|-----------|
| Ground | Dust/spark particles on high-speed turns |
| Wall | Emissive edge sparks on contact and while riding |
| Ceiling | Inverted light bloom on vehicle underside |
| Transition | Brief flash / streak on gravity change |

---

## Flow State Visuals

As the Flow multiplier increases, the world should feel more intense:

- **All levels:** lane neon brightens with Flow and pulses when a move adds to it (built)
- **Flow 1–2:** Normal
- **Flow 3:** Vehicle trail becomes more prominent
- **Flow 4:** Subtle edge glow on the vehicle, slight vignette intensification
- **Flow 5 (Max):** Screen edge glow, particle density increase, FOV slightly wider

This is a *gradual escalation*, not a binary mode switch.

---

## Track Visual Language

Tracks are movement sculptures. Visual design should support navigation at high speed.

**Key rules:**
- Surface edges must be clearly readable — use emissive edge lines
- Upcoming hazards / transitions must be predictable from a distance
- Color can be used to signal surface type (wall color vs floor color)
- No clutter inside the track line — all decoration is peripheral

**Anti-goals:**
- No generic racing game aesthetics (no sponsor logos)
- No fog that obscures upcoming track geometry

---

## UI / HUD Philosophy

HUD is minimal. The world communicates speed and flow more than the HUD does.

**Prototype HUD elements:**
- Flow multiplier (large, in-world-feeling, top center or screen edge)
- Current score (small, top corner)
- Timer (small, top corner)
- Speedometer (optional — may be unnecessary if speed feels perceptible)

**HUD style:**
- No traditional racing game chrome
- Flat, high-contrast, condensed bold typography (Anton)
- HUD elements should fade when not actively changing

---

## Prototype Scope for Art

At prototype stage, art quality is explicitly secondary to movement quality. The following is acceptable:

- Placeholder geometry tracks (grey-boxed with emissive edges)
- Simple vehicle mesh (even a capsule/box with an emissive trail)
- Basic particle effects only
- No audio required

What is **not** acceptable even at prototype:
- Visual feedback that makes movement harder to read
- A camera that obscures the action
- No speed feedback at all (even placeholder effects must exist)
