# F1 2026 Speedometer HUD

[简体中文](README.zh-CN.md)

A broadcast-style speedometer for Assetto Corsa, built around the VRC Formula Alpha 2026. It follows
the camera car and draws what that car has: Straight Mode, Overtake, Boost and a full energy panel on
the FA26 Pro; the own systems of the standard FA26, RSS Formula Hybrid 2026, RSS Formula Hybrid X 2026
and the SP Mod F1 2026 cars; or a single DRS indicator on conventional cars. On all but the conventional cars a battery glyph
inside the dial shows the charge and whether the MGU-K is deploying or harvesting.

The [changelog](CHANGELOG.md) opens with one line per version and then the detail. See
[compatibility and validation](docs/COMPATIBILITY.md) for what has been checked in game and what
is still pending. The throttle arc shows AC's physics throttle, including the automatic gearbox's
brief upshift cut and the downshift auto-blip ([known issues](docs/KNOWN-ISSUES.md)).

![demo](docs/demo.gif)

*Demo recorded with v0.9.39: an FA26 Pro replay at Silverstone.*

The app runs in Custom Shaders Patch (CSP). It combines a MultiViewer-style dial with the car's
energy telemetry, so you can monitor deployment and harvesting while driving or watching a replay.
It reads the selected car's available data and does not modify car or track files. AI and
remote cars can expose fewer fields; missing data is never replaced by the player's controls.

## Vehicle compatibility

