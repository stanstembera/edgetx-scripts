# rc-telemetry-scripts

Telemetry scripts for flight tracking on RC transmitters. The repository has two main parts:

| Platform          | Folder               | Models                                 |
|-------------------|----------------------|----------------------------------------|
| [EdgeTX](#edgetx) | [`edgetx/`](edgetx/) | DLG sailplanes, motor models, EDF jets |
| [Ethos](#ethos)   | [`ethos/`](ethos/)   | DLG sailplanes, EDF jets               |

Both parts are organized the same way, by language and display:

```
edgetx/
  en/   128x64/  212x64/  color/
  cz/   128x64/  212x64/  color/
ethos/
  en/   color/
  cz/   color/
```

The [CSV log format](#csv-log-format) is the same on both platforms.

The screenshots below come from simulations with sample flights.

## EdgeTX

Both language folders hold three variants by display:

| Folder    | Resolution | Example radios                                     |
|-----------|------------|----------------------------------------------------|
| `128x64/` | 128x64 px  | FrSky Taranis Q X7 / X9 Lite, RadioMaster Zorro    |
| `212x64/` | 212x64 px  | FrSky Taranis X9D / X9D+ / X9D+ SE / X9E           |
| `color/`  | color      | RadioMaster GX15 (480x320), EdgeTX 2.12.3 or newer |

The two monochrome variants are identical in logic and differ only in screen
layout. The color variant is described in [Color radios](#color-radios).

The 212x64 variant uses the extra width for a wider altitude graph (128 px of
samples instead of 92) and a dedicated info panel on the right, so values no
longer overlap the graph.

The paths below are for the English version. For Czech take the same folders from
`edgetx/cz/`, see [Czech version](#czech-version--česká-verze).

`DLGF3K`, `MOTOR` and `RESULT` are telemetry screens and belong in
`SCRIPTS/TELEMETRY/`; `LOGVIEW` is a standalone tool for reviewing the recorded
logbooks and belongs in `SCRIPTS/TOOLS/`.

### Installation (monochrome radios)

1. Copy desired scripts from the folder matching your radio (`edgetx/en/128x64/SCRIPTS/TELEMETRY/` or `edgetx/en/212x64/SCRIPTS/TELEMETRY/`) to `SCRIPTS/TELEMETRY/` on your radio's SD card.
2. In EdgeTX, open the model settings, go to the **DISPLAY** page, set a screen to type **Script** and select the script.
3. Optionally add `RESULT` as a second telemetry screen (for DLGF3K).
4. Long-press **[ENT]** on the telemetry screen to configure the switch.
5. For the logbook viewer, copy `LOGVIEW.LUA` from `SCRIPTS/TOOLS/` of the matching folder to `SCRIPTS/TOOLS/` on the SD card. It then appears in **Radio settings → Tools** as *LOGVIEW*; it can also be run straight from the SD browser (**Radio settings → SD card**, long press the file → **Execute**).

### Scripts

#### DLGF3K.LUA — DLG Flight Telemetry

Real-time altitude graph with flight state tracking for DLG sailplanes.

**Features:**
- Live altitude vs. time graph with auto-scaling axes
- Automatic flight state detection (ready → launch climb → gliding → stopped)
- Tracks launch altitude, max altitude, max GPS speed, flight duration and lap (glide) time
- Flight logbook with CSV export to SD card
- Audio feedback on state changes
- Configurable launch switch (SA–SH) with persistent config
- Configurable launch switch position (UP/DOWN)
- Configurable stop mode: altimeter-based (ALT) or manual switch (SW)
- Barometric sensor auto-reset on init

**Setup menu** (long-press **[ENT]** in idle state):

| Setting    | Options    | Description                                      |
|------------|------------|--------------------------------------------------|
| Switch     | SA–SH      | Which switch controls launch                     |
| Launch     | UP / DOWN  | Switch position to activate launch mode          |
| Stop       | ALT / SW   | ALT = altimeter landing detection, SW = manual   |

- **ALT mode** (default): flight stops when altitude drops below threshold AND switch is off
- **SW mode**: flight stops only when switch is flipped off — useful when landing below threshold altitude

**User-adjustable settings** (edit in script):

| Variable       | Default | Description                          |
|----------------|---------|--------------------------------------|
| `yMaxInit`     | 40      | Initial max altitude on graph (m)    |
| `xMaxInit`     | 30      | Initial max time on graph (s)        |
| `tresholdAlt`  | 2       | Altitude threshold for detection (m) |
| `saveLog`      | true    | Enable CSV logging to SD card        |
| `audioState`   | true    | Enable audio feedback                |

**Required sensors:** Alt, VSpd, RxBt

**Optional sensors:** GSpd (ELRS GPS for max speed tracking)

**Display:**

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/dlgf3k-128x64.png" alt="DLGF3K during the glide on a 128x64 display" width="400"> | <img src="docs/img/dlgf3k-212x64.png" alt="DLGF3K during the glide on a 212x64 display" width="400"> |

`Flt` flight number, `Alt` altitude, `LnA` launch altitude, `Lap` glide time after the release,
`Dur` flight duration, `max` maximum GPS speed, `RxB` receiver voltage. On 128x64 the large values
are the altitude and the lap, the duration is at the bottom.

**Log files:** `/LOGS/<ModelName>-LogBook-YYYY-MM-DD.csv`

#### MOTOR.LUA — Motor Model Telemetry

Real-time altitude graph with flight tracking for motor-powered models.

**Features:**
- Live altitude vs. time graph with auto-scaling axes
- Simple two-state flight tracking (stop ↔ flying)
- 3-position switch support: motor on / off / telemetry reset
- GPS speed display with max speed tracking (requires ELRS GPS)
- Falls back to VSpd display when GPS is not available
- GPS speed blinks when satellite count is low (< 6)
- Battery cell voltage (Cels) and RxBt display with low-voltage warning
- Flight logbook with CSV export to SD card
- Audio feedback on state changes
- Configurable motor switch (SA–SH) and position with persistent config

**Setup menu** (long-press **[ENT]** in idle state):

| Setting    | Options    | Description                                      |
|------------|------------|--------------------------------------------------|
| Switch     | SA–SH      | Which switch controls the motor                  |
| Motor on   | DOWN / UP  | Switch position to activate motor / start flight |

With a 3-position switch, the opposite position resets telemetry (flight counter, barometer, graph).

**Display:**

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/motor-128x64.png" alt="MOTOR in flight on a 128x64 display" width="400"> | <img src="docs/img/motor-212x64.png" alt="MOTOR in flight on a 212x64 display" width="400"> |

`Dur` flight duration, `Spd` GPS speed (vertical speed without GPS), `mx` / `max` maximum speed,
`B` / `Bat` flight battery voltage, `RxB` receiver voltage.

**User-adjustable settings** (edit in script):

| Variable       | Default | Description                          |
|----------------|---------|--------------------------------------|
| `yMaxInit`     | 40      | Initial max altitude on graph (m)    |
| `xMaxInit`     | 30      | Initial max time on graph (s)        |
| `saveLog`      | true    | Enable CSV logging to SD card        |
| `audioState`   | true    | Enable audio feedback                |

**Required sensors:** Alt, VSpd, RxBt, Cels

**Optional sensors:** GSpd, Sats (ELRS GPS)

**Log files:** `/LOGS/<ModelName>-LogBook-YYYY-MM-DD.csv`

#### RESULT.LUA — Flight Results

Companion telemetry page that displays lap times of the recorded flights. Reads data from the `logBook` populated by DLGF3K.

- **128x64:** 5 flights in a single column
- **212x64:** 10 flights in two numbered columns

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/result-128x64.png" alt="RESULT with the lap times on a 128x64 display" width="400"> | <img src="docs/img/result-212x64.png" alt="RESULT with the lap times on a 212x64 display" width="400"> |

#### LOGVIEW.LUA — LogBook Viewer

Standalone script that browses the CSV logbooks already stored on the SD card, so
past flights can be reviewed without a computer and without the model being
connected. It is **not** a telemetry screen — it lives in `SCRIPTS/TOOLS/` and is
started from the radio menu.

**Features:**
- Lists the `-LogBook-` files in `/LOGS`, newest first, across all models
- Lists the flights of the selected file with take-off time, max altitude, launch altitude, lap and duration
- Redraws the stored altitude graph of any flight, with auto-scaled Y-axis
- Steps through flights directly from the graph page with **[+/-]**
- Reads the card in small chunks, so large logbooks open without running out of memory
- Rejects files that are not logbooks (an EdgeTX telemetry log also starts with `Date,`)

**Pages and keys:**

| Page     | Keys                                                       |
|----------|------------------------------------------------------------|
| Files    | **[+/-]** select file, **[ENT]** open, **[EXIT]** quit     |
| Flights  | **[+/-]** select flight, **[ENT]** graph, **[EXIT]** back  |
| Detail   | **[+/-]** previous / next flight, **[EXIT]** back          |

**Display:**

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/logview-flights-128x64.png" alt="LOGVIEW, flights of one file on a 128x64 display" width="400"> | <img src="docs/img/logview-flights-212x64.png" alt="LOGVIEW, flights of one file on a 212x64 display" width="400"> |

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/logview-detail-128x64.png" alt="LOGVIEW, graph of one flight on a 128x64 display" width="400"> | <img src="docs/img/logview-detail-212x64.png" alt="LOGVIEW, graph of one flight on a 212x64 display" width="400"> |

`Mx` / `Alt` maximum altitude, `Ln` / `LnA` launch altitude, `Lp` / `Lap` glide time, `D` / `Dur` duration,
`S` / `Spd` maximum speed. At the bottom is the take-off time, `4/6` is the position in the list.

**User-adjustable settings** (edit in script):

| Variable      | Default   | Description                                      |
|---------------|-----------|--------------------------------------------------|
| `logDir`      | `/LOGS`   | Directory scanned for logbook files              |
| `maxFlights`  | 200       | Newest flights kept in memory per file           |
| `chunkSize`   | 480       | Bytes read from the card per read call           |
| `chunkPerRun` | 16        | Read calls per screen refresh                    |
| `probeDays`   | 60        | Days searched back if `dir()` is unavailable     |

If a file holds more flights than `maxFlights`, the oldest ones are dropped and the
title shows e.g. `200 of 250`.

On firmware without the `dir()` function the folder cannot be listed, so the viewer
falls back to probing logbook file names of the **current model** for the last
`probeDays` days.

### Color radios

EdgeTX radios with a color display do not run scripts from `SCRIPTS/TELEMETRY/`,
so in `edgetx/en/color/` the telemetry pages are **widgets**:

| File                         | Purpose                                             |
|------------------------------|-----------------------------------------------------|
| `WIDGETS/DLGF3K/main.lua`    | DLG flight telemetry                                |
| `WIDGETS/DLGTOUCH/main.lua`  | DLG flight telemetry controlled by touch gestures   |
| `WIDGETS/MOTOR/main.lua`     | Motor model telemetry                               |
| `WIDGETS/EDF/main.lua`       | EDF jets: consumed battery capacity (mAh)           |
| `WIDGETS/RESULT/main.lua`    | Flight times, longest first                         |
| `WIDGETS/FLTLIB/lib.lua`     | Shared code, **required by all but RESULT**         |
| `SCRIPTS/TOOLS/LOGVIEW.lua`  | Logbook viewer with touch control                   |

| DLGF3K | MOTOR |
|---|---|
| <img src="docs/img/dlgf3k-color.png" alt="DLGF3K during the glide on a color display" width="400"> | <img src="docs/img/motor-color.png" alt="MOTOR in flight on a color display" width="400"> |

| RESULT | LOGVIEW |
|---|---|
| <img src="docs/img/result-color.png" alt="RESULT with the lap times on a color display" width="400"> | <img src="docs/img/logview-detail-color.png" alt="LOGVIEW, graph of one flight on a color display" width="400"> |

Flight detection, sensors and the CSV format are the same as in the monochrome
scripts, `AltGraph` has 160 samples. Differences:

- Settings are in the widget settings, stored separately for each model. There is no `.cfg` file.
- Flights are tracked and logged even when another screen is displayed.
- The layout adapts to the widget size, from full screen down to a small zone.
- The graph is colored by vertical speed: green climbing, pale yellow level, red sinking.
  The full color is reached at 3 m/s (`VARIO_MAX` in `lib.lua`).
- The orange line in the graph marks the launch altitude.

**Widget settings:**

| Setting                      | Widget        | Default   | Description                           |
|------------------------------|---------------|-----------|---------------------------------------|
| Launch switch / Motor switch | DLGF3K, MOTOR | SC        | Switch starting the flight            |
| Launch position              | DLGF3K        | DOWN      | Position that activates launch mode   |
| Motor on position            | MOTOR         | UP        | Position that starts the flight       |
| Flight ends by               | DLGF3K        | Altimeter | Altimeter landing detection or Switch |
| Save CSV log                 | DLGF3K, MOTOR | on        | Write flights to `/LOGS`              |
| Sounds                       | DLGF3K, MOTOR | on        | Beep on state changes                 |
| Demo switch                  | DLGF3K, MOTOR | none      | Switch simulating a flight, see below |

UP and DOWN are the physical positions of the switch. The monochrome setup menu
names them the other way round (its UP is EdgeTX value +100 %, switch down), the
defaults of both variants are the same physical position.

MOTOR needs a 3-position switch: the middle position ends the flight, the
opposite one also resets the displayed values and the flight counter.

#### DLGTOUCH: launch by touch

The same as DLGF3K, but launch mode is armed by a gesture instead of a switch. Both
widgets can be installed side by side; use only one of them per model. The radio
passes touch to a widget only in **full screen** (long-press the widget and choose
full screen; long-press **[RTN]** to leave).

| Waiting for a swipe | Ready for the launch |
|---|---|
| <img src="docs/img/dlgtouch-stop-color.png" alt="DLGTOUCH before the swipe up on a color display" width="400"> | <img src="docs/img/dlgtouch-ready-color.png" alt="DLGTOUCH ready for the launch on a color display" width="400"> |

| Gesture    | Action                                                          |
|------------|-----------------------------------------------------------------|
| Swipe up   | Get ready for the launch (READY)                                |
| Swipe down | End and save the flight, or cancel READY                        |
| Tap        | Nothing, so an accidental touch does not end the flight         |

- With *Flight ends by: Altimeter* the flight also ends by itself after 3 s below 1 m
  (`landTime` in the script), so a short low pass does not end it. The 3 s are not
  counted in the flight time. If the altimeter has drifted and shows more than 1 m on
  the ground, end the flight with a swipe down.
- With *Manually* only a swipe down (or the switch) ends the flight.
- A launch switch may be set too, it then works as in DLGF3K. The default is none.

#### EDF: battery consumption

The main value is the consumed capacity in mAh, with a battery bar, the remaining
capacity and the estimated time to the reserve. The background turns orange at twice
the reserve and red at the reserve.

A LiPo or Li-ion battery must not be discharged to zero, so the bar and *Left* count only
the capacity that can be used, down to the reserve. With 4000 mAh and a reserve of 20 % it is
3200 mAh: `Left 100 %` is a full battery, `Left 0 %` means land. After that the screen shows how
much of the reserve has been used. Enter the capacity printed on the battery.

| In flight | Reserve reached |
|---|---|
| <img src="docs/img/edf-flight-color.png" alt="EDF in flight on a color display" width="400"> | <img src="docs/img/edf-reserve-color.png" alt="EDF at the reserve on a color display" width="400"> |

| Setting                | Default | Description                                               |
|------------------------|---------|-----------------------------------------------------------|
| Battery capacity (mAh) | 4000    | Capacity of the battery in use, see below for more batteries |
| Reserve (%)            | 20      | Part of the capacity that stays in the battery. Beep, vibration and red screen, repeated every 10 s in flight |
| Announce every (mAh)   | 500     | Speaks the consumption, 0 turns it off                    |
| mAh sensor             | none    | None: `Capa`, `EscC`, `RB1C`, `mAh` or `Cnsp` is found by name |
| Reset switch           | none    | Flip it down to start again from zero                     |
| Motor switch           | SC      | Measures the flight time and starts the log               |
| Motor on position      | UP      | Position that starts the flight                           |
| Save CSV log           | on      | `/LOGS/<ModelName>-EDF-YYYY-MM-DD.csv`, not shown by LOGVIEW |
| Sounds                 | on      | Beeps, speech and vibration                               |
| Demo switch            | none    | Simulates a flight that uses up the battery in about 75 s |

**Choice of the battery by touch:** open the widget in full screen (long press, *Full
screen*) before the flight. It offers three batteries:

<img src="docs/img/edf-battery-color.png" alt="EDF, choice of the battery on a color display" width="400">

- Tap the capacity of the battery you have just connected. The consumption starts again from zero.
- *+100* and *-100* above and below a battery change its capacity.
- *No change* closes the choice and keeps the consumption. A tap on the main screen opens it again.
- The choice is locked while the motor switch is on. The battery in use is shown as e.g. `Bat. 4000`.
- The batteries are kept for each model in `/WIDGETS/EDF/<model>.txt`. At first they are
  the capacity from the settings, a smaller and a larger one. Changing the capacity in the
  settings later changes the battery in use.

- Without a mAh sensor the consumption is calculated from the current sensor (`Curr`,
  `EscA`, `RB1A`). It is then less accurate and starts from zero after the radio restarts.
- The consumption keeps adding up over several flights on one battery. With a new battery
  it starts again when the sensor does; for a calculated or persistent sensor use the
  reset switch or reset the sensor in the radio.
- When the sensor or the link is lost, the last value stays on the screen with a warning.
- Compare the shown value with the charger after the first flights and correct the
  sensor ratio if they differ. Do not rely on the alarm before that.

#### Demo mode

Demo mode lets you try the widgets on the radio without a model. Choose a free
switch as *Demo switch* and flip it down; the title bar
shows `DEMO` and simulated values replace the sensors.

- **DLGF3K:** set the launch switch to the launch position. The glider starts 2 s
  later, climbs for 3 s to 45-60 m, releases from the hook (long beep) and glides for
  about 45 s. Return the launch switch after the release, the flight ends on landing.
  Repeat with the launch switch for another flight.
- **MOTOR:** the motor switch starts the climb and ends the flight as usual.
  **The motor switch still works, so keep the model unpowered or the propeller off.**
- Demo flights are logged to a separate `<ModelName>-DEMO-LogBook-...csv`, which the
  viewer lists too. Flipping the switch back ends the demo at once and restores the
  real flight number and results.
- Demo starts only when the switch is flipped, not when it is already down at power
  up, and it never interrupts a real flight in progress.

#### Installation (color radios)

1. Copy the `WIDGETS` and `SCRIPTS` folders from `edgetx/en/color/` to the root of the SD card and restart the radio.
2. Select the model and discover its telemetry sensors (Alt, RxBt, ...).
3. Add a main view screen, preferably with a single full-size zone, and choose the `DLGF3K`, `DLGTOUCH`, `MOTOR` or `EDF` widget. Use only one of them per model.
4. Long-press the widget and open its settings to choose the switch.
5. Optionally place `RESULT` in another zone or screen of the same model.
6. The logbook viewer is in the radio's **Tools** menu.

**Viewer control:** wheel or tap selects, **[ENT]** or tap opens, swipe scrolls a
page or steps through flights, **[RTN]** or a tap on the title bar goes back.

### Czech version / Česká verze

The `edgetx/cz/` folder holds the same scripts with Czech texts: `edgetx/cz/128x64/`,
`edgetx/cz/212x64/` and `edgetx/cz/color/`. Install them as described above, just copy
from `edgetx/cz/`. File names, stored settings and the CSV format are identical, so
either language can overwrite the other on the SD card. Use only one of them at a time.

- Monochrome radios show the texts without diacritics, their fonts do not contain them.
- The Czech monochrome setup names the physical switch position: NAHORU is lever up,
  DOLU lever down. The English one names them the other way round.
- When changing the code, edit both language versions.

**Česky:** zkopíruj složky z `edgetx/cz/128x64`, `edgetx/cz/212x64` nebo
`edgetx/cz/color` (podle displeje) do kořene SD karty. Přepnutí z anglické verze nastavení ani uložené lety nesmaže.

## Ethos

DLGF3K, RESULT, LOGVIEW and EDF for FrSky radios with Ethos. All of them have a color display
and the layout adapts to its size, so there is one variant in each language:

| Folder            | Language |
|-------------------|----------|
| `ethos/en/color/` | English  |
| `ethos/cz/color/` | Czech    |

The two differ only in the variable `language` in `DLGF3K/core.lua` and `EDF/edf.lua`. Stored settings and logs
are identical, so either language can overwrite the other. When changing the code, edit both.

Tested in the FrSky simulator (Ethos 26.2.1) of the X20 (800x480) and X18 (480x320),
**not yet on a real radio**. Older Ethos versions have not been tried.

| DLGF3K | LOGVIEW, one flight |
|---|---|
| <img src="docs/img/dlgf3k-ethos.png" alt="DLGF3K during the glide on Ethos" width="400"> | <img src="docs/img/logview-detail-ethos.png" alt="LOGVIEW, graph of one flight on Ethos" width="400"> |

| LOGVIEW, flights | EDF |
|---|---|
| <img src="docs/img/logview-flights-ethos.png" alt="LOGVIEW, flights of one file on Ethos" width="400"> | <img src="docs/img/edf-flight-ethos.png" alt="EDF in flight on Ethos" width="400"> |

### Installation (Ethos)

1. Copy the folder `DLGF3K` or `EDF`, or both, from `ethos/en/color/scripts` to `scripts` on the radio, so that e.g. `scripts/DLGF3K/main.lua` exists, and restart the radio.
2. Select the model and discover its telemetry sensors.
3. In *Configure screens* add a screen, preferably with a single full-size widget, and choose `DLGF3K` or `EDF`.
4. Tap the widget there to open its settings and choose the launch or motor switch.
5. Optionally place `DLG results` in another widget of the same model.
6. The viewer is in the *System* menu as *Flight viewer*.

### DLGF3K settings (Ethos)

| Setting         | Default   | Description                                                  |
|-----------------|-----------|--------------------------------------------------------------|
| Launch switch   | SC down   | Switch position that activates launch mode                   |
| Flight ends by  | Altimeter | Altimeter landing detection or Switch                        |
| Altitude sensor | none      | None: the FrSky vario or CRSF / ELRS altitude is found automatically |
| Save CSV log    | on        | Write flights to `/logs`, same format as EdgeTX              |
| Sounds          | on        | Beep on state changes                                        |
| Demo switch     | none      | Simulates a flight, see [Demo mode](#demo-mode)              |

- Flights are tracked and logged even when another screen is displayed.
- Several DLGF3K widgets of one model show the same flight and share the settings.
- When launch mode is activated the altitude sensor is reset to zero. If the sensor does
  not start from zero, turn on its auto offset in the radio.
- The viewer lists the newest flights first. Buttons under the graph step through flights,
  **[RTN]** goes one page back.

### EDF: battery consumption (Ethos)

Works like the [EdgeTX version](#edf-battery-consumption): large consumed mAh, a battery bar
and the capacity left to the reserve, the estimated time to the reserve, yellow at twice the reserve and red at the reserve.

| Reserve reached | Choice of the battery |
|---|---|
| <img src="docs/img/edf-reserve-ethos.png" alt="EDF at the reserve on Ethos" width="400"> | <img src="docs/img/edf-battery-ethos.png" alt="EDF, choice of the battery on Ethos" width="400"> |

| Setting               | Default  | Description                                                    |
|-----------------------|----------|----------------------------------------------------------------|
| Battery 1, 2, 3       | 3200, 4000, 5000 mAh | Capacities of your batteries                       |
| Battery in use        | 2        | Easier to choose by touch, see below                           |
| Reserve               | 20 %     | Part of the capacity that stays in the battery. Beep, vibration and red screen, repeated every 10 s in flight  |
| Announce every        | 500 mAh  | Speaks the consumption, 0 turns it off                         |
| mAh or current sensor | none     | None: found automatically. A chosen current sensor is used to calculate the consumption |
| Reset switch          | none     | Flip it to start again from zero                               |
| Motor switch          | SC down  | Switch position that starts the flight, returning it ends and logs it |
| Save CSV log          | on       | `/logs/<ModelName>-EDF-YYYY-M-D.csv`, not shown by LOGVIEW     |
| Sounds                | on       | Beeps, speech and vibration                                    |
| Demo switch           | none     | Simulates a flight that uses up the battery in about 75 s      |

**Choice of the battery by touch:** on a large widget tap anywhere before the flight and then
tap the battery you have just connected, the consumption starts again from zero. *+100* and
*-100* change the capacity, *No change* keeps everything. The choice is locked while the
motor switch is on. Smaller widgets do not react to touch, use the settings there.

- Sensors are found by their unit (mAh, A, V), the FrSky ESC, current sensor and redundancy
  bus first. Their names do not matter.
- Without a mAh sensor the consumption is calculated from the current. It is then less
  accurate and starts from zero after the radio restarts.
- A value older than 5 s counts as lost: the last consumption stays on the screen with a warning.
- Compare the shown value with the charger after the first flights. Do not rely on the alarm before that.

**Česky:** zkopíruj složku `DLGF3K` nebo `EDF`, případně obě, z `ethos/cz/color/scripts`
do složky `scripts` v rádiu a rádio restartuj. Prohlížeč letů je v menu *Systém*.

## CSV log format

DLGF3K and MOTOR write the same CSV format on EdgeTX and Ethos:

```
Date,TakeOff,Land,FlightNo,LaunchAltitude,MaxAltitude,MaxSpeed,Duration,Lap,AltGraph
```

| Column          | Description                                      |
|-----------------|--------------------------------------------------|
| Date            | Flight date (YYYY-MM-DD)                         |
| TakeOff         | Take-off time (HH:MM:SS)                         |
| Land            | Landing time (HH:MM:SS)                          |
| FlightNo        | Flight number within session                     |
| LaunchAltitude  | Altitude at launch/motor cutoff (m)              |
| MaxAltitude     | Maximum altitude reached (m)                     |
| MaxSpeed        | Maximum GPS speed (km/h), 0 if no GPS            |
| Duration        | Flight duration (s)                              |
| Lap             | Glide time after release (s), 0 for motor models |
| AltGraph        | Altitude samples separated by `_`                |

The number of `AltGraph` samples equals the graph width: 92 on 128x64, 128 on 212x64, 160 on color
displays and Ethos.

## Hardware

- **EdgeTX**, monochrome displays: **128x64** (e.g. FrSky Taranis Q X7, RadioMaster Zorro) and **212x64** (e.g. FrSky Taranis X9D+, X9E)
- **EdgeTX** 2.12 or newer, color displays: designed for the RadioMaster GX15 (480x320, supported since EdgeTX 2.12.3)
- **Ethos**, FrSky radios: designed for 800x480 and 480x320 displays
- Requires a barometric altitude sensor (e.g. FrSky FVAS-02)
- Optional: ELRS GPS module (e.g. RadioMaster ELRS GPS) for speed tracking in MOTOR script

## License

[MIT](LICENSE) — Copyright 2023 stanstembera
