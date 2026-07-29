# edgetx-scripts

EdgeTX/OpenTX telemetry scripts for flight tracking on monochrome LCD radios.

Two variants are provided, identical in logic and differing only in screen layout:

| Folder    | Resolution | Example radios                                     |
|-----------|------------|----------------------------------------------------|
| `128x64/` | 128x64 px  | FrSky Taranis Q X7 / X9 Lite, RadioMaster Zorro    |
| `212x64/` | 212x64 px  | FrSky Taranis X9D / X9D+ / X9D+ SE / X9E           |

The 212x64 variant uses the extra width for a wider altitude graph (128 px of
samples instead of 92) and a dedicated info panel on the right, so values no
longer overlap the graph.

## Scripts

### DLGF3K.LUA — DLG Flight Telemetry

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

**Display layout (212x64):**

```
 |                            | Flt  #Flight
 |                            | Alt  Alt[m]
 |         graph              | LnA  LaunchAlt[m]
 |                            | Lap  Lap[s]
 | Dur:Duration max:Speed     | RxB  RxB[V]
```

**Log files:** `/LOGS/<ModelName>-LogBook-YYYY-MM-DD.csv`

---

### MOTOR.LUA — Motor Model Telemetry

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

**Display layout (128x64):**

```
 Alt[m]          #Flight
 Duration[s]     Bat[V]
 Speed[km/h]
 max:Speed       RxB[V]
 ModelName
```

**Display layout (212x64):**

```
 |                            | Flt  #Flight
 |                            | Alt  Alt[m]
 |         graph              | Dur  Duration[s]
 |                            | Spd  Speed[km/h]
 | ModelName B:Bat mx:Speed   | RxB  RxB[V]
```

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

---

### CSV Log Format

Both scripts write the same CSV format for unified import:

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

The number of `AltGraph` samples equals the graph width: 92 on 128x64, 128 on 212x64.

---

### RESULT.LUA — Flight Results

Companion telemetry page that displays lap times of the recorded flights. Reads data from the `logBook` populated by DLGF3K.

- **128x64:** 5 flights in a single column
- **212x64:** 10 flights in two numbered columns

## Installation

1. Copy desired scripts from the folder matching your radio (`128x64/SCRIPTS/TELEMETRY/` or `212x64/SCRIPTS/TELEMETRY/`) to `SCRIPTS/TELEMETRY/` on your radio's SD card.
2. In EdgeTX, go to **Model Setup → Telemetry → Screens** and add the script as a telemetry screen.
3. Optionally add `RESULT` as a second telemetry screen (for DLGF3K).
4. Long-press **[ENT]** on the telemetry screen to configure the switch.

## Hardware

- Designed for monochrome LCD radios: **128x64** (e.g. FrSky Taranis Q X7, RadioMaster Zorro) and **212x64** (e.g. FrSky Taranis X9D+, X9E)
- Requires a barometric altitude sensor (e.g. FrSky FVAS-02)
- Optional: ELRS GPS module (e.g. RadioMaster ELRS GPS) for speed tracking in MOTOR script

## License

[MIT](LICENSE) — Copyright 2023 stanstembera
