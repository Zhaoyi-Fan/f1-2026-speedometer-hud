# Known issues — version 0.9.42

Updated 2026-12-05 for version 0.9.42 (RSS Formula Hybrid 2026, read from the car's own script inputs), on
top of version 0.9.41 (the Pro panel's usable energy from the charge, for VRC FA26 1.1), on
top of version 0.9.40 (native-hybrid layouts for RSS Formula Hybrid X 2026 and the SP Mod
F1 2026 cars), on top of version 0.9.39 (the glyph's percentage beside its terminal, the standard FA26's
badge row and DRS recording for every car with native DRS, on 0.9.38's right-facing battery glyph and its terminal setting, 0.9.37's Straight Mode
latch fix, 0.9.36's word BOOST, 0.9.35's standard-FA26 deployment request and 0.9.3's in-dial battery
glyph; replay-stream layouts as in 0.9.2).

## Native hybrids: what the ring, the badge and the Lap deploy row mean

RSS Formula Hybrid X 2026 and the SP Mod F1 2026 cars follow the standard FA26's rules (next sections),
with a few points of their own:

- the ring's brightness is the requested share of that car's own MGU-K, about 346 kW on the RSS and
  111 kW on the SP Mod cars, so equal brightness on two cars is not equal power. The RSS's `Low`,
  `Balanced` and `High` programs ask for at most about 0.29 and stop at 270–300 km/h, so the ring is
  dim or dark on long straights; `Qualy` lights it up to 0.8, `Override` and the button fully;
- at an empty battery the car lowers the request by itself (the RSS's held button fell from 1 to 0;
  the SP Mod AI dropped to about 0.05), so the ring dims or goes dark while the percentage reads 0 %;
- the SF-26 and MCL40 also charge the battery through an MGU-H under throttle. That raises the
  percentage without the car reporting recovery, so no red ring is drawn for it;
- **Lap deploy** is live only and reads `--` in replays. It turns orange at the car's per-lap limit;
  that state is drawn by the same code as the rest of the row but was not reached in the sampled races;
- the badge's availability comes from the track's zones as AC applies them to its own DRS component. On
  the 2026 layout sampled (zones without a detection point) the driven car's badge rose at every zone
  start in a race, with no car within a second. On a layout with classic DRS zones AC's own detection rule decides
  instead; that case was not sampled.

## RSS Formula Hybrid 2026: what is and is not shown

The car runs its energy system and its Straight Mode in its own script. The HUD reads what that script
publishes, which leaves a few gaps and a few readings that differ from the other hybrids:

- **no Boost and no No Deploy indication.** No channel carrying either command was found, so the
  glyph's body never turns magenta and a No Deploy stretch simply shows no deployment;
- **`SM` is dark or green, never yellow.** The car publishes its wing positions but no "available"
  state. The badge is green while either wing is more than half open;
- **`OT` stays dark in races on most tracks: that is the car.** The car takes its circuit rules from its
  own `regulations\<track ID>\RSS_Event_2026.ini`. Without that file for the loaded layout it allows
  Overtake in practice and qualifying only (and a recharge allowance of 8.5 MJ in every session), so no
  detection ever happens in a race. Three races on 2026 Silverstone and Suzuka layouts without such a
  file showed no Overtake at all, while a practice session on the same layout showed it available from
  the first moment;
- **what `OT` has been seen to do.** On the driven car: available (outlined) throughout a practice
  session. On AI cars in a race on a circuit that has the rules file: the Overtake input read 1 from the
  detection line (a car within one second) through the following lap, whose recharge allowance was
  8.5 MJ, and 2 for the moments it delivered above 292 km/h. The driven car's Overtake button has not
  been pressed with the app running, so its green state is still pending there;
- **the red ring is the battery's net direction**, taken from the car's own energy ledger over its last
  step of at least 0.1 s (more than 5 kW gained; the state expires 0.3 s after the last change). The
  car recovers through the engine under part throttle while it deploys, so under part throttle the
  ring can alternate between green and red as the net flow changes sign. That alternation is the
  car's, not a display fault;
- **the ring's brightness is the requested share of 350 kW**, AC's `kersInput`, which on this car is
  the output of the delivery controllers the script feeds;
- **the battery percentage is the car's 4 MJ store.** AC's own battery field refills under every
  braking on this car and is ignored;
- **Lap recharge** is live only and reads `--` in replays. Its allowance is the one the car publishes
  for the lap (8.0 MJ in the sampled race, 8.5 MJ with Overtake);
- **the car must be running its script**: CSP with extended physics, as the car requires. Until the
  script publishes the lap's allowance every reading stays `--`;
- the channel readings come from one race at Red Bull Ring GP with an autopilot in the player's slot
  and five AI cars. The layout was then driven and seen on screen in practice and three 20-car races on
  2026 Silverstone and Suzuka layouts. A recording played back in game is still pending.

## Replays recorded without the app show conventional DRS dark

AC's replay data keeps each car's open wing, and the wing moves on screen, but CSP does not give that
state back to apps during playback, so the `DRS` indicator (and the standard FA26's `SM`) can only
come from this app's own recording. From 0.9.39 every car with a native DRS component is recorded
(before, only the standard FA26 and the FA25 CSP). Replays recorded without the app or with recording
switched off, and replays of other cars made before 0.9.39, stay dark rather than showing a closed wing.
Version 0.9.38 and earlier leave the new DRS records of cars other than the standard FA26 and the FA25
CSP unread.

## Pro replays recorded between 0.9.2 and 0.9.36 lose their Straight Mode stretches

**Fixed in 0.9.37 for new recordings; existing files cannot be repaired.** The latch channel reports 4
while Straight Mode is engaged. From 0.9.2 the reader accepted only 0-3, and the latch is one of the
fields the original stream requires before it writes a frame, so those frames were never written: in
playback the whole energy readout falls back to `--` for as long as the mode was open, which on a fast
circuit is most of every straight. The live display was never affected, because it does not need the
frame to be complete. Recordings made before 0.9.2 are also complete, because that writer clamped the
value to 3 instead of rejecting it — those files show the engaged state as `available inside the zone`,
while 0.9.37 records it as itself.
See [COMPATIBILITY.md](COMPATIBILITY.md) for validation scope.

## Battery ring around automatic upshifts: sampled, no flicker

**Observed, not proved.** The automatic gearbox cuts the physics throttle for one or two frames on
each upshift (next section), and the open question was whether `rearMotorPowerKW` dips below the
−5 kW deadband during that cut and turns the ring red for those frames. A session driven with the
automatic gearbox on 2026-09-16 showed no such flicker: the throttle arc collapses on each upshift
while the ring holds its state. This is an observation of the drawn result, not a measurement that
the reported power stayed inside the deadband.

## The standard FA26's green ring: what is normal

The ring follows the deployment request of the car's own delivery map, so several idle states are
the car behaving correctly rather than a missing reading:

- `NODEPLOY` requests nothing at any speed, so the ring is never green while that map is selected;
  it still turns red whenever the car reports recovery;
- the maps request nothing below a low speed threshold, so slow corner exits and standing starts
  deploy nothing at full throttle, and nothing at the very top of the speed range either;
- the request is proportional to the throttle, so it follows the same gearbox assists as the
  throttle arc: the automatic upshift cut darkens it briefly and the downshift auto-blip can light
  it for 75–90 ms inside a braking zone. Like the arc, this is drawn as reported;
- the maps do not rank by how much they request: one can ask for a smaller share than another at
  the same throttle and speed and trade it for a wider speed range, so the ring is legitimately
  dimmer in one map than in another. The brightness is the request, not a ranking;
- a replay stores the request in steps of 1/14, while the live ring lights from 0.02 up. A request
  between those two figures therefore reads as a faint green ring live and as an idle ring in the
  replay of the same lap. Both draw exactly what they hold; nothing is held or smoothed;
- the request is a command. Whether the car keeps requesting energy it cannot deliver — an empty
  battery, the pit limiter engaged — is the car's behaviour, and the ring reports the request
  either way. The charge percentage inside the glyph is the reading to trust for what is left.

## Throttle arc and recovery chip flicker around gear shifts: by design

**Explained; shown as recorded by design.**

The HUD draws `car.gas`, which is AC's physics throttle after gearbox assists. Each replay car
frame stores this value next to the driver's pedal value, but CSP exposes only the physics value.
In 42 of 42 probe samples where the two stored values differ, Lua's `car.gas` followed the
physics value.

- **Upshift with the automatic gearbox**: the physics throttle drops to 0 for one or two 15 ms
  frames while the pedal stays pressed, so the green arc collapses briefly. The cut happened on
  every automatic upshift in the sampled replays. Manual upshifts have no cut: across a manual
  ordinary FA26 session and two Pro sessions, 0 of 146 upshifts had one.
  Automatic upshifts occur at a fixed speed per gear (for example 186–187 km/h for 3→4 in one
  replay), while the manual ones scatter.
- **Downshift with auto-blip**: the physics throttle rises to about 94 % for 75–90 ms while the
  pedal is released, and native recovery pauses for the same time. This matches the engine blip
  a driver hears and is kept.

Tried on 2026-09-13 and removed:

- a 100 ms throttle smoothing with a recovery debounce, which reduced the size of the flashes but
  not their number (43 → 41 in one replay);
- an 80 ms delayed shift filter, which removed them but also hid the downshift blips.

The pedal arcs and recovery chip are now drawn exactly as reported.

## Blank frames in replays saved with the first native-stream writer

The first compatibility writer cleared replay slots before rewriting them. The CSP recording
thread could capture that empty state, leaving isolated all-zero records (41 in one 141 s test
replay, unrelated to shifts). The battery bar, strategy and state badges show missing data on
those frames. The corrected writer prepares data before publishing.

An end-to-end check fed a post-fix recording frame by frame through the production replay reader
and main HUD. Every drawn battery value, strategy, recovery chip, SM and BOOST badge and throttle
arc matched the recorded value on all 7,306 recorded frames, with 0 blank frames. The same check
finds all 41 blank frames in the pre-fix recording. Existing pre-fix replays are not patched.
The `replayGaps` diagnostic reports such holes during playback.

## Other open acceptance items

Listed in COMPATIBILITY.md: a live Pro session on the 0.9.2 adapter (including AI cars and a new
Pro recording), the standard FA26's deployment request against its four maps and the speed
thresholds above, exact FA25 supplemental replay recording, mixed-camera behaviour, no-DRS
rendering and actual fonts at any scale.