| Car | Display | Energy and replay |
| --- | --- | --- |
| FA26 Pro, exact ID `vrc_formula_alpha_2026_csp` | SM / OT / BOOST | Full Pro panel and original Pro replay stream |
| Native FA26, exact ID `vrc_formula_alpha_2026` | `SM` across the badge row, and BOOST; no `OT` badge, because the car has no Overtake Mode | Battery %, LOW / MEDIUM / HIGH / NODEPLOY, manual BOOST, Straight Mode, deployment request and recovery state |
| RSS Formula Hybrid X 2026, exact ID `rss_formula_hybrid_x_2026` | `SM` across the badge row (its DRS opens both wings, the car's X-mode), and BOOST; no `OT` badge | Battery %, the car's six MGU-K programs, manual override, deployment request, recovery state, and the energy deployed this lap against its 9 MJ limit (live only) |
| RSS Formula Hybrid 2026, exact ID `rss_formula_hybrid_2026` (since 0.9.42) | `SM` and `OT` side by side; no BOOST indication | Battery % from the car's own 4 MJ store, the selected Adaptive target, deployment request, net recovery, Overtake, and the energy recovered this lap against the lap's allowance (live only) |
| SP Mod F1 2026, exact IDs `f1_2026_amr26`, `f1_2026_mac26`, `f1_2026_mcl40`, `f1_2026_r26`, `f1_2026_rb22`, `f1_2026_sf26`, `f1_2026_w17` | `DRS` across the badge row (a rear-flap DRS), and BOOST | As for the RSS, with the SP Mod cars' seven programs and their 4 MJ limit |
| FA25 and other conventional cars | One centered DRS indicator, green only for a valid active state | No Pro energy panel; every car with a native DRS component gets a small DRS recording (before 0.9.39, only the exact FA25 CSP) |
| Cars without DRS | The same DRS indicator, always dark | No energy panel |

The **car selects the layout**. Track zones and rules affect availability, and actual reported
state controls activation. A FA25 on a 2026 track still shows DRS; a Pro without CAN data still
uses the Pro layout. Unknown state leaves indicators dark and numeric readings as `--`. The RSS and
SP Mod profiles are exact to those car IDs and come from the cars' own data files; another RSS
Formula Hybrid, or a renamed copy of one of these cars, uses the conventional layout.

## Display

**Dial:** speed, RPM and gear, with a blue speed arc, green throttle arc and red brake arc.
The speed scale runs from 0 to 360 km/h in steps of 60; above 360, the arc stays full while the
central number continues to show the actual speed. Curved `THROTTLE` and `BRAKE` labels identify
the input arcs. The layout and colours follow the MultiViewer style and are drawn in code.
For **FA26 Pro**, three indicators show the 2026 systems:

| Indicator | Dark | Colour states |
| --- | --- | --- |
| `SM` Straight Mode | not available | white = available, press to pre-latch · blue = pre-latched, engages at the zone · yellow = available but already inside the zone · green = wings in Straight Mode position |
| `OT` Overtake | not available | white outline = granted, waiting for the activation line · green = active this lap |
| Battery glyph | `--` with an idle ring | body magenta and reading `BOOST` while the Boost button is held / toggled · ring and terminal red while harvesting, green while deploying, magenta while Boost deploys, brighter with more power · bolt in the same hue, white on the magenta body · fill and digits amber when the figure is 10 % or less |

**Battery glyph:** the usable charge as a fill with the percentage inside, in the slot below the badge
row (`SM` / `OT` on the Pro, `SM` alone on the standard FA26).
The terminal is on the right by default, the way most battery icons face: the fill is anchored to the
left and drains towards it. The percentage sits beside the terminal and the bolt at the other end,
where it stands on the fill most of the time, so it is outlined like the digits (up to 0.9.38 the two
had each other's places). Setting the terminal to the left draws the mirror image, the side used by
0.9.3 to 0.9.37: the fill is anchored to the right, so deploying moves its edge to the right and
harvesting to the left, the same directions as the panel's MGU-K bar. The text is never reversed, and
nothing but the placement changes. The ring
around it shows the MGU-K flow of the current update, with brightness, width and a small halo
following the power on the Pro and the deployment request on the standard FA26. Nothing animates on
its own apart from the optional 120 ms brightness easing
(on by default; the state and hue are never eased). The body carries the Boost button exactly as the
former `BOOST` badge did, so Boost held into a braking zone reads as a magenta body with a red ring,
and while the command is held the body reads `BOOST` in place of the percentage — the fill still
shows the level, and once the charge is down to a single digit the amber number returns beside the
word. Switching the glyph off in settings brings the `BOOST` badge back.

**Pro energy panel:** can be shown or hidden in settings or with a bound key or wheel button.

- Battery: usable energy as a bar, `%` and `MJ / 4 MJ`.
- MGU-K: live power, green when deploying and red when harvesting, with a tick at the current
  power cap. The cap label reads `cap 200 kW` in a power-reduction zone, `cap 0 kW` when
  deployment is blocked and `clip -350 kW` while the car super-clips (forced harvesting at full
  throttle; the power is the one the deployment map sets for that split).
- Lap energy: deployed and harvested energy in MJ, with a bar showing progress towards the
  harvesting limit reported by the car. The limit varies by track and session; Overtake adds 0.5 MJ.
- Strategy: `STRAT n`, the current deployment-map split, and the PU mode name.
- Status chips: SM state, OT state, Boost, Charge mode, PL / PLP (power-limited states), pit limiter.

**Native FA26** has a compact panel with battery percentage, the native deployment name and a
`Deploying` / `Recovering` chip pair. Its battery glyph shows a green ring while the car's delivery
controller requests energy, brightness following that request; a red ring at a fixed brightness
while the car reports recovery; and a magenta body while the button is pressed. The request is what
the selected map asks for at the current throttle and speed, not a measured output: the ring is
never green in `NODEPLOY`, at very low speed or at the top of the speed range, where recovery can
still turn it red, and the green and red
brightnesses are separate declared scales that cannot be compared with each other or with the Pro's
power scale. BOOST represents the native manual override command, not automatic deployment or
guaranteed output power.
Native SM is the car's own DRS component, and its badge spans the whole row: dark when off, yellow
while available, green while the wings are open. The car reports "available" only inside a zone,
which is what yellow means on the Pro; there is no pre-latch and no white prompt. The standard FA26
has no Overtake Mode at all, so its dial has no `OT` badge. Recovery is distinct from Pro Charge / Anti mode.
No Pro MJ capacity, kW estimate, lap-recovery quota, split or PU mode is assigned to this car.

**RSS Formula Hybrid X 2026 and the SP Mod F1 2026 cars** (the native hybrids) follow the standard
FA26's rules with their own names. The panel names the car's selected MGU-K program (`No deploy`,
`Low`, `Balanced`, `High`, `Qualy`, `Override` on the RSS; `Charging`, `Balanced low`, `Balanced high`,
`Linear`, `Overtake`, `Top Speed`, `Hotlap` on the SP Mod cars) and adds **Lap deploy**: the energy
deployed this lap against the car's per-lap limit, as `3.21 / 9.0 MJ` with a green bar that turns
orange once the limit is reached. That row is live only and reads `--` in replays. The badge spans the
row as on the standard FA26 — dark when off, yellow while available, green while open — and reads
`SM` on the RSS, whose DRS opens both the rear and the front wing (the car's own dash calls it
X-mode), and `DRS` on the SP Mod cars, whose DRS is the rear flap. Neither car has an Overtake Mode:
RSS's `Override` and SP Mod's `Overtake` are deployment programs, and the override button is BOOST.
The ring's brightness is the requested share of that car's own MGU-K (about 346 kW on the RSS, 111 kW
on the SP Mod cars), and when the battery is empty the car itself lowers the request, so the ring
dims or goes dark. The SF-26 and MCL40 also charge their battery through an MGU-H under throttle,
which raises the percentage without a red ring. Availability comes from the track's zones: on the 2026
layout sampled, the badge turned yellow at every zone start with no gap to the car ahead required.

**RSS Formula Hybrid 2026** (since 0.9.42) uses the same compact panel but is read differently: the car
runs its energy system and its Straight Mode in its own script, so the HUD takes the battery, the wings,
the lap's recharge allowance, the Adaptive target and Overtake from the car's script inputs. AC's own
battery field is not used on this car; it refills under every braking and is not the car's 4 MJ store.
The dial shows `SM` and `OT` side by side, as on the FA26 Pro: `SM` is dark or green (the car publishes
no "available" state), `OT` is outlined while Overtake is available for the lap and green while it
delivers. The ring is green at the requested share of 350 kW and red while the battery gains charge;
that red is the net direction of the car's own energy ledger, so it can show while the MGU-K still
delivers a little. The panel names the selected Adaptive target (`Target 2.00 MJ`) and replaces Lap
deploy with **Lap recharge**: the energy recovered this lap against the lap's allowance (8.0 MJ in the
sampled race, 8.5 MJ on a lap with Overtake), purple, and orange once it is used up. Boost and No Deploy
have no readable channel on this car and are not shown.

Whether this car has Overtake in a race is decided by the car, not by the HUD or the track: it takes its
circuit rules from its own `regulations\<track ID>\RSS_Event_2026.ini`. On a track or layout without that
file it allows Overtake in practice and qualifying only, so `OT` stays dark for the whole race, and the
lap's recharge allowance is 8.5 MJ in every session.

By default, the HUD follows the **camera-focused car**. You can switch between cars in a replay
to view their recorded data, or bind a button to keep the HUD on your own car.

![v0.9.39 dial state illustrations: three FA26 Pro states and the standard FA26 with its full-width SM badge, battery terminal on the right (the default) with the percentage beside it](docs/dial-states.png)

## 2026 regulations

The following describes how these systems work in the VRC Formula Alpha 2026 Pro.

- **Straight Mode (SM, "X-mode")** opens the front and rear wing flaps to reduce drag. It is
  available to every car in the designated zones, without a gap requirement. Before entering a
  zone, press the button (DRS by default) at 200 km/h or more to pre-latch it. The wings open at
  the zone start at full throttle above 150 km/h, then close when you brake or drop below 90%
  throttle.
- **Overtake (OT)** changes the MGU-K power limit. Crossing the detection line within 1 s of
  the car ahead grants Overtake for the following lap: full 350 kW is available up to 337 km/h,
  rather than tapering from 290 km/h, and the harvesting allowance increases by 0.5 MJ. Overtake
  is always active in practice and qualifying.
- **Boost** overrides the deployment map and requests the current MGU-K power cap. It remains
  subject to the available battery energy and power limits, including those set by Overtake.
- **PL / PLP** indicate active and pending power limits. These relate to rules governing power
  changes, including a 200 kW minimum at full throttle for 1 s, a maximum reduction of 150 kW
  and limits on the rate of change.

## Requirements

- Assetto Corsa with Custom Shaders Patch. The VRC Formula Alpha 2026 needs CSP
  0.3.0-preview542 or newer. The app was developed and tested on build 4116.
- Pro energy data requires **VRC Formula Alpha 2026 Pro**. The standard FA26, the native hybrids
  (RSS Formula Hybrid X 2026 and the seven SP Mod F1 2026 cars), RSS Formula Hybrid 2026 and
  conventional DRS use separate adapters; other custom 2026 systems are not supported.
- The app consists of two Lua files and a manifest. No separate DLL, SimHub or Python installation
  is required.

## Install

**Release zip:** download `f1-2026-speedometer-hud-v0.9.42.zip` from the
[v0.9.42 release](https://github.com/Zhaoyi-Fan/f1-2026-speedometer-hud/releases/tag/v0.9.42)
and extract it into your Assetto Corsa root folder (the
one with `acs.exe`). You should end up with
`assettocorsa\apps\lua\f1_2026_speedometer_hud\manifest.ini`. Dropping the zip onto Content Manager
also works.

**Updating:** close the current game session, install the new zip over the existing app and
allow its files to be replaced. The existing HUD settings are retained. Start a new session or
replay and check that the settings window shows version **0.9.42**. Since 0.9.42 the RSS Formula Hybrid
2026 has its own layout: `SM` and `OT` badges, the battery glyph and a compact panel with a lap-recharge
row. Since 0.9.41 the FA26 Pro panel's
usable energy follows the charge percentage, which keeps it right on car version 1.1. Since 0.9.40 the RSS Formula Hybrid
X 2026 and the SP Mod F1 2026 cars have their own layout, with a taller compact panel. Since 0.9.39
the standard FA26 shows `SM` across the badge row and no `OT` badge, and the glyph's percentage sits
beside its terminal.
Since 0.9.38 the battery glyph faces right; set Display › Battery terminal to Left to put the terminal
back on the left. The dial no longer has side
bars, so the window is 340 units wide plus the panel for every car (with the bars on it was up to
98 units wider for the Pro and 62 for the standard FA26) and the energy panel sits closer to the
dial; drag the window once if it lands somewhere new.

**From source:** close AC and run `tools\deploy.ps1 -AcRoot "D:\path\to\assettocorsa"
-BackupRoot "D:\HUD-backups"` in PowerShell. The backup folder must be outside the repository
and game installation. The script backs up and verifies only the three managed app files,
retaining settings and unrelated files.
To undo one installation, use the same script with `-AcRoot` and
`-RestoreManifest "D:\HUD-backups\<deployment>\deployment.json"`.

Then in game: open the CSP apps sidebar and enable **F1 2026 Speedometer HUD**. The HUD window
has no background; hover it to get the title bar and drag it where you want it.

## Usage

- Open the app's settings (gear icon on the HUD's floating title bar).
- **Display**: scale, show the energy panel, battery glyph in the dial (off restores the `BOOST`
  badge), battery terminal side (right by default; hover it for the difference), ease the battery ring
  brightness, follow the camera-focused car, lock to the player car, dial font (default Bahnschrift),
  Chinese label font (default Microsoft YaHei UI).
- **Language**: switch between English and 简体中文. Abbreviations such as SM, OT, BOOST, PL,
  PLP, STRAT, PU, MGU-K, KMH, RPM and GEAR remain the same in both languages.
- **Bindings**: two buttons you can bind to keys or wheel buttons, "toggle energy panel" and "lock
  to player car".
- **Replay**: record supported states for car slots 0–21 (on by default).
- **Diagnostics**: data-source line under the panel, a diagnostics file, and a "log mode" checkbox
  that reveals the raw decoded values.

## Replays

The original Pro stream is unchanged: 22 slots, 11 bytes per slot, every second replay frame.
A separate native-state stream uses 22 slots at 6 bytes per slot each replay frame, including
vehicle/slot identity and independent validity bits. It records native FA26 fields, and the DRS
state (component, availability, open wing) of the exact FA25 CSP and, since 0.9.39, of every other
car that reports a native DRS component. A car without DRS takes no slot, and the Pro uses only its
own stream. Actual file growth depends on replay timing and compression.

Version 0.9.39 gave those other cars their own car-family code in the same layout. Earlier versions
do not know that code and leave such slots unread, so a 0.9.39 recording opened in 0.9.38 shows those
cars' DRS as unavailable; the standard FA26 and FA25 slots read exactly as before, in both directions.

Version 0.9.35 added the standard FA26's deployment request to that stream without changing its
size or layout: it travels in four free bits of the byte that already carried the strategy index.
Recordings made by earlier versions restore exactly as before. A recording made by 0.9.35 and
opened in an earlier version shows the standard FA26's strategy as unavailable, because those
versions accept that byte only as a plain index; every other recorded field still restores.

Version 0.9.40 keeps the RSS Formula Hybrid X 2026 and the SP Mod F1 2026 cars in that generic family
and adds their battery, BOOST, program, recovery and deployment request to the same record, again
without changing the layout. Version 0.9.39 still reads those cars' recorded DRS and nothing else; a
0.9.39 recording opened in 0.9.40 gives them their DRS and leaves the energy readings unknown. The
lap-deploy row is not recorded. CSP's own playback of these cars returns no energy or DRS history.

Version 0.9.42 records the RSS Formula Hybrid 2026 in the same generic family, with the hybrids' fields
plus Overtake in bits that were free. Versions 0.9.40 and 0.9.41 open such a recording and show the
car's open wings as a `DRS` light and nothing else; the lap-recharge row is not recorded.

When that data is present, the HUD can show the recorded energy readings in saved and in-session
replays. Other users with the app installed can also view the data in a shared replay.

Old Pro replays retain the original stream reader and the Pro-only native H / I wing fallback.
Replays recorded by versions 0.9.2 to 0.9.36 hold no energy data in the frames where Straight Mode was
engaged; 0.9.37 records those frames again, but existing files cannot be repaired.
Old native FA26 samples did not restore battery, manual BOOST or deployment changes; absent
valid app recording, these remain unknown. AC's replay data does keep each car's open wing, but CSP
does not give it back to apps during playback: on the FA25 CSP and the standard FA26, `drsActive`
stayed false and `drsAvailable` true throughout, and on the standard FA26 that included every checked
frame in which the replay itself has the wing open. A replay recorded without this app therefore
shows DRS dark, without claiming a known closed wing.
Reliable native replay support must be verified per car and field, not inferred from a returned
false or zero. Installing the app does not add missing history to an existing replay.

Disabling recording clears live write buffers. Playback never writes them; every read rebuilds
the selected car's state, including pauses, seeks and camera changes. Sharing a replay needs no
extra files; the diagnostics log and the CSP settings storage are separate from the replay.

## Settings reference

| Setting | Default | Notes |
| --- | --- | --- |
| Scale | 1.00 | 0.5 to 2.5 |
| Show energy panel | on | also a bindable button |
| Battery glyph in the dial | on | off restores the `BOOST` badge |
| Battery terminal | Right | the usual battery icon: fill anchored to the left, percentage beside the terminal, bolt at the left end; Left mirrors it (the side used before 0.9.38) |
| Ease the battery ring brightness (120 ms, decorative) | on | brightness only; the state and hue are never eased |
| Follow camera-focused car | on | falls back to the player car when no car is focused |
| Lock to player car | off | also a bindable button |
| Font / Chinese label font | Bahnschrift / Microsoft YaHei UI | any installed DirectWrite font |
| Language | English | 简体中文 available |
| Record supported car states into replays | on | slots 0–21 |
| Show data source and enable diagnostics | on | small grey line under the panel |
| Write diagnostics to the CSP log every 5 s | on | `[F1-2026-HUD]` lines |
| Show technical readout (log mode) | off | raw values in the settings window |

## Data sources

In live Pro sessions, speed, RPM, gear, throttle, brake, battery state and STRAT come from CSP's car state. The
2026-specific channels (MGU-K power and cap, lap deploy / regen and the regen limit, deployment
split, PU mode, Overtake, Boost, Charge, PL / PLP, Straight Mode latch and activation) come from
the VRC car's telemetry bus, read at runtime through CSP's shared storage. No file of the car or
track is read from disk or modified, so checksums are unaffected. Details, channel names and the
replay format are documented in [docs/DATA-CONTRACT.md](docs/DATA-CONTRACT.md).

## Troubleshooting

- **"waiting for the CAN map" for a long time**: the car publishes its telemetry map a few seconds
  after the session starts (about 15 s after a race launch). If it never arrives, check that you
  are in the Pro (CSP) version of the car and that there is **no unpacked `data` folder** next to
  `data.acd` in `content\cars\vrc_formula_alpha_2026_csp`. The car's physics script refuses to run
  with an unpacked data folder, preventing the car from starting and the HUD from receiving data.
  Move that folder out of the car directory and restart the session.
- **A value shows `--`**: that field is missing, unvalidated, or was not recorded. The car's
  layout remains stable. Conventional cars deliberately have no Pro energy panel.
- **Chinese labels look wrong**: set a different Chinese label font in the settings.
- **Diagnostics**: `Documents\Assetto Corsa\logs\f1_2026_speedometer_hud_diag.log` accumulates
  across launches; the CSP log gets the same lines tagged `[F1-2026-HUD]`.

## Limitations and planned features

- Replays record up to 22 cars, with indices 0–21. Cars with index 22 or higher are not recorded.
- The standard FA26 and the native hybrids have smaller, distinct feature sets. Other custom 2026
  mods and equal telemetry coverage for online remote cars are not claimed.
- A live Pro session on the 0.9.2 adapter (including AI cars), mixed-camera operation and actual
  font rendering still require the in-game checks listed in
  [COMPATIBILITY.md](docs/COMPATIBILITY.md). Offline tests are not a substitute for those checks.

## Credits and disclaimer

- Car, physics and telemetry bus: [VRC Modding Team](https://www.virtual-racing-cars.com/)'s
  Formula Alpha 2026.
- Native-hybrid profiles: read from Race Sim Studio's Formula Hybrid X 2026 and SP Mod's F1 2026 cars.
  No file of either is included.
- RSS Formula Hybrid 2026: the profile uses only values the running car publishes and its plain-text
  data files. None of its scripts or files is included.
- The dial layout and colours are based on the community's MultiViewer-style speedometer
  overlays. No assets from those apps are included.
- Runs on [Custom Shaders Patch](https://acstuff.club/patch/).
- Not affiliated with Formula One, the FIA, Kunos, VRC, Race Sim Studio or SP Mod. "F1" is used
  descriptively.

## License

MIT, see [LICENSE](LICENSE).
