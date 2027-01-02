# Changelog

## v4.0.2 - 2027-01-01

### Fixed

- RNG treated the Almogavar Bow as a bow and asked for arrows. It is a crossbow on
  Phoenix (Marksmanship) and fires bolts.
- `/lac fwd bow`, `xbow` and `gun` on RNG accept a best-first list and pick the one
  you can wear at your current level.

## v4.0.1 - 2027-01-01

### Fixed

- Job profiles loaded the NoBlink plugin at login even after you removed it from
  your startup script. ChharLAC no longer loads plugins by itself. To use NoBlink,
  put `/load noblink` in your startup script.
- NoBlink 3.2 can crash the game during a gear swap, so check which version you run.

## v4.0.0 - 2026-12-31

### Changed

- **Chat is quiet.** Addons print nothing on load, and job profiles only answer
  the commands you type. Many `/lac fwd` commands on PUP used to print nothing
  at all; they answer now.
- **ChharControl 2.0** saves the exact head, frame and attachment in every slot
  under any name, and equips it again from `/cc equip <name>` or its window. The
  old one read functions that do not exist, so every set was saved empty.
- **ChharTarget 2.0** uses a database made from the Phoenix server source: exact
  placeholder ids, pop chances and respawn timers, with timers for kills you see.
- **ChharBurst 2.0** shows the burst window and the best spell that still fits;
  `/chb cast` casts it. Casting by itself is off unless you turn it on.
- **ChharMaton** follows Phoenix burden rules, recognises Valoredge and Sharpshot
  frames, and is included in the repo with its libraries.
- All windows share one look, `addons/libs/chharui.lua`, taken from XIUI.
- PUP no longer loads and unloads addons on every job change. Load them from
  your startup script.

### Removed

- INSTALL-CHHARMATON.ps1 (DEPLOY-CHHARLAC.ps1 installs everything) and the old
  ChharTarget wiki scrapers.

## v3.15.0 - 2026-12-31

### Added

- ChharPUP window: the automaton's last action and its result, plus its last
  melee, ranged, magic and weaponskill damage. Critical hits, magic bursts
  and skillchain damage are gold, cures are green.

## v3.14.0 - 2026-12-31

### Changed

- **ChharPUP window** rebuilt to match XIUI. It reads your XIUI theme, font,
  colors and scale, and uses the XIUI window art and maneuver icons. Without
  XIUI it draws a plain classic blue window.
- It shows the three maneuvers with time left, the overload risk of one more
  maneuver per element, the next weaponskill and its Flame Holder bonus. At
  75% pet TP it says when to use Fire.

### Fixed

- Burden follows the Phoenix rules (35 on Activate, 14 to 20 per maneuver by
  stats, Dark 8 or 14, Heatsink) and is corrected by the overload chance the
  server sends. It used to add 15 twice per maneuver and never saw Pup.
  Dastanas, Heatsink or your active maneuvers.
- `/lac fwd hud off` turned the window on when it was already off.

## v3.13.2 - 2026-12-31

### Fixed

- `sets.Weapons`: when nothing in the list fits your level, the weapon you had
  before resting comes back instead of leaving the resting staff on.

## v3.13.1 - 2026-12-31

### Fixed

- PUP had no weapon list, so after a job change (the server takes all gear
  off) it stood there unarmed. `sets.Weapons` now picks the best hand-to-hand
  weapon and Animator for the current level.
- `sets.Weapons`: a level sync or cap starting or ending now picks weapons
  again, even if you had equipped one yourself.
- Getting pulled while resting during a level sync no longer leaves you with
  the resting staff.

## v3.13.0 - 2026-12-31

### Added

- PUP: each maneuver now wears gear for its own stat (Fire STR, Thunder DEX,
  Wind AGI and so on) plus Pup. Dastanas. Burden drops from 20 to as low as
  14 per maneuver when your stat is 4 or more above the automaton's.
- PUP: Pantin pieces that raise the automaton's attack, accuracy, haste and
  magic are in the pet sets and are worn once you own them.

## v3.12.0 - 2026-12-31

### Added

- **`sets.IdleMage`** (optional): layered over `sets.Idle` when the subjob
  is WHM, BLM, RDM, SMN, SCH or BLU. Lets a job idle in evasion or defense
  gear normally and in MP gear with a mage subjob.

## v3.11.0 - 2026-12-31

### Added

- **`Core.songSet`**: for every song, the best instrument you own with a
  bonus for that song, plus singing and instrument skill gear. Without a
  bonus instrument it uses the type you have more skill in.
- BRD uses Chanter's Staff or Monster Signa for songs when that costs no
  TP, and gets the old weapon back afterwards.

### Fixed

