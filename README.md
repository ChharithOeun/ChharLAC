# ChharLAC

```
     ────────────────────────────────────────────────
                     C H H A R L A C
     ────────────────────────────────────────────────
     A Mote-style gear-swap engine for FFXI private
     servers.  Fork of LuAshitacast by Thorny, with
     Mirdain/Selendrils-grade automation on top.
     ────────────────────────────────────────────────
```

[![License: MIT](https://img.shields.io/badge/License-MIT-cyan.svg?style=for-the-badge)](LICENSE)
[![Based on: LuAshitacast](https://img.shields.io/badge/based%20on-LuAshitacast%202.14-999?style=for-the-badge)](https://github.com/ThornyFFXI/LuAshitacast)
[![Ashita v4](https://img.shields.io/badge/Ashita-v4-blue?style=for-the-badge)](https://www.ashitaxi.com/)
[![Server: Phoenix](https://img.shields.io/badge/Phoenix%20XI-supported-ff5f87?style=for-the-badge)](https://www.phoenixxi.com)
[![Server: Horizon](https://img.shields.io/badge/Horizon%20XI-supported-ff6b35?style=for-the-badge)](https://horizonxi.com)
[![Jobs: 20](https://img.shields.io/badge/jobs-20%20profiles-00ffff?style=for-the-badge)]()

**One addon.  Twenty jobs.  Zero macros to learn.**

ChharLAC is a fork of Thorny's LuAshitacast that adds a Mote-style state
machine, auto-ranged, auto-skillup trainers, SIRD mode, element-matched
obi overlays, and era-75 gear templates for every job on top of the stock
LAC engine.  You equip a weapon, cast a spell, use /heal, pull with /ra —
the right gear snaps in at every phase.  No macros to memorise beyond the
spell itself.

---

## What makes it different

| Feature | What it does |
|---|---|
| **Mote-style resolver** | `Core.resolveIdle / resolveTP / resolvePrecast / resolveMidcast / resolveWS` — one layered call per frame, zero blink with NoBlink |
| **Per-stat midcast templates** | `STAT_MND` for cures, `STAT_INT` for nukes, `STAT_CHR` for songs — jobs just `Core.layer` them in |
| **Per-WS stat routing** | 90+ era-75 WSes mapped to dominant stat; auto-layers `WS_STR/DEX/VIT/AGI/INT/MND/CHR` with per-WS overrides |
| **Resting gear templates** | `REST_MP` (Errant / Melody / Serket / Penitent / Rostrum) for mages, `REST_HP` (Beetle / Jelly / Bounding) for melee — auto-applied on `/heal` |
| **Auto-SIRD** | SIRD gear overlays automatically when Engaged or HP < 95%.  `/chharlac mode casting SIRD` for explicit lock |
| **Element obi auto-overlay** | Karin/Hyorin/etc swap into Waist when day OR weather matches your spell/WS element |
| **Hidden skillup trainer** | `/chharlac fwd train toggle` — WHM/BLM/BLU/RDM/SCH/SMN/NIN/BRD cycle their skillable spells, rest when MP low, stand when full |
| **Auto-ranged** | `/chharlac fwd rng toggle` — spams `/ra` every 5s, auto-equips arrows/bullets, handles boomerangs, shuriken stacks, and refresh |
| **NoBlink auto-load** | Every profile OnLoad pulls in NoBlink.dll if available — character stays visible across swaps |
| **Collapsed HandleDefault** | One `gFunc.EquipSet` per frame covers Idle + Movement + Resting layers |

---

## Install (3 minutes)

### 1. Prerequisites

- **Ashita v4** — [ashitaxi.com](https://www.ashitaxi.com/)
- **FFXI on a private server** — Phoenix XI, Horizon XI, or any LandSandBoat fork
- **PowerShell 5+** (Windows built-in)
- **NoBlink.dll** (optional but highly recommended) — [chrisalleng/NoBlink](https://github.com/chrisalleng/NoBlink)

### 2. Clone the repo

```powershell
cd "$env:USERPROFILE\Documents"
git clone https://github.com/ChharithOeun/ChharLAC.git
cd ChharLAC
```

### 3. Deploy

```powershell
.\DEPLOY-CHHARLAC.ps1 -AshitaRoot "C:\Path\To\Ashita"
```

The script copies the engine to `Ashita\addons\chharlac\` and mirrors the
`_template` profile set to `Ashita\config\addons\chharlac\_template\`.

### 4. Make your character folder

In `Ashita\config\addons\chharlac\`, copy `_template` to `<YourCharacterName>_<YourServerId>`:

```powershell
$dst = "C:\Path\To\Ashita\config\addons\chharlac\YourName_12345"
Copy-Item -Recurse "C:\Path\To\Ashita\config\addons\chharlac\_template" $dst
```

### 5. Load in-game

```
/addon load chharlac
```

Change jobs — profile loads automatically.  Try:

```
/chharlac fwd rng toggle
/chharlac fwd train toggle
/chharlac mode offense Acc
```

---

## Macro cheat-sheet

Put these in your macro bar — all are silent on toggle:

```
/chharlac fwd rng toggle          <- auto /ra spam + ammo refresh
/chharlac fwd train toggle        <- hidden skillup loop (mages)
/chharlac fwd autosird toggle     <- auto-SIRD during combat
/chharlac mode offense            <- cycle Acc/Att/Normal/MaxAcc
/chharlac mode defense PDT        <- explicit PDT lock
/chharlac mode casting SIRD       <- explicit SIRD lock
/chharlac mode casting Normal     <- back to normal
```

Need to know state?

```
/chharlac fwd rng status          <- live Range/Ammo contents
/chharlac fwd train status        <- trainer state
/chharlac mode                    <- all current modes
```

Prefer the short form?  `/clac` is an alias for `/chharlac`.  The original
`/lac` and `/luashitacast` prefixes also still work for muscle-memory.

---

## Customise your gear

Each job profile is a Lua file in `config\addons\chharlac\<YourFolder>\<JOB>.lua`.
The sets inside use era-75 gear names as defaults — LAC silently skips
anything you don't own, so the profile works at every level.

Typical edits:

- **Swap in gear you own**: edit `sets.Idle`, `sets.TP`, etc.  Any slot you
  leave as-is stays with the template default.
- **Add a custom WS overlay**: `sets.WS["My Signature WS"] = { ... }`.  This
  layers on top of the auto-selected stat template.
- **Override SIRD gear**: `sets.Midcast.SIRD = { ... }`.  Wins over
  `Core.MIDCAST_SIRD`.
- **Change your Range weapon default**: on BRD, `/chharlac fwd range Animator`
  sets the instrument for session.

See [MIGRATION.md](MIGRATION.md) for a full walkthrough of the Core API.

---

## Architecture

```
   ┌──────────────────────────────────────────────────┐
   │  Ashita v4                                        │
   │  ├── addons/chharlac/        ← engine (forked)    │
   │  │   ├── chharlac.lua                             │
   │  │   ├── commandhandlers.lua                      │
   │  │   ├── equip.lua, state.lua, func.lua, ...      │
   │  │                                                │
   │  ├── config/addons/chharlac/                      │
   │  │   ├── _template/           ← shared gear defs  │
   │  │   │   ├── lac_core.lua     ← our automation    │
   │  │   │   ├── subjob_features.lua                  │
   │  │   │   ├── WHM.lua, BLM.lua, ... (20 jobs)      │
   │  │   │   └── era_gear.lua                         │
   │  │   │                                            │
   │  │   └── YourChar_12345/      ← per-char override │
   │  │       └── WHM.lua (or empty = uses template)   │
   │  │                                                │
   │  └── plugins/                                     │
   │      └── NoBlink.dll           ← auto-loaded      │
   └──────────────────────────────────────────────────┘
```

Each job profile is ~100-300 lines of gear sets.  The 2000-line Core
module handles every behaviour — jobs just declare `sets.X` and call
`Core.resolveX(sets)`.

---

## Supported jobs

All 20 non-master jobs, era-75 capped:

| Role | Jobs |
|---|---|
| Tank | PLD, NIN |
| Melee DD | WAR, MNK, SAM, THF, DRG, DNC, DRK, BLU |
| Ranged DD | RNG, COR |
| Caster | WHM, BLM, RDM, SCH, SMN, BRD |
| Pet | BST, PUP |

Each profile has: Idle / TP / Precast / Midcast / WS / JA sets, plus
Movement overlay, Defense modes (PDT/MDT), Resting (MP/HP), and SIRD.

---

## Credits + license

**ChharLAC is a fork of LuAshitacast by Thorny** — the engine, event loop,
and `gFunc`/`gData` API are entirely Thorny's work.  This fork adds a
behaviour layer (lac_core.lua, trainers, auto-ranged, SIRD, templates)
on top.

Upstream: [ThornyFFXI/LuAshitacast](https://github.com/ThornyFFXI/LuAshitacast)

Both the upstream engine and the fork modifications are **MIT-licensed**.
See [LICENSE](addons/chharlac/LICENSE).

Also depends on (optional but recommended):
- [NoBlink](https://github.com/chrisalleng/NoBlink) by chrisalleng — anti-flicker across swaps
- [Phoenix XI](https://github.com/PhoenixXIFFXI/Phoenix) / [LandSandBoat](https://github.com/LandSandBoat/server) server source for stat/WS/magic formulas

---

## Contributing

PRs welcome, especially for:

- Gear overrides for era items I don't own
- Additional server compatibility (CatsEyeXI, HorizonXI tunings)
- Translations of the chat status strings

See [CONTRIBUTING.md](CONTRIBUTING.md).

Bug reports: open an issue on
[github.com/ChharithOeun/ChharLAC/issues](https://github.com/ChharithOeun/ChharLAC/issues).

---

## Changelog highlights

**v3.0.0** (2026-12)
- Forked LuAshitacast 2.14 → ChharLAC with `/chharlac` command prefix
- Per-stat midcast + per-WS stat routing templates (era-75)
- Resting gear + SIRD + auto-SIRD on combat state
- Element-matched obi auto-overlay (Phoenix magic.lua anchored)
- Auto-ranged with ammo refresh covering bows/guns/throwing/boomerangs
- Hidden skillup trainer across 8 mage jobs
- NoBlink auto-load on profile load

Full changelog: [CHANGELOG.md](CHANGELOG.md).