- BRD: Magic Finale used a horn instead of Military Harp (Finale +2), and
  the instrument was picked by song type instead of by song bonus.
- A borrowed weapon no longer waits forever when the old one is gone.

## v3.10.0 - 2026-12-31

### Added

- **Three-step casting on every job.** Fast Cast gear before the cast,
  spell interruption gear while casting, then the potency gear from
  `sets.Midcast` just before the spell finishes. Songs skip the middle
  step because they cannot be interrupted. `/lac fwd autosird off` turns
  the middle step off.
- **Snapshot and Rapid Shot gear** before every ranged attack.
- Mages use an interruption wand while casting when out of combat with
  under 300 TP, and get their own weapon back afterwards.

### Removed

- The old `Core.MIDCAST_SIRD` template. None of its pieces reduce spell
  interruption on Phoenix.

## v3.9.0 - 2026-12-31

### Added

- **Resting gear on every job.** Any "HP/MP recovered while healing" piece
  you own goes on when you rest, MP first when you are missing MP. The
  lists come from the Phoenix item tables.
- **Resting staff.** With under 300 TP, a recovery weapon (Dark Staff,
  Gelong Staff, Pilgrim's Wand and others) is used while resting, and your
  own weapons come back when you stand up or start fighting.

### Removed

- The old `Core.REST_MP` and `Core.REST_HP` templates, which listed pieces
  with no resting bonus.

## v3.8.0 - 2026-12-31

### Added

- **`sets.Weapons`** (optional): best Main, Sub and Range for the current
  level, so level sync is covered. Never changes during a fight, and Sub
  needs Dual Wield. Equip a weapon yourself and yours stays until
  `/lac fwd weapons`.
- **Shooting stance.** Ranged gear stays on for 20 seconds after a shot
  instead of swapping back to idle between shots.

## v3.7.0 - 2026-12-31

### Added

- **Fishing gear** goes on by itself while a fishing rod is equipped
  (Angler's, Fisherman's, Waders, Fisher's Torque).
- **Chocobo rental gear** (Rider's, Chocobo, Orange Race Silks) goes on
  when you target a stable keeper. Riding time only counts at the moment
  you rent, not while riding.

## v3.6.0 - 2026-12-31

### Added

- **`/lac fwd ammo <word>`** on every job: `acid`, `bloody`, `sleep`,
  `holy`, `venom` and so on. No word cycles what you carry, `off` stops.
  The ammo stays on until changed, chat shows how many are left, and only
  ammo that fits the equipped weapon is offered (the wrong kind would
  unequip the weapon and reset TP).
- **Bow and gun weaponskill sets**: `sets.WS["RANGED+AGI"]` and similar,
  using ranged accuracy instead of melee accuracy.
- Holy and Bloody Bolts wear the matching obi on their day or weather.

### Changed

- RNG `/lac fwd ammo` now cycles the ammo you carry instead of modes.

### Fixed

- Day and weather were never detected, so elemental obis never equipped.

## v3.5.0 - 2026-12-31

### Added

- **Weaponskill sets by stat bonus.** `sets.WS["STR"]`, `sets.WS["STR+DEX"]`
  and so on are layered over `sets.WS.Default` for every weaponskill with
  that bonus. The stat table is generated from the Phoenix weaponskill
  scripts and replaces the hand-written one.

### Fixed

- Weaponskills aliased to `sets.WS.Default` no longer hide the stat set.
- WHM, BLM, SCH and SMN looked up weaponskills without a name.

## v3.4.1 - 2026-12-30

### Fixed

- Sets now follow your synced or capped level instead of your real one.
  Phoenix lets you wear gear above a level sync or battlefield cap, but
  cuts its stats to almost nothing, so gear at or below the cap is used.

## v3.4.0 - 2026-12-30

### Added

- **Manual swaps are held.** Equip something yourself (menu, `/equip` or an
  in-game equip set) and that slot is left alone until you start moving or
  finish using the item. Lets warp and dispense gear charge up. Chat shows
  what is being held.

## v3.3.0 - 2026-12-30

### Added

- **Sets skip gear you cannot wear.** Pieces you do not own, or that are
  too high level or for another job, no longer block a piece you do have.
- **Best-first lists.** A slot can be a list, and the first piece you can
  wear is used: `Head = { "Optical Hat", "Empress Hairpin" }`. Sets now
  keep working as you level or change caps.
- `sets.Midshot` is honored on jobs without their own ranged handler.

### Fixed

- PUP: maneuvers wear Pup. Dastanas (maneuver bonus, overload threshold)
  and Repair wears Pup. Babouches (Repair bonus) with oil equipped.
- PUP: idle gear stays on under pet sets while only the automaton fights.

## v3.2.0 - 2026-12-30

### Added

- **Automatic movement gear.** While moving out of combat, each job wears
  the best speed piece found in your bags, using the conditions from the
  Phoenix item tables (night, earth weather, Assault, below level 31).
- **City movement.** The Kingdom, Republic and Federation Aketons go on in
  their own nation's cities. `sets.MovementTown` adds extra pieces there.
- **`sets.Costume`**, worn while a costume is active.
- **`/lac fwd mygear`** saves a list of every equippable item you own to
  `config/addons/luashitacast/my_gear.tsv`.

### Fixed

- Combat sets now equip. The engine never called `HandleEngaged`, so jobs
  stayed in idle gear while fighting.
- Main, Sub and Range are dropped from TP and weaponskill sets, because
  changing them resets TP.
- PUP keeps pet spell and pet weaponskill gear while you are engaged.
- Rutter Sabatons removed as movement gear. They have no movement speed on
  Phoenix.

## v3.1.0 - 2026-12-30

### Added

- **Sneak boots** on every job. Dream Boots +1 go on while Sneak lands:
  your own Sneak spell, Silent Oil, Spectral Jig, or Sneak cast on you by
  another player. They come off afterwards so movement feet stay on.
- **Mount set** on every job. Fill in `sets.Mount` in the job file.
- **Ranged gear** on every job. Jobs without their own `sets.Midshot` now
  wear the best ranged accuracy pieces found in their bags for the shot.
- **Ammo stat swap**. INT rings and earring for Acid, Sleep, Blind, Venom
  and Bloody Bolts, Demon Arrow, and Water, Earth and Wind Arrows. MND for
  Holy Bolts. Override with `sets.AmmoINT` / `sets.AmmoMND`.
- **`/lac fwd claim`**: one press, one throw at the current target. Uses
  the first throwable you own that the job can equip (Pebble, Dart, Smart
  Grenade, Chakram and others). Add an item name to force one.

### Fixed

- PUP: Puppetry Tobe was assigned to the Head slot, and Puppetry gear used
  names the client does not recognize. Both are corrected (`Pup. Tobe`).
- `lac_core.lua` no longer depends on `table.unpack` being present.

## v3.0.0 - 2026-12-01

Major release: ChharLAC becomes a **standalone fork** of LuAshitacast
rather than a profile set that sits on top of it.  Thorny's original
engine (MIT) is preserved under `addons/chharlac/` with full credit.

### Added

- **Fork of LuAshitacast 2.14** as `addons/chharlac/`.  Chat header
  rebranded `[ChharLAC]`.  Command prefixes: `/chharlac`, `/clac`,
  plus the original `/lac` and `/luashitacast` for muscle memory.
- **`DEPLOY-CHHARLAC.ps1`** — one-command installer for public users.
- **Mote-style resolvers** in `lac_core.lua`:
  - `Core.resolvePrecast` with FastCast + skill + per-spell layering
  - `Core.resolveMidcast` with element-obi + CastingMode auto-overlay
  - `Core.resolveIdle(sets, restMode)` — single call covers Idle,
    Movement, Defense, and Resting layers (one EquipSet per frame)
  - `Core.resolveWS` with auto per-stat gear from `Core._WS_DSTAT`
- **Stat templates** anchored to Phoenix magic.lua / weaponskills.lua:
  - `STAT_MND`, `STAT_INT`, `STAT_CHR` for midcast
  - `WS_STR`, `WS_DEX`, `WS_VIT`, `WS_AGI` for weaponskills
  - `REST_MP`, `REST_HP` for /heal
  - `MIDCAST_SIRD` (Mekira-oi + Dark Ring + FC stack)
- **Element overlay**: Karin/Hyorin/Furin/Dorin/Rairin/Suirin/Korin/
  Anrin Obi auto-swap on day OR weather match.  Covers nukes, cures
  (Light-inferred), hybrid-magic WSes (Blade: Hi/Chi, Tachi: Kagero
  etc., Wildfire, Leaden Salute).
- **Auto-SIRD**: layers SIRD gear when player is Engaged OR HPP<95%.
  Toggle: `/chharlac fwd autosird`.
- **Auto-ranged** (`/chharlac fwd rng toggle`):
  - Handles bows + arrows, guns + bullets, crossbows + bolts
  - Returning throws (Boomerang / Discus / Angelstone)
  - Consumable throws (Shuriken / Pebble / Chakram stacks)
  - Pole Grip filter (StackSize ≤ 1 = not ammo)
  - Name-match for Ammo-slot contents (Fire Bomblet won't be
    mistaken for bow ammo)
  - Auto-equip compatible ammo on toggle
  - Refresh from wardrobes when active stack depletes
  - Silent toggle; `/chharlac fwd rng status` for debug
- **Hidden trainer** (`/chharlac fwd train toggle`) for WHM/BLM/BLU/
  RDM/SCH/SMN/NIN/BRD:
  - Cycles each job's skillable spells (Cure, Protect, Dia, Stone,
    nukes, Utsusemi: Ichi, Carbuncle summon/release, songs)
  - `Core.handleRestCycle` sits at <20% MP, stands at full
  - `Core.nextLearnedSpell` skips unlearned tiers silently
  - `Core.hasItem` gate for NIN tool check (Shihei)
  - SCH Grimoire-aware rotation (Light Arts vs Dark Arts routing)
- **NoBlink plugin auto-load** via `Core.ensurePlugin` on profile load
- **CONTRIBUTING.md** with PR etiquette and gear-accuracy guidelines

### Changed

- `Core.resolveIdle` collapses Idle + IdleMode + Defense + Movement
  + Resting into a single merged EquipSet call per frame.
- Per-WS overlays replaced bulk `= sets.WS.Default` across WAR/NIN/
  MNK/THF (plus auto per-stat for the other 16 jobs via Core).
- Per-job midcast rewritten to layer `Core.STAT_MND/INT/CHR` with
  per-spell polish instead of ad-hoc hand-rolled sets.
- All 20 jobs now route `HandleCommand` through `Core.handleCommand`
  so `/chharlac fwd` commands reach the shared handlers.
- `Core.hasValidMobTarget` reads `target.Index` + entity-manager HP%
  (previous `.HPPercent` field was invented and always nil).
- `Core.hasSpell` uses the 2-arg `GetSpellByName(name, 0)` form and
  checks `HasSpellData()` first per Ashita API rules.
- Resting gear replaces ad-hoc Nashira with proper era-75 pieces
  (Errant / Serket / Penitent / Rostrum for MP; Beetle+1 / Jelly /
  Bounding for HP).

### Fixed

- **`_slotItem` packed-index decode** — Ashita's `equipmententry_t.Index`
  is `(container << 8) | slot`.  Prior code treated `.Slot` as the
  container and returned nil for every equipped slot.  Verified
  against checkmate/core/player.lua.
- **NIN `Sub="Bloody Bolts"`** was invalid (bolts aren't a sub-weapon);
  removed.
- **Ammo clobber during auto-ranged**: `Core.resolveIdle` force-
  overlays captured ammo while `rangeShoot` is on, so sets.Idle's
  melee proc ammo (Fire Bomblet on NIN) can't stomp arrows every
  HandleDefault tick.
- **Fake item names** removed: Minuet Earring, Strendu Ring (both
  didn't exist in era).
- **"Forager's Mantle" slot bug**: was in Body slot (6 places in
  PUP.lua), should be Back.  LAC silently skipped all six overlays
  — biggest in-game Pet: ATT recovery in the audit.
- **NIN tools silence**: Utsusemi: Ichi stops gracefully when Shihei
  runs out instead of pulsing "no proper tools" errors.
- Trainer no longer self-casts enfeebles/nukes on `<me>` (Dia, Stone,
  etc.) — target-gated correctly.

### Reorganised

- Moved `lac_core.lua` to a true behaviour layer (2000+ lines of
  helpers, templates, resolvers, state machine)
- Deploy script mirrors profiles into new chharlac config dir and
  rewrites path refs

## v1.0.0 - 2026-09-28

Initial public release.

### Added
- Shared `subjob_features.lua` library covering all 17 usable subjobs:
  /WAR /MNK /WHM /BLM /RDM /THF /PLD /DRK /BRD /RNG /NIN /DRG /SAM /BLU /COR /DNC /SCH
- 22 job profiles with era-progressive gear (RSE → HQ crafted → mission → salvage/nyzul/limbus for ToAU jobs, WoTG relic for SCH/DNC).
- `_TEMPLATE.lua` canonical starter for future jobs.
- `SETUP.ps1` one-time character rename + path rewrite.
- Docs: `README.md`, `docs/COMMANDS.md`, `docs/ARCHITECTURE.md`, `docs/SUBJOB-FEATURES.md`.

### Design decisions
- All auto-features default OFF for private-server TOS compliance.
- Event-driven where possible (Shield Bash on mob-cast, Third Eye on aggro, Utsusemi shadow refresh, DRG hate-shed).
- Threshold-gated where useful (Waltz at HP threshold, Aspir at MP threshold, Souleater above HP floor).
- Subjob automation drives from `HandleDefault`/`HandleEngaged` — no external `ashita.timer` dependency.
- Internal per-feature throttle prevents queue spam.

### Known limitations
- Recast/spell/buff IDs are retail-stable defaults; private servers may reassign. Override in `subjob_features.lua` if needed.
- Item names assume Horizon XI / Phoenix XI item DB; some pieces may be renamed on your server.
