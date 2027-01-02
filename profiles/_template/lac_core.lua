-- lac_core.lua -- shared Mote-style engine for ChharLAC profiles.
--
-- Design goals:
--   * Mote-equivalence: state machine for Offense/Defense/Idle/WS/Hybrid/Casting/Pet
--     modes, with cycle commands and automatic set resolution.
--   * Fast Cast as a first-class concept: sets.Precast.FastCast is the base
--     for every spell; per-spell overlays via sets.Precast[spellName] win.
--   * SIRD (Spell Interruption Rate Down) auto-overlay when damaged mid-cast.
--   * Pet-ability dispatch so pet jobs (PUP/BST/SMN) can swap gear when the
--     pet uses a specific action.
--   * Server guardrail: Phoenix/Horizon run full auto; Aurora/retail silently
--     drop every /ma and /ja we would otherwise queue. One switch.
--
-- Non-goals:
--   * Replacing subjob_features.lua. This file is additive. Existing jobs that
--     use subjob_features keep working untouched. Jobs opt in to Core when the
--     user migrates them -- see MIGRATION.md.
--   * Any gear data. Core is behavior; sets live in <JOB>.lua.
--
-- Load pattern (in <JOB>.lua):
--     local Core = dofile(AshitaCore:GetInstallPath()
--         .. 'config/addons/luashitacast/_template/lac_core.lua');

local Core = {};
local unpack = table.unpack or unpack;   -- works on every LuaJIT build

-- ---------------------------------------------------------------------------
-- Server config
-- ---------------------------------------------------------------------------
-- Deploy script bakes this via a sed replacement based on --Server flag.
Core.server = 'phoenix';
Core.automationAllowed = (Core.server ~= 'aurora' and Core.server ~= 'retail');

-- ---------------------------------------------------------------------------
-- State machine (Mote-style)
-- ---------------------------------------------------------------------------
Core.state = {
    OffenseMode     = 'Normal',   -- Normal / Acc / Att / MaxAcc
    DefenseMode     = 'None',     -- None / PDT / MDT
    IdleMode        = 'Field',    -- Field / Town / DT / Refresh
    WeaponskillMode = 'Normal',   -- Normal / Acc / Mod
    HybridMode      = 'Normal',   -- Normal / PDT / Reraise
    CastingMode     = 'Normal',   -- Normal / Resistant / MB
    PetMode         = 'Normal',   -- Normal / Acc / Att / MDT (pet jobs)
};

-- What each mode can cycle through. Jobs can override by assigning
-- Core.modeCycles.OffenseMode = { ... } in OnLoad.
Core.modeCycles = {
    OffenseMode     = { 'Normal','Acc','Att','MaxAcc' },
    DefenseMode     = { 'None','PDT','MDT' },
    IdleMode        = { 'Field','Town','DT','Refresh' },
    WeaponskillMode = { 'Normal','Acc','Mod' },
    HybridMode      = { 'Normal','PDT','Reraise' },
    CastingMode     = { 'Normal','Resistant','MB','SIRD' },
    PetMode         = { 'Normal','Acc','Att','MDT' },
};

local function cap1(s) return s:sub(1,1):upper() .. s:sub(2):lower(); end

-- Cycle to next value: /lac mode offense
-- Explicit set:        /lac mode offense Acc
function Core.cycleMode(modeName, explicit)
    modeName = cap1(modeName) .. 'Mode';
    if (Core.state[modeName] == nil) then
        Core.echo('unknown mode: '..modeName); return;
    end
    if (explicit) then
        -- validate against cycle list (case-insensitive)
        local ok = nil;
        for _,v in ipairs(Core.modeCycles[modeName]) do
            if (v:lower() == explicit:lower()) then ok = v; break; end
        end
        if (not ok) then
            Core.echo('bad value for '..modeName..': '..explicit); return;
        end
        Core.state[modeName] = ok;
    else
        local cycle = Core.modeCycles[modeName];
        local cur = Core.state[modeName];
        local nextIdx = 1;
        for i,v in ipairs(cycle) do
            if (v == cur) then nextIdx = (i % #cycle) + 1; break; end
        end
        Core.state[modeName] = cycle[nextIdx];
    end
    Core.echo(modeName..' -> '..Core.state[modeName]);
end

function Core.printModes()
    Core.echo('---- current modes ----');
    for k,v in pairs(Core.state) do Core.echo('  '..k..' = '..v); end
end

-- ---------------------------------------------------------------------------
-- Set helpers
-- ---------------------------------------------------------------------------
-- Shallow merge: `over` keys win. Returns a NEW table.
function Core.mergeSets(base, over)
    local out = {};
    if (base) then for k,v in pairs(base) do out[k] = v; end end
    if (over) then for k,v in pairs(over) do out[k] = v; end end
    return out;
end

-- Fold several sets left-to-right (later wins). Nil entries skipped.
function Core.layer(...)
    local out = {};
    for _,s in ipairs({...}) do
        if (type(s) == 'table') then
            for k,v in pairs(s) do out[k] = v; end
        end
    end
    return out;
end

-- ---------------------------------------------------------------------------
-- Fast Cast / Precast resolver
-- ---------------------------------------------------------------------------
-- sets.Precast.FastCast is the base. Per-spell overlays via
-- sets.Precast[spell.Name] win on top. Jobs can also define
-- sets.Precast[spell.Skill] for skill-wide overlays (e.g., 'Enfeebling Magic').
function Core.resolvePrecast(sets, spell)
    if (not sets.Precast) then return {}; end
    local layers = { sets.Precast.FastCast };
    if (spell and spell.Skill and sets.Precast[spell.Skill]) then
        table.insert(layers, sets.Precast[spell.Skill]);
    end
    if (spell and spell.Name and sets.Precast[spell.Name]) then
        table.insert(layers, sets.Precast[spell.Name]);
    end
    return Core.layerWorn(unpack(layers));
end

-- Midcast resolver with SIRD and CastingMode overlays.
-- sets.Midcast base, then sets.Midcast[spell.Skill], then sets.Midcast[spell.Name],
-- then CastingMode overlay (e.g., sets.Midcast.MB when CastingMode='MB').
function Core.resolveMidcast(sets, spell)
    if (not sets.Midcast) then return {}; end
    local layers = {};
    if (sets.Midcast.Default)                     then table.insert(layers, sets.Midcast.Default); end
    if (spell and sets.Midcast[spell.Skill])      then table.insert(layers, sets.Midcast[spell.Skill]); end
    if (spell and sets.Midcast[spell.Name])       then table.insert(layers, sets.Midcast[spell.Name]); end

    local mode = Core.state.CastingMode;
    if (mode ~= 'Normal') then
        local modeOverlay = sets.Midcast[mode];
        if (modeOverlay) then table.insert(layers, modeOverlay); end
    end
    return Core.layerWorn(unpack(layers));
end

-- ---------------------------------------------------------------------------
-- Interruption gear while casting (see INTERRUPT_GEAR).  On by default,
-- toggle with /lac fwd autosird on|off.
-- ---------------------------------------------------------------------------
Core.autoSird = true;

-- ---------------------------------------------------------------------------
-- Idle resolver
-- ---------------------------------------------------------------------------
-- Layers:
--   sets.Idle (base)
--   sets.IdleMage             -- when the subjob is a mage
--   sets.Idle[IdleMode]       -- e.g., sets.Idle.Field, sets.Idle.Town, sets.Idle.DT
--   sets.Defense[DefenseMode] -- when DefenseMode != None
--   sets.Movement             -- when player is moving
-- Subjobs that make MP gear worth wearing while idle.
local MAGE_SUBJOBS = { WHM = true, BLM = true, RDM = true, SMN = true, SCH = true, BLU = true };

function Core.resolveIdle(sets, restMode)
    local layers = { sets.Idle };
    if (sets.IdleMage and MAGE_SUBJOBS[gData.GetPlayer().SubJob]) then
        table.insert(layers, sets.IdleMage);
    end
    if (sets.Idle and sets.Idle[Core.state.IdleMode]) then
        table.insert(layers, sets.Idle[Core.state.IdleMode]);
    end
    if (Core.state.DefenseMode ~= 'None'
        and sets.Defense and sets.Defense[Core.state.DefenseMode]) then
        table.insert(layers, sets.Defense[Core.state.DefenseMode]);
    end
    local set = Core.layerWorn(unpack(layers));
    local okP, ply = pcall(function() return gData.GetPlayer(); end);
    if (okP and ply and ply.IsMoving and sets.Movement) then
        set = Core.layer(set, sets.Movement);
    end
    -- Resting: job-defined sets.Resting.  Recovery gear you own is added
    -- on top for every job by Core.install.
    if (okP and ply and tostring(ply.Status or '') == 'Resting') then
        set = Core.layerWorn(set, sets.Resting);
    end
    -- Auto-ranged protection: when rng-spam is on, jobs that set a melee
    -- Ammo (Fire Bomblet / proc items) would otherwise clobber our arrows/
    -- bullets every idle tick.  If we captured a projectile on toggle,
    -- force-overlay it so Core.resolveIdle stops fighting the auto-range.
    if (Core.rangeShoot and Core._lastAmmoName and Core._lastAmmoSlot) then
        set[Core._lastAmmoSlot] = Core._lastAmmoName;
    end
    return set;
end

-- TP resolver with OffenseMode + DefenseMode + HybridMode overlays.
function Core.resolveTP(sets)
    local layers = { sets.TP };
    if (sets.TP and sets.TP[Core.state.OffenseMode]) then
        table.insert(layers, sets.TP[Core.state.OffenseMode]);
    end
    if (Core.state.HybridMode ~= 'Normal'
        and sets.Hybrid and sets.Hybrid[Core.state.HybridMode]) then
        table.insert(layers, sets.Hybrid[Core.state.HybridMode]);
    end
    if (Core.state.DefenseMode ~= 'None'
        and sets.Defense and sets.Defense[Core.state.DefenseMode]) then
        table.insert(layers, sets.Defense[Core.state.DefenseMode]);
    end
    return Core.layerWorn(unpack(layers));
end

-- Weaponskill resolver.  Layering, in order (later wins):
--   1. sets.WS.Default                 (base attack gear every WS wants)
--   2. sets.WS[dStat]                  (auto-selected per WS from the
--                                       Core._WS_DSTAT table -- STR/DEX/
--                                       INT/MND/AGI/VIT/CHR)
--   3. sets.WS[wsName]                 (per-WS specifics: Rampage multi-hit,
--                                       Blade: Hi dark magic, etc.)
--   4. sets.WS[WeaponskillMode]        (Acc / Mod / etc. from /lac mode ws)
--   5. Core.STAT_INT when hybrid magic (Blade: Chi, Dragon Kick w/Footwork)
-- Jobs that don't have per-stat overlays still work -- missing entries
-- just skip the layer.
function Core.resolveWS(sets, wsName)
    if (not sets.WS) then return {}; end
    local layers = { sets.WS.Default };
    local dStat = wsName and Core.wsDStat(wsName) or nil;
    if (dStat) then
        -- Prefer job-local per-stat overlay; fall back to Core.WS_<stat>
        -- template so jobs that don't customize still get era-75 gear.
        -- sets.WS['STR+DEX'], else the template for its main stat.
        local overlay = sets.WS[dStat] or Core['WS_' .. dStat] or Core['WS_' .. dStat:gsub('^RANGED%+', ''):match('^%a+')];
        if (overlay) then table.insert(layers, overlay); end
    end
    -- A name that just points at Default adds nothing over the stat set.
    if (wsName and sets.WS[wsName] and sets.WS[wsName] ~= sets.WS.Default) then
        table.insert(layers, sets.WS[wsName]);
    end
    if (Core.state.WeaponskillMode ~= 'Normal'
        and sets.WS[Core.state.WeaponskillMode]) then
        table.insert(layers, sets.WS[Core.state.WeaponskillMode]);
    end
    -- Hybrid magic WSes (Blade: Hi/Chi, Dragon Kick in Footwork, etc.)
    -- read master INT/MATT for the magic portion.  Layer the midcast INT
    -- template at a weak priority so dedicated named overrides still win.
    if (wsName and Core.wsIsHybrid(wsName)) then
        table.insert(layers, 2, Core.STAT_INT or {});
    end
    local merged = Core.layerWorn(unpack(layers));
    -- Element overlay for hybrid-magic WSes and ranged-magic WSes
    -- (Leaden Salute/Wildfire).  Phoenix doMagicWeaponskill calls
    -- addBonusesAbility -> calculateDayAndWeather on the ele field, so
    -- the obi applies to the magic portion exactly like on a spell.
    local wsElem = Core._WS_ELEMENT and Core._WS_ELEMENT[wsName];
    if (wsElem and Core.elementMatchesEnv(wsElem)) then
        merged = Core.layerWorn(merged, Core.elementOverlay(wsElem));
    end
    return merged;
end

-- ---------------------------------------------------------------------------
-- SIRD hook (damage-while-casting -> swap to sets.Midcast.SIRD)
-- ---------------------------------------------------------------------------
-- Casting status is tracked by HandlePrecast/HandleMidcast callers:
--     Core.beginCast() in HandlePrecast
--     Core.endCast()   on cast completion/interrupt (hooked in packet 0x28)
-- Damage detection: when player receives melee/physical/magical damage packet
-- while Core.isCasting is true, we overlay sets.Midcast.SIRD on the active set.
Core.isCasting = false;
Core._castSets  = nil;   -- sets reference stored by beginCast

function Core.beginCast(sets)
    Core.isCasting = true;
    Core._castSets = sets;
end
function Core.endCast()
    Core.isCasting = false;
    Core._castSets = nil;
end

-- Called from packet listener in profile OnLoad (see MIGRATION.md).
function Core.onDamageTaken()
    if (not Core.isCasting) then return; end
    if (not Core._castSets) then return; end
    if (Core._castSets.Midcast and Core._castSets.Midcast.SIRD) then
        gFunc.EquipSet(Core._castSets.Midcast.SIRD);
    end
end

-- ---------------------------------------------------------------------------
-- Pet-ability dispatch
-- ---------------------------------------------------------------------------
-- Hooks packet 0x28 (action) where actor is the player's pet. Fires:
--     profile.HandlePetAbility(abilityName, abilityId)
-- Set up by Core.registerPetHandler(profile) in OnLoad.
local activePetHandler = nil;
function Core.registerPetHandler(profile)
    activePetHandler = profile;
end
function Core.unregisterPetHandler()
    activePetHandler = nil;
end

-- Called from the packet listener (see MIGRATION.md). The listener itself
-- is installed once, in a profile's OnLoad, via a shared util.
function Core.dispatchPetAbility(abilityName, abilityId)
    if (not activePetHandler) then return; end
    if (type(activePetHandler.HandlePetAbility) ~= 'function') then return; end
    activePetHandler.HandlePetAbility(abilityName, abilityId);
end

-- ---------------------------------------------------------------------------
-- Server guardrail: automation gate
-- ---------------------------------------------------------------------------
-- Jobs call Core.auto('/ma "Cure IV" <me>') instead of raw QueueCommand.
-- On Aurora/retail builds, this is a no-op; display-only features still work.
function Core.auto(cmd)
    if (not Core.automationAllowed) then return; end
    AshitaCore:GetChatManager():QueueCommand(1, cmd);
end

-- ---------------------------------------------------------------------------
-- Logging
-- ---------------------------------------------------------------------------
-- Chat stays quiet unless you asked: only the answer to a /lac fwd command
-- (and what it sets off in the next few seconds) is printed.
function Core.asked() return os.clock() < (rawget(_G, '__chharAskedUntil') or 0); end

function Core.echo(fmt, ...)
    if (not Core.asked()) then return; end
    local msg = (select('#', ...) > 0) and string.format(fmt, ...) or fmt;
    print(string.char(0x1F, 220) .. '[LAC] ' .. msg);
end

-- ---------------------------------------------------------------------------
-- Command handler. Jobs route /lac ... commands into Core.handleCommand first.
-- Returns true if consumed.
-- ---------------------------------------------------------------------------
-- Supported:
--   /lac mode              -- print current modes
--   /lac mode <name>       -- cycle (name = offense/defense/idle/weaponskill/hybrid/casting/pet)
--   /lac mode <name> <val> -- set explicit value
--   /lac server            -- print current server + automation state
function Core.handleCommand(args)
    if (#args < 1) then return false; end
    local cmd = args[1]:lower();

    if (cmd == 'mode' or cmd == 'modes') then
        if (not args[2]) then Core.printModes(); return true; end
        Core.cycleMode(args[2], args[3]);
        return true;
    end
    if (cmd == 'server') then
        Core.echo('server = %s (automation %s)',
            Core.server, Core.automationAllowed and 'ALLOWED' or 'DISABLED');
        return true;
    end
    return false;
end

-- ===========================================================================
-- Mirdain/Selendrils-parity helpers (added 2026-11-30).
-- Phoenix-source-anchored: see scripts/globals/magic.lua and weaponskills.lua
-- for the server-side math these helpers front for.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Buff detection
-- ---------------------------------------------------------------------------
-- Checks whether the player currently has a named status effect.
-- Phoenix exposes status effects via gData.GetBuffActive(id), but string
-- lookup via name also works through the resource manager.  We accept
-- either -- callers typically pass a name string.
function Core.hasBuff(nameOrId)
    if (type(nameOrId) == 'number') then
        local ok, active = pcall(function() return gData.GetBuffActive(nameOrId); end);
        return ok and active == true;
    end
    -- String path: iterate current buffs and compare names.
    local okB, buffs = pcall(function() return gData.GetBuffs(); end);
    if (not okB or type(buffs) ~= 'table') then return false; end
    for _, b in ipairs(buffs) do
        if (type(b) == 'table' and b.Name and b.Name:lower() == nameOrId:lower()) then
            return true;
        end
        if (type(b) == 'string' and b:lower() == nameOrId:lower()) then
            return true;
        end
    end
    return false;
end

-- Fast Cast cap detection.  Phoenix caps FC at 80% from gear+traits; above
-- that gear overlay buys nothing.  Haste status (magic haste) + Haste
-- Samba give additional spell-cast reduction via Phoenix combat.cast_time.
-- This is a conservative "probably capped" check for the Precast overlay-
-- skip optimization: if the player has magic haste AND a known FC-trait
-- job (BRD, RDM, NIN sub), we skip the precast gear swap.
function Core.fcCap()
    -- Trait jobs that bring base FC past 15% with gear + buff.
    local ok, ply = pcall(function() return gData.GetPlayer(); end);
    if (not ok or not ply) then return false; end
    local main = tostring(ply.MainJob or ''):upper();
    local sub  = tostring(ply.SubJob  or ''):upper();
    local fcJob = (main == 'BRD' or main == 'RDM' or main == 'NIN')
               or (sub  == 'RDM' or sub  == 'NIN');
    if (not fcJob) then return false; end
    return Core.hasBuff('Haste') or Core.hasBuff('Haste Samba');
end

-- ---------------------------------------------------------------------------
-- Day / weather element
-- ---------------------------------------------------------------------------
-- Phoenix magic.lua uses xi.spells.damage.calculateDayAndWeather which
-- multiplies damage by ~1.10 on day-matched and ~1.10 on weather-matched
-- (stackable for ~1.21 with a matching pact).  Gear that reads these --
-- Weather Belt, elemental obis, Zodiac Ring -- is "free damage" on an
-- element-matched cast.  We expose both so job files can overlay:
--   if Core.dayElement() == 'Fire' then layer sets.Midcast.FireDay end
Core._ELEMENT_BY_DAY = {
    [0]='Fire',    [1]='Earth',   [2]='Water',   [3]='Wind',
    [4]='Ice',     [5]='Lightning',[6]='Light',  [7]='Dark',
};
-- The engine reports both as names ("Fire", "Thunder", "None").
local function elementName(value)
    if (value == nil or value == 'None' or value == 'Unknown') then return nil; end
    if (value == 'Thunder') then return 'Lightning'; end
    return value;
end
function Core.dayElement()     return elementName(gData.GetEnvironment().DayElement); end
function Core.weatherElement() return elementName(gData.GetEnvironment().WeatherElement); end

-- ---------------------------------------------------------------------------
-- WS stat routing
-- ---------------------------------------------------------------------------
-- Dominant-stat table for each weaponskill, from Phoenix wsc values
-- (scripts/globals/weaponskills/*.lua wsParams).  Mirdain-equivalent:
-- jobs don't hand-roll this; they query Core.wsDStat and overlay.
--   'STR'  -- STR-heavy; pump STR + ATT
--   'DEX'  -- DEX-weighted multi-hit; pump DEX + ACC + multi-attack
--   'VIT'  -- VIT-weighted; pump VIT
--   'AGI'  -- AGI (hybrid blade: shun, ranged)
--   'INT'  -- INT (hybrid magic-WS, Dragon Kick when Footwork, etc.)
--   'MND'  -- MND (Shining Blade, Seraph Blade)
--   'CHR'  -- CHR (Shadowstitch, BRD WSes)
-- Hybrid WS that read a magic dStat are routed to the magic stat; Phoenix
-- doPhysicalWeaponskill then adds calculateHybridMagicDamage.
-- Generated from scripts/actions/weaponskills/*.lua.  Keys are the name in
-- lower case with letters only.  "STR+DEX" means both count, biggest first;
-- NONE means no stat bonus (accuracy and attack only).  RANGED+... are the
-- bow and gun weaponskills, which need ranged accuracy instead of melee.
Core._WS_DSTAT = {
    bladehi="AGI", blastshot="RANGED+AGI", detonator="RANGED+AGI", geirskogul="AGI", heavyshot="RANGED+AGI", hotshot="RANGED+AGI",
    leadensalute="AGI", numbingshot="RANGED+AGI", slugshot="RANGED+AGI", snipershot="RANGED+AGI", splitshot="RANGED+AGI",
    trueflight="AGI", wildfire="AGI",
    catastrophe="AGI+INT",
    archingarrow="RANGED+AGI+STR", blastarrow="RANGED+AGI+STR", dullingarrow="RANGED+AGI+STR", empyrealarrow="RANGED+AGI+STR",
    flamingarrow="RANGED+AGI+STR", piercingarrow="RANGED+AGI+STR", sidewinder="RANGED+AGI+STR",
    gateoftartarus="CHR", primalrend="CHR", shadowstitch="CHR", tachiageha="CHR",
    dancingedge="CHR+DEX", mordantrime="CHR+DEX",
    blademetsu="DEX", boraaxe="DEX", chantducygne="DEX", dimidiation="DEX", evisceration="DEX",
    jishnusradiance="RANGED+DEX", mandalicstab="DEX", onslaught="DEX", rudrasstorm="DEX", sharkbite="DEX",
    coronach="RANGED+AGI+DEX", ruthlessstroke="DEX+AGI",
    aeolianedge="DEX+INT", bladeyu="DEX+INT", cyclone="DEX+INT", gustslash="DEX+INT",
    pyrrhickleos="DEX+STR",
    vidohunir="INT",
    exudation="INT+MND", oshala="INT+MND", spirittaker="INT+MND",
    garlandofbliss="MND", omniscience="MND",
    scourge="MND+CHR",
    blackhalo="MND+STR", deathblossom="MND+STR", mysticboon="MND+STR", retribution="MND+STR",
    sanguineblade="MND+STR", savageblade="MND+STR",
    apexarrow="RANGED", bladeshun="NONE", dagan="NONE", energydrain="NONE", energysteal="NONE",
    entropy="NONE", exenterator="NONE", knightsofrotund="NONE", laststand="RANGED", moonlight="NONE",
    myrkr="NONE", realmrazer="NONE", requiescat="NONE", resolution="NONE", ruinator="NONE",
    shattersoul="NONE", shijinspiral="NONE", spiritswithin="NONE", starburst="NONE", stardiver="NONE",
    starlight="NONE", sunburst="NONE", tachishoha="NONE", tartarustorpor="NONE", upheaval="NONE",
    viperbite="NONE", waspsting="NONE",
    avalancheaxe="STR", brainshaker="STR", circleblade="STR", crescentmoon="STR", decimation="STR",
    doublethrust="STR", drakesbane="STR", fellcleave="STR", flatblade="STR", fullswing="STR",
    galeaxe="STR", gloryslash="STR", hardslash="STR", heavyswing="STR", impulsedrive="STR",
    irontempest="STR", keenedge="STR", kingsjustice="STR", legsweep="STR", mercystroke="STR",
    metatrontorment="STR", mistralaxe="STR", ragingaxe="STR", ragingrush="STR", rampage="STR",
    refulgentarrow="RANGED+STR", shellcrusher="STR", skewer="STR", skullbreaker="STR", slice="STR",
    smashaxe="STR", spinningattack="STR", spinningaxe="STR", spinningscythe="STR", sturmwind="STR",
    tachienpi="STR", tachifudo="STR", tachigekko="STR", tachigoten="STR", tachihobaku="STR",
    tachijinpu="STR", tachikagero="STR", tachikaiten="STR", tachikasha="STR", tachirana="STR",
    tachisuikawari="STR", tachiyukikaze="STR", truestrike="STR", ukkosfury="STR", victorysmite="STR",
    vorpalblade="STR", vorpalscythe="STR", wheelingthrust="STR",
    namasarrow="RANGED+AGI+STR", sicklemoon="STR+AGI", vorpalthrust="STR+AGI",
    backhandblow="STR+DEX", bladejin="STR+DEX", bladeku="STR+DEX", bladeretsu="STR+DEX",
    bladerin="STR+DEX", bladeten="STR+DEX", combo="STR+DEX", fastblade="STR+DEX", marukala="STR+DEX",
    pentathrust="STR+DEX", ragingfists="STR+DEX", sonicthrust="STR+DEX",
    bladechi="STR+INT", bladeei="STR+INT", bladekamu="STR+INT", bladeteki="STR+INT", bladeto="STR+INT",
    burningblade="STR+INT", cataclysm="STR+INT", darkharvest="STR+INT", earthcrusher="STR+INT",
    expiacion="STR+INT", freezebite="STR+INT", frostbite="STR+INT", groundstrike="STR+INT",
    infernalscythe="STR+INT", insurgency="STR+INT", raidenthrust="STR+INT", redlotusblade="STR+INT",
    rockcrusher="STR+INT", shadowofdeath="STR+INT", spinningslash="STR+INT", spiralhell="STR+INT",
    thunderthrust="STR+INT",
    cloudsplitter="STR+MND", crossreaper="STR+MND", flashnova="STR+MND", guillotine="STR+MND",
    hexastrike="STR+MND", judgment="STR+MND", knightsofround="STR+MND", nightmarescythe="STR+MND",
    quietus="STR+MND", randgrith="STR+MND", seraphblade="STR+MND", seraphstrike="STR+MND",
    shiningblade="STR+MND", shiningstrike="STR+MND", shockwave="STR+MND", swiftblade="STR+MND",
    tachikoki="STR+MND", urielblade="STR+MND",
    armorbreak="STR+VIT", asceticsfury="STR+VIT", asuranfists="STR+VIT", calamity="STR+VIT",
    dragonkick="STR+VIT", fullbreak="STR+VIT", powerslash="STR+VIT", shieldbreak="STR+VIT",
    steelcyclone="STR+VIT", stringingpummel="STR+VIT", tornadokick="STR+VIT", weaponbreak="STR+VIT",
    camlannstorment="VIT", finalheaven="VIT", finalparadise="VIT", herculeanslash="VIT",
    oneinchpunch="VIT", shouldertackle="VIT", torcleaver="VIT",
    atonement="VIT+STR", howlingfist="VIT+STR",
};
function Core.wsDStat(wsName)
    return Core._WS_DSTAT[(wsName:lower():gsub('[^a-z]', ''))] or 'STR';
end

-- Convenience: is this WS a hybrid magic WS?  Phoenix flags these via
-- wsParams.hybridWS or wsParams.skill routing to doMagicWeaponskill.
-- On these, INT/MND/MATT and element-day gear boost the magic portion.
Core._WS_HYBRID = {
    ["Blade: Hi"]=true, ["Blade: Chi"]=true, ["Blade: Shun"]=false,   -- Shun is physical multi-hit, not hybrid
    ["Shining Blade"]=true, ["Seraph Blade"]=true, ["Seraph Strike"]=true,
    ["Starburst"]=true, ["Sunburst"]=true, ["Full Swing"]=true, ["Shell Crusher"]=true,
    ["Raiden Thrust"]=true, ["Cyclone"]=true, ["Energy Steal"]=true, ["Energy Drain"]=true,
    ["Hexa Strike"]=true, ["Black Halo"]=true,
    -- Great Katana elemental tachis (hybrid physical + magic ele portion):
    ["Tachi: Kagero"]=true, ["Tachi: Jinpu"]=true, ["Tachi: Koki"]=true,
    -- Scythe: Nightmare Scythe has INT drain component.
    ["Nightmare Scythe"]=true, ["Shadow of Death"]=true,
    -- Marksmanship magic ranged:
    ["Leaden Salute"]=true, ["Wildfire"]=true,
};
function Core.wsIsHybrid(wsName) return Core._WS_HYBRID[wsName] == true; end

-- Convenience: is this a multi-hit WS where DA/TA/QA/StoreTP gear matters
-- more than fTP?  Phoenix's calculateRawWSDmg checks multi-attack on every
-- hit AFTER the first, so 5+ hit WSes benefit most.
Core._WS_MULTIHIT = {
    ["Rampage"]=true, ["Raging Fists"]=true, ["Asuran Fists"]=true, ["Combo"]=true,
    ["Blade: Jin"]=true, ["Blade: Shun"]=true, ["Blade: Metsu"]=true,
    ["Dancing Edge"]=true, ["Evisceration"]=true, ["Mercy Stroke"]=true,
    ["Penta Thrust"]=true, ["Vorpal Thrust"]=true, ["Vorpal Blade"]=true, ["Swift Blade"]=true,
    ["Decimation"]=true, ["Mistral Axe"]=true,
    -- Great Katana multi-hit:
    ["Tachi: Yukikaze"]=true, ["Tachi: Gekko"]=true, ["Tachi: Kasha"]=true,
    -- Scythe multi-hit:
    ["Guillotine"]=true, ["Cross Reaper"]=true, ["Spiral Hell"]=true,
    -- Marksmanship multi-hit:
    ["Coronach"]=true,  -- 3-hit
};
function Core.wsIsMultiHit(wsName) return Core._WS_MULTIHIT[wsName] == true; end

-- Element each hybrid/magic WS uses -- fuels the day/weather obi overlay
-- in Core.resolveWS.  Only entries that have an elemental damage portion.
-- Pure physical WSes don't need an entry.
Core._WS_ELEMENT = {
    -- Katana hybrid
    ["Blade: Hi"]      = 'Dark',
    ["Blade: Chi"]     = 'Earth',    -- Earth-element magic portion
    -- Sword hybrid
    ["Shining Blade"]  = 'Light',
    ["Seraph Blade"]   = 'Light',
    ["Seraph Strike"]  = 'Light',
    -- Dagger hybrid
    ["Cyclone"]        = 'Wind',
    ["Energy Steal"]   = 'Dark',
    ["Energy Drain"]   = 'Dark',
    -- Staff magic WSes
    ["Starburst"]      = 'Light',
    ["Sunburst"]       = 'Light',
    ["Full Swing"]     = 'Dark',
    ["Shell Crusher"]  = 'Earth',
    ["Spirit Taker"]   = 'Dark',
    -- Club magic
    ["Hexa Strike"]    = 'Light',
    ["Black Halo"]     = 'Dark',
    -- Polearm magic
    ["Raiden Thrust"]  = 'Lightning',
    -- Great Katana elemental tachis
    ["Tachi: Kagero"]  = 'Fire',
    ["Tachi: Jinpu"]   = 'Wind',
    ["Tachi: Koki"]    = 'Light',
    -- Scythe dark
    ["Nightmare Scythe"] = 'Dark',
    ["Shadow of Death"]  = 'Dark',
    -- Marksmanship magic
    ["Leaden Salute"]  = 'Dark',
    ["Wildfire"]       = 'Fire',
};

-- ---------------------------------------------------------------------------
-- Resolver cache (perf)
-- ---------------------------------------------------------------------------
-- resolveIdle/TP were being rebuilt from scratch on every d3d_present frame
-- (via HandleDefault/HandleEngaged).  Cache keyed on the full state tuple;
-- invalidated whenever a mode cycles or the player starts/stops moving.
-- The cache stores the merged Lua table, so hit is O(1) after the first
-- call per state transition.
Core._cache = { idle = nil, idleKey = nil, tp = nil, tpKey = nil };

local function stateKey(extra)
    return table.concat({
        Core.state.OffenseMode, Core.state.DefenseMode, Core.state.IdleMode,
        Core.state.HybridMode,  Core.state.CastingMode, Core.state.PetMode,
        tostring(extra or ''),
    }, '|');
end

function Core.resolveIdleCached(sets)
    local ok, ply = pcall(function() return gData.GetPlayer(); end);
    local moving = (ok and ply and ply.IsMoving) and 'mov' or '';
    local key = stateKey('idle:' .. moving);
    if (Core._cache.idleKey == key and Core._cache.idle) then
        return Core._cache.idle;
    end
    local set = Core.resolveIdle(sets);
    Core._cache.idle = set; Core._cache.idleKey = key;
    return set;
end

function Core.resolveTPCached(sets)
    local key = stateKey('tp');
    if (Core._cache.tpKey == key and Core._cache.tp) then
        return Core._cache.tp;
    end
    local set = Core.resolveTP(sets);
    Core._cache.tp = set; Core._cache.tpKey = key;
    return set;
end

-- Called automatically by cycleMode; also exposed so job files can poke it
-- on manual state changes (e.g., sub-job toggle, sidecar load).
function Core.invalidateCache()
    Core._cache.idle = nil; Core._cache.idleKey = nil;
    Core._cache.tp   = nil; Core._cache.tpKey   = nil;
end

-- Hook: invalidate cache whenever cycleMode flips a value.
local _origCycle = Core.cycleMode;
Core.cycleMode = function(...)
    _origCycle(...);
    Core.invalidateCache();
end

-- ===========================================================================
-- Hidden skillup trainer (shared by BRD/WHM/BLM/RDM/BLU, 2026-11-19).
-- Toggle: /lac fwd train on | off | status  (deliberately not in help text)
-- Aurora-safe: each trainer uses Core.auto(), which no-ops on Aurora.
-- ===========================================================================
Core.training = false;
Core.trainer  = nil;

function Core.registerTrainer(fn)
    Core.trainer = fn;
end
function Core.unregisterTrainer()
    Core.trainer = nil;
end

-- Inventory item check.  Scans inventory + satchel + sack + case + all
-- wardrobes for an item matching the given name.  Used by NIN trainer to
-- check tool stock (Shihei for Utsusemi: Ichi, etc.) so it can stop
-- silently instead of pulsing "You do not have the proper tools."
-- Returns true/false.  Fail-open: if the API can't be queried, returns
-- true so the server stays the source of truth.
local _CONTAINERS_WITH_ITEMS = { 0, 5, 6, 7, 8, 9, 10, 11, 12 };
function Core.hasItem(name)
    if (not name) then return false; end
    local okR, res = pcall(function() return AshitaCore:GetResourceManager(); end);
    if (not okR or not res) then return true; end
    local okI, itemRes = pcall(function() return res:GetItemByName(name, 0); end);
    if (not okI or not itemRes) then return false; end
    local id = itemRes.Id;
    if (not id) then return false; end
    local okM, inv = pcall(function()
        return AshitaCore:GetMemoryManager():GetInventory();
    end);
    if (not okM or not inv) then return true; end
    for _, c in ipairs(_CONTAINERS_WITH_ITEMS) do
        local okS, size = pcall(inv.GetContainerSize, inv, c);
        if (okS and size and size > 0) then
            for i = 1, size do
                local okX, it = pcall(inv.GetContainerItem, inv, c, i);
                if (okX and it and it.Id == id and (it.Count or 0) > 0) then
                    return true;
                end
            end
        end
    end
    return false;
end

-- Spell learned check.  Phoenix/Ashita: GetResourceManager():GetSpellByName
-- returns a resource row with an Index; GetPlayer():HasSpell(index) returns
-- whether the player has learned it.  Both are wrapped in pcall so a bad
-- name or an API change never crashes the trainer.
function Core.hasSpell(name)
    if (not name) then return false; end
    local okR, res = pcall(function() return AshitaCore:GetResourceManager(); end);
    if (not okR or not res) then return true; end   -- API unreachable: fail open
    -- Ashita v4 resource lookup needs a language arg: 0=en, 1=ja.  Older
    -- bindings omit it.  Try both; nil from BOTH means the spell doesn't
    -- exist in the client's resources (typo or non-era spell) -- treat as
    -- unlearned so the trainer silently skips it.
    local spell = nil;
    local okS1, s1 = pcall(function() return res:GetSpellByName(name, 0); end);
    if (okS1 and s1) then spell = s1; end
    if (not spell) then
        local okS2, s2 = pcall(function() return res:GetSpellByName(name); end);
        if (okS2 and s2) then spell = s2; end
    end
    if (not spell) then return false; end           -- not in resources -> not learned
    local id = spell.Index or spell.Id;
    if (not id) then return false; end
    local okP, player = pcall(function()
        return AshitaCore:GetMemoryManager():GetPlayer();
    end);
    if (not okP or not player) then return true; end  -- player API missing: fail open
    -- Ashita rule (docs/ASHITA_API.md): HasSpell() is only meaningful after
    -- HasSpellData() returns true.  Right after login or zone the data
    -- hasn't arrived yet; failing open here lets the trainer try and the
    -- server authoritatively says whether the cast is allowed.  Used by
    -- the chharburst addon already (addons/chharburst/chharburst.lua:184).
    local okD, hasData = pcall(function() return player:HasSpellData(); end);
    if (not okD or not hasData) then return true; end
    local okH, has = pcall(function() return player:HasSpell(id); end);
    if (not okH) then return true; end                -- HasSpell API missing: fail open
    return has == true;
end

-- Walk a spell list from startIdx and return the first (spell, newIdx) the
-- player actually knows.  newIdx points to the slot AFTER the picked spell
-- so the trainer can store it and resume from there next tick.  Returns
-- nil when no entry in the list is learned -- caller should idle out.
function Core.nextLearnedSpell(list, startIdx)
    if (type(list) ~= 'table' or #list == 0) then return nil; end
    local i = startIdx or 1;
    for n = 1, #list do
        local sp = list[i];
        if (sp and Core.hasSpell(sp)) then
            return sp, (i % #list) + 1;
        end
        i = (i % #list) + 1;
    end
    return nil;   -- nothing in the list is learned
end

-- True when the player's current target is a mob that can take spells
-- or /ra.  On LAC, gData.GetTarget() returns an object with .Index (not
-- .HPPercent).  To get HP% we query the entity manager via that index,
-- matching how subjob_features.lua:466-470 reads target state.
function Core.hasValidMobTarget()
    local okT, tgt = pcall(function() return gData.GetTarget(); end);
    if (not okT or not tgt) then return false; end
    local idx = tgt.Index;
    if (not idx or idx == 0) then return false; end
    -- Don't target yourself for /ra.
    local okP, party = pcall(function()
        return AshitaCore:GetMemoryManager():GetParty();
    end);
    if (okP and party) then
        local myIdx = party:GetMemberTargetIndex(0);
        if (myIdx and idx == myIdx) then return false; end
    end
    -- Look up HP% via the entity manager.
    local okE, ent = pcall(function()
        return AshitaCore:GetMemoryManager():GetEntity();
    end);
    if (okE and ent) then
        local okH, hpp = pcall(function() return ent:GetHPPercent(idx); end);
        if (okH and hpp ~= nil and hpp <= 0) then return false; end  -- dead
    end
    return true;    -- fail open: let the server say no if the target is bad
end

-- Throttle: run the trainer at most once every TRAIN_INTERVAL seconds.
-- Called from HandleDefault every frame -- a per-frame cast queue would
-- spam.  Interval tuned for ~2.5s casting cadence + ~0.5s recast slack.
local TRAIN_INTERVAL = 3.0;
local _nextTrainAt   = 0;

-- Diagnostics -- set via /lac fwd train debug on; everything the trainer
-- does prints to chat so we can see throttle, rest-cycle, and cast events.
Core.trainDebug = false;

-- Per-frame entry.  Combines trainer + auto-ranged + any future per-tick
-- work.  Jobs call Core.tick() in HandleDefault / HandleEngaged.  Legacy
-- Core.trainTick() still works as an alias so older jobs keep ticking.
function Core.tick()
    Core.trainTick();
    Core.rangeTick();
end

function Core.trainTick()
    if (not Core.training) then return; end
    if (not Core.trainer)  then
        if (Core.trainDebug) then Core.echo('trainTick: no trainer registered'); end
        return;
    end
    local now = os.clock();
    if (now < _nextTrainAt) then
        if (Core.trainDebug) then Core.echo('trainTick: throttled %.1fs left', _nextTrainAt - now); end
        return;
    end
    _nextTrainAt = now + TRAIN_INTERVAL;
    local okP, ply   = pcall(function() return gData.GetPlayer(); end);
    local okQ, party = pcall(function() return gData.GetParty();  end);
    local ok, err = pcall(Core.trainer, okP and ply or nil, okQ and party or nil);
    if (not ok) then
        -- Loud: swallowing errors silently is why bugs here sit for days.
        Core.echo('trainer ERROR: %s', tostring(err));
    elseif (Core.trainDebug) then
        Core.echo('trainTick: tick OK');
    end
end

-- Shared helper: if MP is low, sit; if MP is full and sitting, stand.
-- Returns true when the trainer should SKIP this tick.
--
-- CORRECT API (anchored to subjob_features.lua:421-422 + chharburst):
--   ply.Status is a string on gData.GetPlayer() ("Idle"/"Resting"/"Engaged").
--   ply does NOT expose .MP/.HP/.MPMax/.HPMax -- those are on the memory
--   manager's IPlayer (GetMP/GetHPMax) or on the party getter's percent
--   helpers.  Using percent is simpler and matches what the thresholds
--   actually mean.
function Core.handleRestCycle(ply, party)
    local status = ply and tostring(ply.Status or '') or '';
    local resting = (status == 'Resting');
    local okQ, pt = pcall(function()
        return AshitaCore:GetMemoryManager():GetParty();
    end);
    local hpp, mpp = 100, 100;
    if (okQ and pt) then
        local okH, h = pcall(function() return pt:GetMemberHPPercent(0); end);
        if (okH and h) then hpp = h; end
        local okM, m = pcall(function() return pt:GetMemberMPPercent(0); end);
        if (okM and m) then mpp = m; end
    end
    -- Dead (or mid-zone HP=0): bail.
    if (hpp == 0) then return true; end
    if (resting) then
        -- Stand up once MP is full.  If the job has no MP (SMN with no sub,
        -- say) just wait a few ticks and come back.
        if (mpp >= 100) then
            Core.auto('/heal off');
            return true;  -- next tick will see 'Idle' and cast
        end
        return true;      -- still resting
    end
    -- Not resting.  Only sit when BOTH HP full and MP below 20%.
    if (mpp < 20 and hpp >= 100) then
        Core.auto('/heal on');
        return true;
    end
    return false;
end

-- Command handler extension (not advertised in help).  Returns true if the
-- command was consumed.
-- Ashita LAC strips the "/lac fwd" prefix before HandleCommand -- args[1]
-- is the actual word after "fwd".  So "/lac fwd train on" arrives as
-- args = {'train', 'on'}.  (Earlier revision wrongly checked args[1]=='fwd'
-- and no toggle ever fired.)
local function handleTrainCmd(args)
    if (#args < 1 or (args[1] or ''):lower() ~= 'train') then
        return false;
    end
    local arg = (args[2] or 'status'):lower();
    -- on/off/toggle are DELIBERATELY silent.  status/debug/tick are loud
    -- because you only use them when something is wrong.
    if (arg == 'on') then
        Core.training = true; _nextTrainAt = 0;
    elseif (arg == 'off') then
        Core.training = false;
    elseif (arg == 'toggle' or arg == 't') then
        Core.training = not Core.training;
        _nextTrainAt  = 0;
    elseif (arg == 'status' or arg == '?') then
        Core.echo('trainer: training=%s  trainer=%s  server=%s  auto=%s  debug=%s',
            tostring(Core.training),
            Core.trainer and 'registered' or 'NIL (job did not register)',
            Core.server,
            tostring(Core.automationAllowed),
            tostring(Core.trainDebug));
    elseif (arg == 'debug') then
        Core.trainDebug = not Core.trainDebug;
        Core.echo('trainer debug: %s', Core.trainDebug and 'ON' or 'OFF');
    elseif (arg == 'tick') then
        -- Force-run the trainer once, bypass throttle, report what happens.
        if (not Core.trainer) then
            Core.echo('trainer tick: no trainer registered (OnLoad did not run?)');
            return true;
        end
        _nextTrainAt = 0;
        local wasTraining = Core.training;
        Core.training = true;      -- temporarily enable so trainTick runs
        Core.echo('trainer tick: forcing one call...');
        Core.trainTick();
        Core.training = wasTraining;
        Core.echo('trainer tick: done');
    end
    return true;
end

-- ===========================================================================
-- Auto-ranged (2026-12-01).
-- Spams /ra <t> at a human-reasonable cadence and auto-re-equips the same
-- ammo type when the equipped slot empties.  Toggle via /lac fwd rng.
-- Hidden from help like the trainer.
--
-- Throttle: 5s between shots.  Covers bows (~7-9s delay) and guns (~8-10s)
-- with buffer, won't cause queue stacking.  Slower than theoretical max but
-- gives server-side delay a chance to clear.
-- ===========================================================================
Core.rangeShoot      = false;
Core._nextRangeAt    = 0;
Core._lastAmmoId     = nil;   -- cached on enable; used for refresh lookup
Core._lastAmmoName   = nil;
Core._lastAmmoSlot   = nil;   -- 'Ammo' or 'Range' -- which slot to refresh into
local RANGE_INTERVAL = 5.0;
local SLOT_RANGE     = 2;
local SLOT_AMMO      = 3;

-- Internal: inspect a given equipped slot.  Returns {Id, Count, Name} or nil.
-- Ashita quirk (verified against checkmate/core/player.lua:121): the
-- Index field of equipmententry_t is a PACKED 16-bit value with the
-- container id in the high byte and the slot in the low byte.  Prior
-- code treated eq.Slot as the container, which returned nothing even
-- when gear was actually equipped (see the user's NIN screenshot where
-- equipviewer showed bow+arrow but Core reported empty).
local function _slotItem(slotIdx)
    local okI, inv = pcall(function()
        return AshitaCore:GetMemoryManager():GetInventory();
    end);
    if (not okI or not inv) then return nil; end
    local okE, eq = pcall(function() return inv:GetEquippedItem(slotIdx); end);
    if (not okE or not eq or (eq.Index or 0) == 0) then return nil; end
    local container = bit.rshift(eq.Index, 8);
    local slot      = bit.band(eq.Index, 0xFF);
    local okC, item = pcall(function()
        return inv:GetContainerItem(container, slot);
    end);
    if (not okC or not item or (item.Id or 0) == 0) then return nil; end
    local name = nil;
    local okR, res = pcall(function() return AshitaCore:GetResourceManager(); end);
    if (okR and res) then
        local okN, resItem = pcall(function() return res:GetItemById(item.Id); end);
        if (okN and resItem and resItem.Name and resItem.Name[1]) then
            name = resItem.Name[1]:gsub('%z.*$', '');
        end
    end
    return { Id = item.Id, Count = item.Count or 0, Name = name };
end

-- Resource-manager helper: fetch item properties by id.  Returns the
-- {Skill, StackSize, Flags, ...} struct or nil.  Cached locally to avoid
-- hammering the resource manager each tick.
local _itemCache = {};
local function _itemRes(id)
    if (not id or id == 0) then return nil; end
    if (_itemCache[id] ~= nil) then return _itemCache[id] or nil; end
    local okR, res = pcall(function() return AshitaCore:GetResourceManager(); end);
    if (not okR or not res) then return nil; end
    local okI, item = pcall(function() return res:GetItemById(id); end);
    if (not okI or not item) then _itemCache[id] = false; return nil; end
    _itemCache[id] = item;
    return item;
end

-- Phoenix item Skill constants.  25=Archery, 26=Marksmanship, 27=Throwing.
local SKILL_ARCHERY      = 25;
local SKILL_MARKSMANSHIP = 26;
local SKILL_THROWING     = 27;

-- Is this a weapon that USES ammo (Bow / Gun / Crossbow)?
local function _needsAmmo(itemId)
    local r = _itemRes(itemId);
    if (not r) then return false; end
    return r.Skill == SKILL_ARCHERY or r.Skill == SKILL_MARKSMANSHIP;
end

-- Does this Ammo-slot item LOOK like the right projectile for the given
-- Range-weapon skill?  Name-based heuristic (era-75 ammo naming is
-- consistent).  Catches the Fire Bomblet / Rune Chaser / proc-ammo case
-- where Ammo slot has an item but it isn't a projectile.
local function _ammoMatchesWeapon(ammoName, weaponSkill)
    if (not ammoName) then return false; end
    local n = ammoName:lower();
    if (weaponSkill == SKILL_ARCHERY) then
        return n:find('arrow') ~= nil;
    end
    if (weaponSkill == SKILL_MARKSMANSHIP) then
        return n:find('bullet') ~= nil or n:find('bolt') ~= nil
            or n:find('shell') ~= nil;
    end
    return false;
end

-- Is this a Throwing-skill weapon?
local function _isThrowingWeapon(itemId)
    local r = _itemRes(itemId);
    return r and r.Skill == SKILL_THROWING;
end

-- Is the equipped Ammo-slot item actually ammunition, or is it a grip
-- (Pole Grip / Sword Strap etc.)?  Phoenix grips have StackSize 1; real
-- ammo stacks to 12-99.  Fire Bomblet and single-shot ammo are edge
-- cases but universally stack, so StackSize > 1 is a reliable filter.
local function _isGrip(itemId)
    local r = _itemRes(itemId);
    if (not r) then return false; end
    return (r.StackSize or 1) <= 1;
end

-- Returns (projectile_item, slot_name) for the current loadout.
-- Weapon-type-first logic:
--   Range has Bow/Gun/Crossbow -> look in Ammo slot (ignore grips)
--   Range has Throwing + Count>1 (shuriken, chakram stack) -> use Range
--   Range has Throwing + Count=1 (boomerang) -> nil (handled by fast path)
--   Range empty or not a weapon (BRD instrument etc.) -> nil
function Core.currentAmmo()
    local range = _slotItem(SLOT_RANGE);
    if (not range) then return nil, nil; end
    if (_needsAmmo(range.Id)) then
        local ammo = _slotItem(SLOT_AMMO);
        if (ammo and not _isGrip(ammo.Id)) then
            -- Name-match against weapon skill.  Fire Bomblet / Rune Chaser
            -- stack but are melee proc items, not bow/gun ammo.
            local weaponSkill = _itemRes(range.Id) and _itemRes(range.Id).Skill;
            if (_ammoMatchesWeapon(ammo.Name, weaponSkill)) then
                return ammo, 'Ammo';
            end
        end
        return nil, nil;
    end
    if (_isThrowingWeapon(range.Id)) then
        if ((range.Count or 1) > 1) then return range, 'Range'; end
        return nil, nil;    -- returning throw -- caller uses fast path
    end
    return nil, nil;        -- Range holds a non-ranged weapon (instrument etc.)
end

-- Scan inventory for the first item whose name matches the given weapon's
-- ammo type (arrows for bow, bullets/bolts for gun/crossbow).  Returns
-- the Name of the first found, or nil.  Used by /lac fwd rng on so the
-- user can toggle it without manually equipping arrows first.
function Core.findCompatibleAmmo(weaponSkill)
    if (not weaponSkill) then return nil; end
    local okI, inv = pcall(function()
        return AshitaCore:GetMemoryManager():GetInventory();
    end);
    if (not okI or not inv) then return nil; end
    for _, c in ipairs({0, 5, 6, 7, 8, 9, 10, 11, 12}) do
        local okS, size = pcall(inv.GetContainerSize, inv, c);
        if (okS and size and size > 0) then
            for i = 1, size do
                local okX, it = pcall(inv.GetContainerItem, inv, c, i);
                if (okX and it and (it.Count or 0) > 0 and (it.Id or 0) ~= 0) then
                    local r = _itemRes(it.Id);
                    if (r and r.Name and r.Name[1]) then
                        local name = r.Name[1]:gsub('%z.*$', '');
                        if (_ammoMatchesWeapon(name, weaponSkill)) then
                            return name, it.Id;
                        end
                    end
                end
            end
        end
    end
    return nil;
end

-- Returns true if Range slot holds a returning throwing weapon
-- (Boomerang / Discus / Angelstone / Cutter / Chakram-1).
function Core.isReturningThrower()
    local range = _slotItem(SLOT_RANGE);
    if (not range) then return false; end
    if ((range.Count or 1) ~= 1) then return false; end
    return _isThrowingWeapon(range.Id);
end

-- Count stacks of a given item ID across inventory + wardrobes.  Returns
-- the first (container, index) that has stock.  Nil when exhausted.
local function _findAmmoStack(id)
    if (not id or id == 0) then return nil; end
    local okI, inv = pcall(function()
        return AshitaCore:GetMemoryManager():GetInventory();
    end);
    if (not okI or not inv) then return nil; end
    -- Inventory first (0), then satchel/sack/case, then wardrobes 1-5.
    for _, c in ipairs({0, 5, 6, 7, 8, 9, 10, 11, 12}) do
        local okS, size = pcall(inv.GetContainerSize, inv, c);
        if (okS and size and size > 0) then
            for i = 1, size do
                local okX, it = pcall(inv.GetContainerItem, inv, c, i);
                if (okX and it and it.Id == id and (it.Count or 0) > 0) then
                    return c, i;
                end
            end
        end
    end
    return nil;
end

function Core.rangeTick()
    if (not Core.rangeShoot) then return; end
    local now = os.clock();
    if (now < Core._nextRangeAt) then return; end

    -- Fast-path: returning throwing weapon (Boomerang/Discus/Angelstone).
    -- No ammo tracking -- just fire if we have a target.
    if (Core.isReturningThrower()) then
        if (not Core.hasValidMobTarget()) then return; end
        Core._nextRangeAt = now + RANGE_INTERVAL;
        Core.auto('/ra <t>');
        return;
    end

    -- Consumable path: Ammo (arrows/bullets/bolts) OR Range stack (shuriken,
    -- chakram stacks, pebbles).
    local cur, slot = Core.currentAmmo();
    if (not cur) then
        -- Empty -- try to refresh the last known projectile.
        if (Core._lastAmmoId and Core._lastAmmoSlot) then
            local c, _ = _findAmmoStack(Core._lastAmmoId);
            if (c and Core._lastAmmoName) then
                local ok = pcall(function()
                    gFunc.EquipSet({ [Core._lastAmmoSlot] = Core._lastAmmoName });
                end);
                if (ok) then Core._nextRangeAt = now + 1.0; return; end
            end
        end
        -- Nothing left.  15-second grace period so a HandleDefault
        -- clobber doesn't kill the toggle on the first frame.  Silent
        -- disable after the grace -- user runs 'status' to see why.
        Core._outOfAmmoSince = Core._outOfAmmoSince or now;
        if (now - Core._outOfAmmoSince > 15) then
            Core.rangeShoot = false;
            Core._outOfAmmoSince = nil;
        end
        Core._nextRangeAt = now + 2.0;
        return;
    end
    Core._outOfAmmoSince = nil;    -- reset grace timer whenever we see ammo

    -- Remember what we're shooting so refresh works later.
    Core._lastAmmoId   = cur.Id;
    Core._lastAmmoName = cur.Name;
    Core._lastAmmoSlot = slot;

    -- Mob target gate.
    if (not Core.hasValidMobTarget()) then return; end
    Core._nextRangeAt = now + RANGE_INTERVAL;
    Core.auto('/ra <t>');
end

-- /lac fwd rng on|off|toggle|status  (silent)
local function handleRangeCmd(args)
    if (#args < 1 or (args[1] or ''):lower() ~= 'rng') then return false; end
    local arg = (args[2] or 'toggle'):lower();
    -- Fully silent snapshot.  No echoes on success OR failure -- user
    -- runs /lac fwd rng status if they want to know why toggle didn't
    -- stick.  Toggle-on sets rangeShoot=true only if the loadout is
    -- actually usable.
    local function snapshot()
        local cur, slot = Core.currentAmmo();
        if (cur) then
            Core._lastAmmoId = cur.Id;
            Core._lastAmmoName = cur.Name;
            Core._lastAmmoSlot = slot;
            return;
        end
        local range = _slotItem(SLOT_RANGE);
        if (not range) then Core.rangeShoot = false; return; end
        local wr = _itemRes(range.Id);
        if (not wr) then Core.rangeShoot = false; return; end
        if (wr.Skill == SKILL_ARCHERY or wr.Skill == SKILL_MARKSMANSHIP) then
            local name, id = Core.findCompatibleAmmo(wr.Skill);
            if (name) then
                pcall(function() gFunc.EquipSet({ Ammo = name }); end);
                Core._lastAmmoId   = id;
                Core._lastAmmoName = name;
                Core._lastAmmoSlot = 'Ammo';
                return;
            end
            Core.rangeShoot = false;   -- no arrows/bullets -- silent off
            return;
        end
        if (wr.Skill == SKILL_THROWING) then
            if ((range.Count or 1) == 1) then return; end  -- returning-thrower
            Core._lastAmmoId   = range.Id;
            Core._lastAmmoName = (wr.Name and wr.Name[1]) or '?';
            Core._lastAmmoSlot = 'Range';
            return;
        end
        Core.rangeShoot = false;   -- not a ranged weapon -- silent off
    end
    if (arg == 'on') then
        Core.rangeShoot = true; Core._nextRangeAt = 0; snapshot();
    elseif (arg == 'off') then
        Core.rangeShoot = false;
    elseif (arg == 'toggle' or arg == 't') then
        Core.rangeShoot = not Core.rangeShoot;
        Core._nextRangeAt = 0;
        if (Core.rangeShoot) then snapshot(); end
    elseif (arg == 'status' or arg == '?') then
        local thrower = Core.isReturningThrower();
        Core.echo('rng=%s  mode=%s  last-ammo=%s in %s',
            tostring(Core.rangeShoot),
            thrower and 'returning-thrower' or 'consumable',
            tostring(Core._lastAmmoName),
            tostring(Core._lastAmmoSlot));
        -- Live introspection to explain what Core sees RIGHT NOW.
        local range = _slotItem(SLOT_RANGE);
        local ammo  = _slotItem(SLOT_AMMO);
        local rName = (range and _itemRes(range.Id) and _itemRes(range.Id).Name and _itemRes(range.Id).Name[1]) or 'empty';
        local aName = (ammo  and _itemRes(ammo.Id)  and _itemRes(ammo.Id).Name  and _itemRes(ammo.Id).Name[1])  or 'empty';
        local rSkill = range and _itemRes(range.Id) and _itemRes(range.Id).Skill or nil;
        Core.echo('   Range: %s (skill=%s)  Ammo: %s', rName, tostring(rSkill), aName);
        local cur, slot = Core.currentAmmo();
        Core.echo('   currentAmmo now: %s in %s', cur and cur.Name or 'nil', tostring(slot));
        -- Target gate -- most common reason /ra doesn't fire.
        local tgt = (pcall(gData.GetTarget) and gData.GetTarget()) or nil;
        local idx = tgt and tgt.Index or nil;
        Core.echo('   target.Index=%s  hasValidMobTarget=%s',
            tostring(idx), tostring(Core.hasValidMobTarget()));
    end
    return true;
end

-- /lac fwd autosird on|off|status  (silent toggle -- same macro ergonomics
-- as /lac fwd train toggle).  Lets the user disable auto-SIRD without
-- editing the file.
local function handleAutoSirdCmd(args)
    if (#args < 1 or (args[1] or ''):lower() ~= 'autosird') then return false; end
    local arg = (args[2] or 'toggle'):lower();
    if (arg == 'on') then
        Core.autoSird = true;
    elseif (arg == 'off') then
        Core.autoSird = false;
    elseif (arg == 'toggle' or arg == 't') then
        Core.autoSird = not Core.autoSird;
    elseif (arg == 'status' or arg == '?') then
        Core.echo('interruption gear while casting: %s', Core.autoSird and 'on' or 'off');
    end
    return true;
end

-- Splice into Core.handleCommand: run hidden handlers before Sub/base.
local _origHandle = Core.handleCommand;
Core.handleCommand = function(args)
    if (handleTrainCmd(args))    then return true; end
    if (handleAutoSirdCmd(args)) then return true; end
    if (handleRangeCmd(args))    then return true; end
    return _origHandle(args);
end

-- ===========================================================================
-- sets.Resting: a job's own pieces while resting.  HP and MP recovery gear is
-- found and added for every job in Core.install, see REST_MP_GEAR below.
-- ===========================================================================
function Core.applyResting(sets, mode)
    if (sets and sets.Resting) then gFunc.EquipSet(sets.Resting); end
end

-- ===========================================================================
-- Stat-boost midcast templates (era-75, 2026-11-30).
-- Phoenix magic.lua anchors the math:
--   Cure  = ((MND/2) + (VIT/4) + HealingSkill - basepower) / divisor + ...
--           then * (1 + CurePot[cap50] + CurePotII[cap30]) * day/weather * ...
--   Nuke  = (dINT * fTP * elementalBonuses) -- INT dominates the magic portion
--   Song  = CHR + Singing + instrument skill -> potency
--
-- Use Core.layer(Core.STAT_MND, <per-spell overlay>) in your sets.Midcast.
-- LAC silently skips missing items; aspirational slots are safe.
-- ===========================================================================

-- +MND / Cure Potency set (healing magic)
--   Phalaina Locket   (ENM-72)  Cure Potency +5%
--   Melody Earring +1 (lvl 60)  MND+
--   Magnetic Earring  (lvl 45)  MND+3
--   Alb Cornette      (lvl 50)  MND+3 CHR+3 Enhancing skill +2
--   Cleric's Mitts    (lvl 54)  MND+3 Healing skill +2 (AF)
--   Nexus Cape        (lvl 75)  Cure Potency +4%
--   Cleric's Belt     (lvl 55)  Enhancing +3 Healing +3 CHR+1
--   Cleric's Pantaloons (lvl 70) Cure Potency +5% (AF+1)
--   Herald's Gaiters  (lvl 74)  MND+5 CHR+5
--   Ether Ring        (lvl 54)  MP recovered while healing (idle)
--   Tamas Ring        (lvl 28)  DEX/INT/MND/CHR+5 all-stat
Core.STAT_MND = {
    Head  = "Alb Cornette",
    Neck  = "Phalaina Locket",       -- Cure Potency +5
    Ear1  = "Magnetic Earring",      -- MND+3
    Ear2  = "Melody Earring +1",     -- MND+3 while healing
    Body  = "Cleric's Briault",      -- MND+3 Divine skill+5
    Hands = "Cleric's Mitts",        -- MND+3 Healing+2
    Ring1 = "Tamas Ring",            -- all stats +5
    Ring2 = "Ether Ring",            -- MP refund on heal (idle utility)
    Back  = "Nexus Cape",            -- Cure Potency +4
    Waist = "Cleric's Belt",         -- Enh+3 Healing+3
    Legs  = "Cleric's Pantaloons",   -- Cure Potency +5
    Feet  = "Herald's Gaiters",      -- MND+5
};

-- +INT / Magic Attack set (elemental/dark nukes, enfeeble macc flank)
--   Hashishin Kavuk    (lvl 73)  INT+5 MACC+5 (WoTG BLM AF3)
--   Elemental Torque   (lvl 60)  INT+5 MND+5
--   Moldavite Earring  (lvl 60)  MATT+4
--   Hecate's Earring   (lvl 71)  Elemental skill +5 MATT+2
--   Igqira Weskit      (lvl 60)  MATT+5 INT+3  (ENM drop)
--   Hashishin Bazubands(lvl 73)  INT+5 MACC+5
--   Snow Ring          (lvl 24)  INT+2
--   Icesoul Ring       (lvl 68)  INT+3 Ice MAB (bursty swap)
--   Omniscient Ring    (lvl 71)  INT+5
--   Smilodon Mantle    (lvl 68)  DEX+2 INT+2 (ToAU)
--   Elemental Obi      (lvl 68)  +10 INT on matching day/weather (big)
--   Hashishin Tayt     (lvl 73)  INT+5 MACC+5
--   Mahatma Houseaux   (lvl 71)  INT+3 (ENM relic feet)
Core.STAT_INT = {
    Head  = "Hashishin Kavuk",
    Neck  = "Elemental Torque",
    Ear1  = "Moldavite Earring",
    Ear2  = "Hecate's Earring",
    Body  = "Igqira Weskit",
    Hands = "Hashishin Bazubands",
    Ring1 = "Snow Ring",
    Ring2 = "Icesoul Ring",
    Back  = "Smilodon Mantle",
    -- Waist deliberately omitted -- Core.resolveMidcast auto-overlays the
    -- element-specific obi (Karin/Hyorin/etc.) when day OR weather matches.
    -- Off-day the waist slot keeps whatever idle resolved to (Sacro Cord etc.).
    Legs  = "Hashishin Tayt",
    Feet  = "Mahatma Houseaux",
};

-- +CHR / Song set (BRD singing).
--   Bard's Roundlet   (lvl 56 BRD AF) Singing +5, Wind +10, CHR+3
--   Aoidos' Calot     (lvl 75 BRD relic)  CHR+5 Singing+ (if owned; AF dominant at 36)
--   Musical Earring   (lvl 40)  CHR+2 Singing skill+1
--   Loquac. Earring   (lvl 50)  FastCast+2 (pre-swap tail)
--   Bard's Jstcorps   (lvl 56 BRD AF) Singing+10 CHR+5
--   Bard's Cuffs      (lvl 52 BRD AF) CHR+5
--   Chanter's Torque  (lvl 40)  Singing +4
--   Corsette +1       (lvl 25)  CHR+5
--   Bard's Cannions   (lvl 54 BRD AF) Precast song+5
--   Bard's Slippers   (lvl 50 BRD AF) Nightingale/Troubadour +recast reduction
Core.STAT_CHR = {
    Head  = "Bard's Roundlet",       -- Singing+5
    Neck  = "Chanter's Torque",      -- Singing+4
    Ear1  = "Musical Earring",       -- CHR+2 Singing+1
    Ear2  = "Loquac. Earring",       -- FC tail
    Body  = "Bard's Jstcorps",       -- Singing+10 CHR+5
    Hands = "Bard's Cuffs",          -- CHR+5
    Ring1 = "Tamas Ring",            -- CHR+5
    Ring2 = "Star Ring",             -- INT+MND no CHR, fallback
    Back  = "Rainbow Cape",          -- all stats +2
    Waist = "Corsette +1",           -- CHR+5
    Legs  = "Bard's Cannions",       -- Song precast +5
    Feet  = "Bard's Slippers",       -- Nightingale/Troubadour
};

-- ===========================================================================
-- Plugin helpers (2026-12-01).
-- NoBlink stops the "destroy + rebuild actor" cycle that fires on every
-- gear swap -- without it, a profile that swaps MP-rest -> precast ->
-- midcast -> idle looks like a strobe light.  The plugin check uses
-- Ashita's IPluginManager:IsLoaded(name) (verified in Phoenix SDK
-- annotations/SDK/IPluginManager.lua).
-- ===========================================================================
function Core.isPluginLoaded(name)
    if (not name) then return false; end
    local okM, mgr = pcall(function()
        return AshitaCore:GetPluginManager();
    end);
    if (not okM or not mgr) then return false; end
    local okL, loaded = pcall(function() return mgr:IsLoaded(name); end);
    return okL and loaded == true;
end

-- Loads a plugin only when Core.autoLoadPlugins is true.  Off since v4.0.1:
-- your startup script decides which plugins run, and a plugin you took out
-- of it must stay out.
Core.autoLoadPlugins = false;
function Core.ensurePlugin(name)
    if (not name) then return; end
    if (Core.isPluginLoaded(name)) then return true; end
    if (not Core.autoLoadPlugins) then return false; end
    -- Queue the load command; Ashita treats /load as a plugin loader at the
    -- top-level command handler.  Silent -- we don't want OnLoad spam.
    local okQ, chat = pcall(function() return AshitaCore:GetChatManager(); end);
    if (okQ and chat) then
        pcall(function() chat:QueueCommand(1, '/load ' .. name); end);
    end
    return false;
end

-- Bundled profile OnLoad: common work every job does.  Each job's OnLoad
-- calls this once; everything after is job-specific (trainer register,
-- debug echo, etc.).
--   gSettings.AllowAddSet toggle (LAC universally needs this)
--   NoBlink pull-in, only with Core.autoLoadPlugins on
function Core.onProfileLoad()
    pcall(function() gSettings.AllowAddSet = true; end);
    Core.ensurePlugin('NoBlink');
end

-- Phoenix weaponskills.lua: WSC = sum of per-WS stat weights (str_wsc,
-- dex_wsc, etc.) + attacker:getMod(STR)/DEX/..., then multiplied by fTP
-- and PDIF.  Gear that pumps the dominant stat WINS -- usually by a lot.
--
-- Jobs set sets.WS.Default once (base ATT/ACC/STR frame).  Core.resolveWS
-- auto-layers one of these templates based on Core.wsDStat(wsName).  No
-- more hand-rolling 20 WS overlays per job.
--
-- Named overlays (sets.WS["Raging Fists"]) still win -- they layer LAST.
-- ===========================================================================

-- +STR WS overlay.  Most Phoenix melee WSes are STR-dominant.
--   Rajas Ring         (lvl 72, ToAU NM)   STR+5
--   Flame Ring         (lvl 30)            STR+3 Fire-element ATT
--   Warwolf Belt       (lvl 60)            STR+5
--   Chivalrous Chain   (lvl 50)            STR+1 ATT+3
--   Brutal Earring     (lvl 70 ENM)        Double Attack +5%
--   Byakko's Haidate   (lvl 72, HNM)       STR+10 ATT+14 Haste
--   Amemet Mantle +1   (lvl 60)            STR+2 ATT+10
--   Cerberus Mantle    (lvl 73)            ATT+10 (generic WS back)
Core.WS_STR = {
    Neck  = "Chivalrous Chain",
    Ear1  = "Brutal Earring",
    Ring1 = "Rajas Ring",
    Ring2 = "Flame Ring",
    Back  = "Cerberus Mantle",
    Waist = "Warwolf Belt",
    Legs  = "Byakko's Haidate",
};

-- +DEX WS overlay.  Multi-hit DEX WSes (Blade: Shun, Dancing Edge,
-- Evisceration) crit more with DEX AND benefit from DA/TA.
--   Peacock Charm      (lvl 40)            ACC+15 DEX+4
--   Optical Hat        (lvl 52, Papyrus)   ACC+10 DEX+5
--   Toreador's Ring    (lvl 45)            DEX+4
--   Enkidu's Subligar  (lvl 73)            DEX+4 ATT+10
--   Woodsman Ring      (lvl 71)            ACC+5 DEX+3
Core.WS_DEX = {
    Head  = "Optical Hat",
    Neck  = "Peacock Charm",
    Ear1  = "Brutal Earring",
    Ring1 = "Rajas Ring",
    Ring2 = "Toreador's Ring",
    Back  = "Amemet Mantle +1",
    Waist = "Swift Belt",
    Legs  = "Enkidu's Subligar",
};

-- +VIT WS overlay.  Howling Fist, Shoulder Tackle, Steel Cyclone VIT portion.
--   Adaman Celata      (lvl 56)            VIT+2 DEF+
--   Haubergeon         (lvl 59)            VIT+5 ATT+20 ACC+10
--   Alkyoneus's Bracelets (lvl 73)         VIT+4 ATT+
--   Guardian's Earring (lvl 60)            VIT+2
--   Minuet Earring was fake; dropped.
Core.WS_VIT = {
    Head  = "Adaman Celata",
    Body  = "Haubergeon",
    Hands = "Alkyoneus's Bracelets",
    Ring1 = "Flame Ring",
    Ring2 = "Rajas Ring",
    Waist = "Warwolf Belt",
    Legs  = "Byakko's Haidate",
};

-- +AGI WS overlay.  Ranged WSes (Sidewinder, Last Stand) + Blade: Hi + Cyclone.
--   Hunter's Jerkin    (lvl 57, RNG AF)    AGI+5 Ranged ACC+5
--   Sniper's Ring      (lvl 40)            ACC+5
--   Enkidu's Mittens   (lvl 73)            AGI+4 Ranged ATT+
--   Adventurer's Mantle (if owned)         AGI+
Core.WS_AGI = {
    Head  = "Optical Hat",
    Neck  = "Peacock Amulet",
    Ear1  = "Volley Earring",
    Ear2  = "Merman's Earring",
    Body  = "Hunter's Jerkin",
    Hands = "Enkidu's Mittens",
    Ring1 = "Rajas Ring",
    Ring2 = "Sniper's Ring",
    Back  = "Amemet Mantle +1",
    Waist = "Swift Belt",
    Legs  = "Enkidu's Subligar",
    Feet  = "Enkidu's Leggings",
};

-- +INT WS overlay.  Magic WSes (Shell Crusher, Full Swing) -- reuse
-- midcast INT template directly; it's the same gear.
Core.WS_INT = Core.STAT_INT;

-- +MND WS overlay.  Shining Blade / Seraph Blade / Hexa Strike / Black Halo.
-- Reuse midcast MND template since Phoenix routes magic-WS dStat through
-- the same stat read.
Core.WS_MND = Core.STAT_MND;

-- +CHR WS overlay.  Shadowstitch is the main CHR-weighted WS; BRD WSes
-- (Death Blossom, etc.) don't scale CHR.  Reuse midcast CHR template.
Core.WS_CHR = Core.STAT_CHR;

-- ===========================================================================
-- Environmental / weather-aware overlays (era-75, 2026-12-01).
-- Phoenix magic.lua: xi.spells.damage.calculateDayAndWeather multiplies
-- the dmg by ~1.10 on element-matched DAY, ~1.10 on element-matched WEATHER,
-- ~1.25 on double weather (Firestorm II etc).  Opposing day/weather flips
-- the sign.  Cure benefits too (Light day / Clear weather).
--
-- The BIG gear wins on a matched day/weather:
--   Elemental Obis (Karin/Hyorin/etc) -- +10 MAB and Cure Potency when
--     the day or weather matches the element.  Only active in the window.
--   Element staves -- +15% dmg of their element (BLM already swaps Main).
--   Zodiac Ring -- static MACC+5 (doesn't need day/weather, but fits here).
--
-- Core.elementOverlay(elem) returns the overlay to layer.  Core.resolveMidcast
-- auto-applies it when the spell's element matches day or weather.
-- ===========================================================================

Core._ELEMENTAL_OBI = {
    Fire      = "Karin Obi",
    Ice       = "Hyorin Obi",
    Wind      = "Furin Obi",
    Earth     = "Dorin Obi",
    Lightning = "Rairin Obi",
    Water     = "Suirin Obi",
    Light     = "Korin Obi",
    Dark      = "Anrin Obi",
};

Core._ELEMENTAL_STAFF = {
    Fire      = "Fire Staff",
    Ice       = "Ice Staff",
    Wind      = "Wind Staff",
    Earth     = "Earth Staff",
    Lightning = "Thunder Staff",
    Water     = "Water Staff",
    Light     = "Light Staff",
    Dark      = "Dark Staff",
};

function Core.elementalObi(elem)   return elem and Core._ELEMENTAL_OBI[elem];   end
function Core.elementalStaff(elem) return elem and Core._ELEMENTAL_STAFF[elem]; end

-- Returns true if the day OR weather currently matches the given element.
-- Jobs can use this directly if they want to gate a bigger overlay than
-- just the obi.
function Core.elementMatchesEnv(elem)
    if (not elem) then return false; end
    return Core.dayElement() == elem or Core.weatherElement() == elem;
end

-- Overlay table for a given element, pre-filled with the obi.  Jobs can
-- extend with { Main = Core.elementalStaff(elem) } etc. per job.
function Core.elementOverlay(elem)
    if (not elem) then return {}; end
    local out = {};
    local obi = Core.elementalObi(elem);
    if (obi) then out.Waist = obi; end
    return out;
end

-- ---------------------------------------------------------------------------
-- Enhance Core.resolveMidcast with automatic element-day/weather overlay.
-- Wrapped around the original resolveMidcast so it stays additive.
-- ---------------------------------------------------------------------------
local _origResolveMidcast = Core.resolveMidcast;
Core.resolveMidcast = function(sets, spell)
    local set = _origResolveMidcast(sets, spell);
    if (not spell) then return set; end
    local elem = spell.Element;
    -- For Cure/Cura/Curaga/etc. Phoenix magic.lua uses the spell's element
    -- in calculateDayAndWeather.  Divine/Healing spells read as 'Light' on
    -- Phoenix, but LAC sometimes exposes nil -- infer Light for Cure names.
    if ((not elem or elem == '') and spell.Name) then
        local n = spell.Name;
        if (n:find('Cure') or n:find('Cura') or n:find('Banish') or n:find('Holy')) then
            elem = 'Light';
        elseif (n:find('Drain') or n:find('Aspir') or n:find('Absorb') or n:find('Bio')) then
            elem = 'Dark';
        end
    end
    -- Only overlay when day OR weather matches -- otherwise obi is dead.
    if (elem and Core.elementMatchesEnv(elem)) then
        set = Core.layerWorn(set, Core.elementOverlay(elem));
    end
    return set;
end

-- ===========================================================================
-- Core.install: shared Sneak / Mount / ranged / claim behavior (v3.1.0).
--
-- Every job file ends with one line:
--     Core.install(profile, sets);
--     return profile;
-- It wraps the handlers the engine really calls (HandleDefault, HandleMidcast,
-- HandleItem, HandleAbility, HandleMidshot, OnLoad, OnUnload).  The job's own
-- handler always runs first, then the shared gear is layered on top.
-- ===========================================================================

-- Buff check by status id.
function Core.buffActive(id)
    local ok, count = pcall(gData.GetBuffCount, id);
    return ok and (count or 0) > 0;
end

local BUFF_MOUNTED = 252;
local BUFF_COSTUME, BUFF_COSTUME2 = 127, 585;
local SPELL_SNEAK  = 137;

-- Worn only while a Sneak effect is landing, so movement feet stay on after.
Core.OVERLAY_SNEAK = { Feet = "Dream Boots +1" };

-- ---------------------------------------------------------------------------
-- Pick the best piece you own.  Lists are item ids, best first.  Ids avoid
-- the client's abbreviated names (Omn. Ring, Pup. Tobe, ...).
-- ---------------------------------------------------------------------------
local BAG_NAMES = { [0]='Inventory', 'Safe', 'Storage', 'Temporary', 'Locker', 'Satchel', 'Sack', 'Case',
    'Wardrobe', 'Safe2', 'Wardrobe2', 'Wardrobe3', 'Wardrobe4', 'Wardrobe5', 'Wardrobe6', 'Wardrobe7', 'Wardrobe8' };
local EQUIP_CONTAINERS = { 0, 8, 10, 11, 12, 13, 14, 15, 16 };
local _owned, _ownedAt = nil, 0;

local function ownedItems()
    if (_owned and (os.clock() - _ownedAt) < 30) then return _owned; end
    _owned, _ownedAt = {}, os.clock();
    local inv = AshitaCore:GetMemoryManager():GetInventory();
    for _, c in ipairs(EQUIP_CONTAINERS) do
        if (gData.GetContainerAvailable(c)) then
            for i = 1, gData.GetContainerMax(c) do
                local it = inv:GetContainerItem(c, i);
                if (it and it.Id > 0 and it.Count > 0) then _owned[it.Id] = (_owned[it.Id] or 0) + 1; end
            end
        end
    end
    return _owned;
end

-- Returns (name, resource) for the first owned item this job can wear.
function Core.bestOwned(ids, skip)
    local owned  = ownedItems();
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    local job, level = player:GetMainJob(), player:GetMainJobLevel();
    for _, id in ipairs(ids) do
        if (owned[id] and id ~= skip) then
            local res = AshitaCore:GetResourceManager():GetItemById(id);
            if (res and level >= res.Level and bit.band(res.Jobs, math.pow(2, job)) ~= 0) then
                return (res.Name[1]:gsub('%z.*$', '')), res, id;
            end
        end
    end
    return nil;
end

-- ---------------------------------------------------------------------------
-- Skip gear you cannot wear right now (not owned, wrong job, too high level),
-- so a wish-list piece never blocks a piece you do have.  A slot may also be
-- a list, best first:   Head = { "Optical Hat", "Empress Hairpin" }
-- ---------------------------------------------------------------------------
local _wear, _wearKey = nil, nil;

local function wearableItems()
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    local job    = player:GetMainJob();
    -- Synced or capped level, not the real one.  Phoenix lets you wear gear
    -- above a sync or cap, but its stats are cut to almost nothing.
    local level  = player:GetMainJobLevel();
    local owned = ownedItems();
    local key   = string.format('%d/%d/%s', job, level, tostring(_ownedAt));
    if (_wearKey == key) then return _wear; end
    _wear, _wearKey = {}, key;
    for id, count in pairs(owned) do
        local res = AshitaCore:GetResourceManager():GetItemById(id);
        if (res and level >= res.Level and bit.band(res.Jobs, math.pow(2, job)) ~= 0) then
            _wear[res.Name[1]:gsub('%z.*$', ''):lower()] = count;
        end
    end
    return _wear;
end

function Core.wearable(set)
    if (type(set) ~= 'table') then return set; end
    local wear   = wearableItems();
    local loaded = (next(ownedItems()) ~= nil);   -- false right after login
    local out, used, lists = {}, {}, {};
    for slot, item in pairs(set) do
        if (type(item) == 'string') then
            local name = item:lower();
            if (not loaded or wear[name] or name == 'remove' or name == 'displaced') then
                out[slot]  = item;
                used[name] = (used[name] or 0) + 1;
            end
        elseif (type(item) == 'table' and item[1] ~= nil) then
            lists[#lists + 1] = slot;
        else
            out[slot] = item;
        end
    end
    table.sort(lists);
    for _, slot in ipairs(lists) do
        for _, item in ipairs(set[slot]) do
            local name = item:lower();
            if ((wear[name] or 0) > (used[name] or 0)) then
                out[slot]  = item;
                used[name] = (used[name] or 0) + 1;
                break;
            end
        end
    end
    return out;
end

-- Core.layer for resolvers: a layer only counts for what you can wear.
function Core.layerWorn(...)
    local layers = {};
    for i = 1, select('#', ...) do layers[#layers + 1] = Core.wearable((select(i, ...))) or {}; end
    return Core.layer(unpack(layers));
end

local function buildSet(slots)
    local set = {};
    for slot, ids in pairs(slots) do
        if (slot == 'Ring') then
            local first, _, id = Core.bestOwned(ids);
            set.Ring1 = first;
            if (id) then set.Ring2 = Core.bestOwned(ids, id); end
        else
            set[slot] = Core.bestOwned(ids);
        end
    end
    return set;
end

-- Ranged accuracy first, then AGI and ranged attack.  Used by jobs that do
-- not define their own sets.Midshot.
local RANGED_GEAR = {
    Head  = { 13915, 16126, 16159, 16157, 13867, 15230, 12469, 16069 },
    Neck  = { 13056, 15515, 15516, 15517, 13128, 13165, 13117, 15531, 13123 },
    Body  = { 14550, 14512, 14540, 12648, 14530, 15099, 14539, 14569 },
    Hands = { 14902, 12690, 14059, 14058, 14943, 14959, 14940, 14944, 12678, 13973 },
    Ring  = { 13556, 14627, 13460, 15789, 13504, 13467, 15549, 15788, 13455, 13513, 15809, 13281, 13503, 13458 },
    Back  = { 15476, 16250, 16236, 16221, 11541, 16235, 16237, 13694, 13646, 15491 },
    Waist = { 15876, 15920, 15879, 15911, 15886, 15945, 15888 },
    Legs  = { 14307, 14226, 12879, 15573, 15590, 16344, 15127, 15387 },
    Feet  = { 15661, 12934, 11364, 15715, 15744, 15335, 15694 },
};

-- Only rings and one earring, so the shot keeps its accuracy pieces.
local PROC_GEAR = {
    INT = {
        Ring = { 11633, 13306, 14619, 14640, 15798, 13539, 14610, 13450, 13285, 13531, 14602, 14685, 15777, 13486, 13284 },
        Ear1 = { 14741, 13409, 14714, 14728, 14802, 14795, 14721 },
    },
    MND = {
        Ring = { 11632, 13308, 14621, 15806, 14632, 15797, 13541, 14612, 13452, 15805, 13283, 13533, 14604, 14686, 15777 },
        Ear1 = { 15992, 16012, 13411, 14716, 15991, 15962, 14799 },
    },
};

-- Stat each ammo's additional effect uses on Phoenix.  Debuff bolts resist
-- against INT (additional_effects.lua), the rest have their own item script.
local AMMO_ELEMENT = { [18151] = 'Dark', [18153] = 'Light' };   -- Bloody, Holy: day and weather count
local AMMO_STAT = {
    [18148] = 'INT', -- Acid Bolt
    [18149] = 'INT', -- Sleep Bolt
    [18150] = 'INT', -- Blind Bolt
    [18151] = 'INT', -- Bloody Bolt
    [18152] = 'INT', -- Venom Bolt
    [18153] = 'MND', -- Holy Bolt
    [18159] = 'INT', -- Demon Arrow
    [18698] = 'INT', -- Water Arrow
    [18699] = 'INT', -- Earth Arrow
    [18700] = 'INT', -- Wind Arrow
};

-- ---------------------------------------------------------------------------
-- /lac fwd ammo <word>   use that ammo: acid, bloody, sleep, holy, venom, ...
-- /lac fwd ammo          next kind you carry
-- /lac fwd ammo off      stop choosing ammo
-- The choice stays on until you change it.  Only ammo that fits the equipped
-- weapon is offered: the wrong kind would take the weapon off and reset TP.
-- ---------------------------------------------------------------------------
local GUNS    = {
    [17210]=1, [17222]=1, [17248]=1, [17249]=1, [17250]=1, [17251]=1, [17253]=1, [17254]=1,
    [17255]=1, [17256]=1, [17257]=1, [17258]=1, [17259]=1, [17260]=1, [17261]=1, [17262]=1,
    [17263]=1, [17264]=1, [17265]=1, [17266]=1, [17267]=1, [17268]=1, [17269]=1, [17270]=1,
    [17271]=1, [17272]=1, [17273]=1, [17274]=1, [17275]=1, [17276]=1, [17278]=1, [17300]=1,
    [17312]=1, [17340]=1, [17341]=1, [17343]=1, [18146]=1, [18160]=1, [18195]=1, [18235]=1,
    [18332]=1, [18333]=1, [18334]=1, [18335]=1, [18336]=1, [18337]=1, [18649]=1, [18663]=1,
    [18677]=1, [18686]=1, [18687]=1, [18702]=1, [18703]=1, [18704]=1, [18705]=1, [18706]=1,
    [18710]=1, [18711]=1, [18713]=1, [18715]=1, [18716]=1, [18720]=1, [18723]=1, [18727]=1,
    [18737]=1, [18937]=1, [18938]=1, [18939]=1, [18940]=1, [18987]=1, [19007]=1, [19076]=1,
    [19096]=1, [19180]=1, [19184]=1, [19191]=1, [19192]=1, [19198]=1, [19199]=1, [19201]=1,
    [19206]=1, [19207]=1, [19217]=1, [19218]=1, [19221]=1, [19224]=1, [19225]=1, [19226]=1,
    [19227]=1, [19228]=1, [19229]=1, [19234]=1, [19235]=1, [19236]=1, [19267]=1, [19268]=1,
    [19392]=1, [19393]=1, [19394]=1, [19395]=1, [19396]=1, [19410]=1, [19469]=1, [19530]=1,
    [19531]=1, [19532]=1, [19533]=1, [19547]=1, [19608]=1, [19609]=1, [19610]=1, [19611]=1,
    [19628]=1, [19645]=1, [19706]=1, [19707]=1, [19708]=1, [19709]=1, [19726]=1, [19731]=1,
    [19732]=1, [19735]=1, [19736]=1, [19740]=1, [19741]=1, [19742]=1, [19743]=1, [19744]=1,
    [19758]=1, [19802]=1, [19803]=1, [19818]=1, [19835]=1, [19851]=1, [19866]=1, [19944]=1,
    [19945]=1, [19946]=1, [19947]=1, [19964]=1, [21260]=1, [21261]=1, [21262]=1, [21263]=1,
    [21264]=1, [21265]=1, [21267]=1, [21268]=1, [21269]=1, [21272]=1, [21273]=1, [21274]=1,
    [21275]=1, [21276]=1, [21277]=1, [21278]=1, [21279]=1, [21280]=1, [21281]=1, [21282]=1,
    [21283]=1, [21284]=1, [21285]=1, [21286]=1, [21287]=1, [21288]=1, [21289]=1, [21290]=1,
    [21291]=1, [21292]=1, [21293]=1, [21294]=1, [21296]=1, [21325]=1, [21326]=1, [21327]=1,
    [21328]=1, [21329]=1, [21330]=1, [21331]=1, [21332]=1, [21333]=1, [21334]=1, [21335]=1,
    [21336]=1, [21337]=1, [21338]=1, [21339]=1, [21476]=1, [21482]=1, [21483]=1, [21484]=1,
    [21485]=1, [22134]=1, [22135]=1, [22136]=1, [22140]=1, [22141]=1, [22142]=1, [22143]=1,
    [22153]=1, [22154]=1,
};      -- guns and bullets
local CANNONS = { [17252]=1, [17342]=1, [18147]=1, [18255]=1, };   -- culverins and shells

local function ammoKind(res)
    if (not res) then return nil; end
    if (res.Skill == 25) then return 'arrow'; end
    if (res.Skill ~= 26) then return nil; end
    if (GUNS[res.Id])    then return 'bullet'; end
    if (CANNONS[res.Id]) then return 'shell'; end
    return 'bolt';
end

Core.ammoChoice = nil;   -- { name, id, kind }

local function weaponKind()
    local range = gData.GetEquipment().Range;
    return range and ammoKind(range.Resource) or nil;
end

function Core.ammoReady()
    return Core.ammoChoice ~= nil and Core.ammoChoice.kind == weaponKind();
end

-- Ammo of one kind in every bag: wearable now, and where the rest is.
local function carriedAmmo(kind)
    local mm = AshitaCore:GetMemoryManager();
    local inv, player, rm = mm:GetInventory(), mm:GetPlayer(), AshitaCore:GetResourceManager();
    local job, level = player:GetMainJob(), player:GetMainJobLevel();
    local ready, away = {}, {};
    for bag = 0, 16 do
        local usable = false;
        for _, c in ipairs(EQUIP_CONTAINERS) do usable = usable or (c == bag); end
        for i = 1, gData.GetContainerMax(bag) do
            local it = inv:GetContainerItem(bag, i);
            local res = it and it.Id > 0 and it.Id ~= 65535 and it.Count > 0 and rm:GetItemById(it.Id) or nil;
            if (res and bit.band(res.Slots, 8) ~= 0 and ammoKind(res) == kind
                and level >= res.Level and bit.band(res.Jobs, math.pow(2, job)) ~= 0) then
                local list = usable and ready or away;
                list[it.Id] = list[it.Id] or { id = it.Id, name = (res.Name[1]:gsub('%z.*$', '')), kind = kind, count = 0, bag = bag };
                list[it.Id].count = list[it.Id].count + it.Count;
            end
        end
    end
    return ready, away;
end

local function findAmmo(list, word)
    for _, item in pairs(list) do
        if (item.name:lower():find(word, 1, true)) then return item; end
    end
    return nil;
end

local function handleAmmoCmd(args)
    if ((args[1] or ''):lower() ~= 'ammo') then return false; end
    local word = table.concat(args, ' ', 2):lower();
    if (word == 'off') then
        Core.ammoChoice = nil;
        Core.echo('ammo: off');
        return true;
    end
    local kind = weaponKind();
    if (not kind) then
        Core.echo('ammo: equip a bow, crossbow or gun first.');
        return true;
    end

    local ready, away = carriedAmmo(kind);
    local pick;
    if (word == '' or word == 'next') then
        local order = {};
        for _, item in pairs(ready) do order[#order + 1] = item; end
        table.sort(order, function(a, b) return a.name < b.name; end);
        pick = order[1];
        for i, item in ipairs(order) do
            if (Core.ammoChoice and item.id == Core.ammoChoice.id) then pick = order[(i % #order) + 1]; end
        end
        word = kind;
    else
        pick = findAmmo(ready, word);
    end
    if (not pick) then
        local stored = findAmmo(away, word);
        if (stored) then
            Core.echo('ammo: %s is in your %s. Move it to your inventory first.', stored.name, BAG_NAMES[stored.bag]);
        else
            Core.echo('ammo: no %s you can use with this weapon.', word);
        end
        return true;
    end
    Core.ammoChoice = pick;
    gFunc.ForceEquipSet({ Ammo = pick.name });
    Core.echo('ammo: %s (%d left)', pick.name, pick.count);
    return true;
end

local _ammoOrigHandle = Core.handleCommand;
Core.handleCommand = function(args)
    if (handleAmmoCmd(args)) then return true; end
    return _ammoOrigHandle(args);
end

-- Keeps the chosen ammo on, and says so once when it runs out.
local function keepAmmo()
    if (not Core.ammoReady()) then return; end
    local ammo = gData.GetEquipment().Ammo;
    if (ammo and ammo.Item.Id == Core.ammoChoice.id) then return; end
    if (carriedAmmo(Core.ammoChoice.kind)[Core.ammoChoice.id]) then
        gFunc.EquipSet({ Ammo = Core.ammoChoice.name });
    else
        Core.echo('ammo: out of %s.', Core.ammoChoice.name);
        Core.ammoChoice = nil;
    end
end

-- Extra gear for the shot being fired.  hasOwnSet: the job already equipped
-- its own Midshot set.  Per-job override: sets.AmmoINT / sets.AmmoMND.
-- Core.shotStat: set by jobs (RNG) that swap ammo inside HandleMidshot.
Core.shotStat = nil;
function Core.rangedOverlay(sets, hasOwnSet)
    local set = {};
    if (not hasOwnSet) then set = Core.layerWorn(sets.Midshot, buildSet(RANGED_GEAR)); end
    local ammo = gData.GetEquipment().Ammo;
    local id   = Core.ammoReady() and Core.ammoChoice.id or (ammo and ammo.Item.Id);
    local stat = AMMO_STAT[id] or (not Core.ammoChoice and Core.shotStat);
    if (stat) then
        set = Core.layerWorn(set, sets['Ammo' .. stat], buildSet(PROC_GEAR[stat]));
    end
    local element = AMMO_ELEMENT[id];
    if (element and Core.elementMatchesEnv(element)) then
        set = Core.layerWorn(set, Core.elementOverlay(element));
    end
    if (Core.ammoReady()) then set.Ammo = Core.ammoChoice.name; end
    return set;
end

-- ---------------------------------------------------------------------------
-- Sneak cast on you by someone else: spot the cast starting, wear the boots.
-- ---------------------------------------------------------------------------
Core._sneakUntil = 0;

local function onPacketIn(e)
    if (e.id ~= 0x28) then return; end
    if (ashita.bits.unpack_be(e.data_raw, 10, 2, 4) ~= 8) then return; end          -- spell start
    if (ashita.bits.unpack_be(e.data_raw, 10, 6, 16) == 28787) then return; end     -- interrupted
    if (ashita.bits.unpack_be(e.data_raw, 0, 213, 17) ~= SPELL_SNEAK) then return; end
    local me = AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0);
    if (ashita.bits.unpack_be(e.data_raw, 18, 6, 32) == me) then
        Core._sneakUntil = os.clock() + 5;
    end
end

-- ---------------------------------------------------------------------------
-- Manual swaps win.  When you equip something yourself (menu, /equip or an
-- in-game equip set), that slot is left alone until you start moving or
-- finish using that item, so warp and dispense gear can charge up.
-- ---------------------------------------------------------------------------
Core.ownWeapons = false;
local _held = {};   -- engine slot (1-16) -> { id = item id, still = bool, used = bool }

local function holdSlot(slot, container, index)
    if (slot < 1 or slot > 16) then return; end
    if (gState.Disabled[slot] and not _held[slot]) then return; end   -- you disabled it with /lac disable
    local id = 0;
    if (index > 0) then
        local item = AshitaCore:GetMemoryManager():GetInventory():GetContainerItem(container, index);
        id = item and item.Id or 0;
    end
    if (slot == 4 and Core.ammoChoice and id > 0) then   -- you picked other ammo: that is the choice now
        local res  = AshitaCore:GetResourceManager():GetItemById(id);
        local kind = ammoKind(res);
        Core.ammoChoice = kind and { id = id, name = (res.Name[1]:gsub('%z.*$', '')), kind = kind } or nil;
        if (kind) then
            Core.echo('ammo: %s', Core.ammoChoice.name);
            return;
        end
    end
    if (slot <= 2) then Core._restWeapons = nil; end
    if (slot <= 3) then Core.ownWeapons = true; end   -- your weapon choice wins over sets.Weapons
    _held[slot] = { id = id, still = false, used = false };
    gState.Disabled[slot] = true;
    local res = (id > 0) and AshitaCore:GetResourceManager():GetItemById(id) or nil;
    Core.echo('Holding %s (%s) until you move or use it.',
        res and res.Name[1]:gsub('%z.*$', '') or 'empty slot', gData.Constants.EquipSlotNames[slot]);
end

function Core.weaponHeld() return _held[1] ~= nil or _held[2] ~= nil; end

local function releaseSlot(slot)
    if (_held[slot] and _held[slot].used) then Core.ownWeapons = false; end   -- warp staff and the like are done
    _held[slot] = nil;
    gState.Disabled[slot] = false;
end

local function onPacketOut(e)
    if (e.injected) then return; end          -- swaps made by an addon, including this one
    if (e.id == 0x50) then
        holdSlot(e.data:byte(0x05 + 1) + 1, e.data:byte(0x06 + 1), e.data:byte(0x04 + 1));
    elseif (e.id == 0x51) then
        for i = 0, e.data:byte(0x04 + 1) - 1 do
            local at = 0x08 + (i * 4) + 1;
            holdSlot(e.data:byte(at + 1) + 1, e.data:byte(at + 2), e.data:byte(at));
        end
    end
end

-- Runs from HandleDefault, which the engine skips while an action is going,
-- so a used item is only released once its use has finished.
local function updateHeld()
    if (next(_held) == nil) then return; end
    local moving = gData.GetPlayer().IsMoving;
    for slot = 1, 16 do
        local held = _held[slot];
        if (held) then
            if (held.used or (moving and held.still)) then releaseSlot(slot);
            elseif (not moving) then held.still = true; end
        end
    end
end

-- ---------------------------------------------------------------------------
-- /lac fwd claim [item]: one key press, one throw at your current target.
-- Uses the first throwable you own that your job can equip.
-- ---------------------------------------------------------------------------
local THROWABLES = {
    17296, -- Pebble (WAR MNK WHM BLM THF DRK BST BRD RNG NIN DRG SMN)
    17307, -- Dart
    17308, -- Hawkeye
    17309, -- Pinwheel
    17297, -- Throwing Coin
    19202, -- Smart Grenade (all jobs, lvl 54)
    17280, -- Boomerang
    17290, -- Coarse Boomerang
    17284, -- Chakram
    18171, -- Platoon Disc
    18246, -- Rogetsurin
};
Core._throwAt = nil;

local function handleClaimCmd(args)
    if ((args[1] or ''):lower() ~= 'claim') then return false; end
    local name, slot = args[2], 'Ammo';
    if (not name) then
        local res;
        name, res = Core.bestOwned(THROWABLES);
        if (not name) then
            Core.echo('claim: nothing throwable for this job in your bags (Pebble, Dart, Smart Grenade, Chakram...).');
            return true;
        end
        if (bit.band(res.Slots, 4) ~= 0) then slot = 'Range'; end
    end
    if (not Core.hasValidMobTarget()) then
        Core.echo('claim: target the monster first.');
        return true;
    end
    -- The server refuses shots while resting or mounted.
    local wait = 0.7;
    if (gData.GetPlayer().Status == 'Resting') then Core.auto('/heal off'); wait = 2.0; end
    if (Core.buffActive(BUFF_MOUNTED)) then Core.auto('/dismount'); wait = 2.0; end
    -- A bow, instrument or Animator in Range blocks an Ammo-slot throw.
    local other = (slot == 'Ammo') and 'Range' or 'Ammo';
    gFunc.LockSet({ [slot] = name, [other] = 'remove' }, wait + 3);
    Core._throwAt = os.clock() + wait;
    return true;
end

local _claimOrigHandle = Core.handleCommand;
Core.handleCommand = function(args)
    if (handleClaimCmd(args)) then return true; end
    return _claimOrigHandle(args);
end

-- ---------------------------------------------------------------------------
-- Movement speed gear.  Ids and conditions are from the Phoenix item tables.
-- Speed pieces do not stack, only the fastest one counts, so one is enough.
-- ---------------------------------------------------------------------------
local SPEED_FEET = {
    15322, 27456,         -- Herald's Gaiters, Crier's Gaiters
    11379, 11380,         -- Hermes' Sandals, +1
    15715,                -- Skadi's Jambeaux
    14080, 15736,         -- Strider Boots, Trotter Boots
    10647, 10648,         -- Areion Boots, +1
};
local SPEED_LEGS    = { 14280, 14281 };        -- Crimson / Blood Cuisses
local SPEED_NIGHT   = { 14101 };               -- Ninja Kyahan, 18:00 to 6:00 (+24%)
local SPEED_DUSK    = { 15364 };               -- Ninja Kyahan +1, 17:00 to 7:00 (+24%)
local SPEED_EARTH   = { 14166, 14167 };        -- Desert Boots, earth weather
local SPEED_ASSAULT = { 15692 };               -- Storm Crackows, Assault only
local SPEED_NEWBIE  = { 11811 };               -- Destrier Beret, below lvl 31

local ASSAULT_ZONES = { [55]=true, [56]=true, [63]=true, [66]=true, [69]=true, [77]=true };

-- City zone -> aketon that gives citizens of that nation +12% speed there.
local CITY_AKETON = {};
for zone = 230, 233 do CITY_AKETON[zone] = { 14428 }; end   -- San d'Oria: Kingdom Aketon
for zone = 234, 237 do CITY_AKETON[zone] = { 14429 }; end   -- Bastok: Republic Aketon
for zone = 238, 242 do CITY_AKETON[zone] = { 14430 }; end   -- Windurst: Federation Aketon

function Core.speedSet()
    local zone = AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0);
    local env  = gData.GetEnvironment();
    local hour = env.Time or 12;
    local set  = {};

    if (hour >= 17 or hour < 7)  then set.Feet = Core.bestOwned(SPEED_DUSK); end
    if (not set.Feet and (hour >= 18 or hour < 6)) then set.Feet = Core.bestOwned(SPEED_NIGHT); end
    set.Feet = set.Feet or Core.bestOwned(SPEED_FEET);
    if (not set.Feet) then set.Legs = Core.bestOwned(SPEED_LEGS); end
    if (not set.Feet and not set.Legs) then
        if (env.WeatherElement == 'Earth') then set.Feet = Core.bestOwned(SPEED_EARTH); end
        if (not set.Feet and ASSAULT_ZONES[zone]) then set.Feet = Core.bestOwned(SPEED_ASSAULT); end
        if (not set.Feet and AshitaCore:GetMemoryManager():GetPlayer():GetMainJobLevel() < 31) then
            set.Head = Core.bestOwned(SPEED_NEWBIE);
        end
    end
    if (CITY_AKETON[zone]) then set.Body = Core.bestOwned(CITY_AKETON[zone]); end
    return set, CITY_AKETON[zone] ~= nil;
end

-- ---------------------------------------------------------------------------
-- Fishing: while a rod is equipped, wear every fishing skill piece you own.
-- Chocobo rental: riding time gear only counts at the moment you rent, so it
-- goes on when you target a stable keeper, not while riding.
-- Ids, best first.
-- ---------------------------------------------------------------------------
local FISHING_GEAR = {
    Neck  = { 10925 },                      -- Fisher's Torque
    Body  = { 11337, 13809, 13808 },        -- Fisherman's Smock, Angler's, Fisherman's
    Hands = { 14071, 14070 },
    Legs  = { 14293, 14292 },
    Feet  = { 14195, 14172, 14171 },        -- Waders, Angler's, Fisherman's
};
local RENTAL_GEAR = {
    Neck  = { 10924 },                      -- Chocobo Torque
    Body  = { 11321, 13811, 13810 },        -- Orange Race Silks, Rider's, Chocobo
    Hands = { 14073, 14072 },
    Legs  = { 14295, 14294 },
    Feet  = { 14174, 14173 },
};
local SKILL_FISHING = 48;
local STABLE_KEEPERS = {
    Amimi=1, Audee=1, Azette=1, Caffie=1, Camereine=1, Chauxnatte=1, Coumaine=1, Couvoullie=1,
    Dahaaba=1, Emoussine=1, Eulaclaire=1, Eulaphe=1, Fephita=1, Guinavie=1, Helmyre=1, Lidaise=1,
    Mairee=1, Marilleune=1, Melina=1, Meuneille=1, Milloure=1, Narsha=1, Orlaine=1, Paurelde=1,
    Plaiaude=1, Pucotte=1, Quelle=1, Sariale=1, Tielleque=1, Watisa=1, Yasmina=1,
};

local function situationSet()
    local range = gData.GetEquipment().Range;
    if (range and range.Resource and range.Resource.Skill == SKILL_FISHING) then return buildSet(FISHING_GEAR); end
    local target = gData.GetTarget();
    if (target and STABLE_KEEPERS[target.Name] and target.Distance < 10) then return buildSet(RENTAL_GEAR); end
    return nil;
end

-- ---------------------------------------------------------------------------
-- /lac fwd mygear: write every equippable item you own to
-- config/addons/luashitacast/my_gear.tsv.  Local file, never in the repo.
-- ---------------------------------------------------------------------------

local function handleMyGearCmd(args)
    if ((args[1] or ''):lower() ~= 'mygear') then return false; end
    local path = AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/my_gear.tsv';
    local file = io.open(path, 'w');
    if (not file) then Core.echo('mygear: could not write %s', path); return true; end

    local mm = AshitaCore:GetMemoryManager();
    local inv, player, rm = mm:GetInventory(), mm:GetPlayer(), AshitaCore:GetResourceManager();
    file:write('#levels');
    for job = 1, 20 do file:write(string.format('\t%d', player:GetJobLevel(job))); end
    file:write('\n#id\tname\tlevel\tslots\tjobs\tbag\tcount\n');

    local count = 0;
    for bag = 0, 16 do
        for i = 1, gData.GetContainerMax(bag) do
            local it = inv:GetContainerItem(bag, i);
            if (it and it.Id > 0 and it.Id ~= 65535 and it.Count > 0) then
                local res = rm:GetItemById(it.Id);
                if (res and bit.band(res.Flags, 0x800) ~= 0) then
                    file:write(string.format('%d\t%s\t%d\t%d\t%d\t%s\t%d\n', it.Id,
                        (res.Name[1]:gsub('%z.*$', '')), res.Level, res.Slots, res.Jobs, BAG_NAMES[bag], it.Count));
                    count = count + 1;
                end
            end
        end
    end
    file:close();
    Core.echo('mygear: saved %d items.', count);
    return true;
end

local _gearOrigHandle = Core.handleCommand;
Core.handleCommand = function(args)
    if (handleMyGearCmd(args)) then return true; end
    return _gearOrigHandle(args);
end

-- Swapping Main, Sub or Range resets TP to 0 on the server, so those slots
-- are dropped from combat and weaponskill sets.
local WEAPON_SLOTS = { 'Main', 'Sub', 'Range' };
local function dropWeapons(set)
    if (type(set) ~= 'table') then return; end
    for _, slot in ipairs(WEAPON_SLOTS) do set[slot] = nil; end
    for _, inner in pairs(set) do
        if (type(inner) == 'table') then
            for _, slot in ipairs(WEAPON_SLOTS) do inner[slot] = nil; end
        end
    end
end

-- ---------------------------------------------------------------------------
-- sets.Weapons: best weapon for the current level, only out of combat because
-- changing one resets TP.  Sub needs Dual Wield unless it is a shield job.
-- ---------------------------------------------------------------------------
local function hasDualWield()
    local player = gData.GetPlayer();
    return (player.MainJob == 'NIN' and player.MainJobSync >= 10)
        or (player.SubJob == 'NIN' and player.SubJobSync >= 10);
end

local _weaponLevel = nil;
local function equipWeapons(sets)
    if (not sets.Weapons) then return; end
    -- A level sync or cap starting or ending: your own pick may be useless now.
    local level = gData.GetPlayer().MainJobSync;
    if (level > 0) then
        if (_weaponLevel and math.abs(level - _weaponLevel) > 1 and not Core.weaponHeld()) then Core.ownWeapons = false; end
        _weaponLevel = level;
    end
    if (Core.ownWeapons) then return; end
    local set = Core.layer(sets.Weapons);
    if (not hasDualWield()) then set.Sub = nil; end
    local range = gData.GetEquipment().Range;
    if (range and range.Resource and range.Resource.Skill == SKILL_FISHING) then set.Range = nil; end
    gFunc.EquipSet(set);
end

local function handleWeaponsCmd(args)
    if ((args[1] or ''):lower() ~= 'weapons') then return false; end
    Core.ownWeapons = false;
    Core.echo('weapons: automatic');
    return true;
end

local _weaponsOrigHandle = Core.handleCommand;
Core.handleCommand = function(args)
    if (handleWeaponsCmd(args)) then return true; end
    return _weaponsOrigHandle(args);
end

-- ---------------------------------------------------------------------------
-- Resting: "HP/MP recovered while healing" gear you own, on every job.
-- Per tick on Phoenix: MP = 12 + 1 per earlier tick + gear.  HP = 10 + gear,
-- and more by level and max HP while Signet is on.
-- Ids, best first, from the Phoenix item tables.
-- ---------------------------------------------------------------------------
local REST_MP_GEAR = {
    Main  = { 17559, 17560, 18632, 18633, 18594, 18584, 18610, 18394, 18585, 17578, },
    Head  = { 11473, 15260, 16082, 16156, 16108, 16144, 16145, 16066, 16143, 16081, 16064, 15227, 15228, },
    Neck  = { 16283, 15538, 16264, 15525, 16276, 16263, 13172, },
    Ear1  = { 14792, 14763, 15971, 15980, 15978, 15963, },
    Body  = { 11283, 14381, 14380, 14527, 11304, 14475, 14476, 14477, 14487, 11349, 11348, 11341, 14587,
        14424, 14427, 11340, 11291, },
    Hands = { 15022, 14952, 14924, 14948, },
    Ring  = { 15805, 15806, },
    Back  = { 15494, },
    Waist = { 15873, 15908, 15872, 15906, 15907, 15295, 15905, 15433, },
    Legs  = { 12246, 12247, 12248, 15606, 16342, 15405, 15381, 15595, 15564, },
    Feet  = { 15337, 11369, 15333, 11366, 15735, 15680, 11377, 15361, 15701, 15354, 15355, },
};
local REST_HP_GEAR = {
    Main  = { 17594, 17570, 18860, 17569, 17596, 18585, 18858, },
    Head  = { 16062, 16144, 16145, 15225, 15226, },
    Neck  = { 15525, 16276, 13172, },
    Ear1  = { 14791, 15970, 15980, },
    Body  = { 15088, 14501, 14530, 13806, 13807, 11291, },
    Hands = { 15000, 14068, 14069, },
    Ring  = { 15801, 15802, },
    Back  = { 15478, },
    Waist = { 15873, 15295, 15893, 15890, },
    Legs  = { 15588, 15125, 15561, 14290, 14291, 15384, },
    Feet  = { 15691, 15361, 14169, 14170, 15688, },
};
local WIZARDS_MANTLE = { 13662 };   -- only counts with a BLM subjob
local REST_SWAP_TP   = 300;         -- weapons are left alone above this TP

Core._restWeapons = nil;   -- { Main, Sub, rest } while a resting weapon is out

local function restingGear()
    local player  = gData.GetPlayer();
    local needsMP = player.MaxMP > 0 and player.MPP < 100;
    local mpSet, hpSet = buildSet(REST_MP_GEAR), buildSet(REST_HP_GEAR);
    if (player.SubJob == 'BLM' and not mpSet.Back) then mpSet.Back = Core.bestOwned(WIZARDS_MANTLE); end

    if (not Core._restWeapons and player.TP < REST_SWAP_TP and not Core.weaponHeld()) then
        local first, second = hpSet.Main, mpSet.Main;
        if (needsMP and player.MPP <= player.HPP) then first, second = mpSet.Main, hpSet.Main; end
        local worn = gData.GetEquipment();
        Core._restWeapons = {
            Main = worn.Main and worn.Main.Name or 'remove',
            Sub  = worn.Sub and worn.Sub.Name or 'remove',
            rest = first or second,
        };
    end
    if (Core._restWeapons) then Core._restWeapons.since = nil; end
    local rest = Core._restWeapons and Core._restWeapons.rest or nil;
    mpSet.Main, hpSet.Main = nil, nil;
    local set = needsMP and Core.layer(hpSet, mpSet) or Core.layer(mpSet, hpSet);
    set.Main = rest;
    gFunc.EquipSet(set);
end

-- Back on your feet: put your own weapons back.
local function restoreWeapons(sets)
    if (not Core._restWeapons) then return; end
    local worn = gData.GetEquipment();
    local main = worn.Main and worn.Main.Name or 'remove';
    if (sets.Weapons and not Core.ownWeapons and Core.wearable(sets.Weapons).Main) then   -- picked automatically anyway
        local status = gData.GetPlayer().Status;
        if (status == 'Engaged' and main == Core._restWeapons.rest) then
            equipWeapons(sets);   -- pulled while the resting weapon was still out
            if (Core._restWeapons.Main ~= 'remove') then
                gFunc.EquipSet({ Main = Core._restWeapons.Main, Sub = Core._restWeapons.Sub });
            end
        elseif (status == 'Idle' or status == 'Engaged') then
            Core._restWeapons = nil;
        end
        return;
    end
    local sub  = worn.Sub and worn.Sub.Name or 'remove';
    if (not Core._restWeapons.rest or (main == Core._restWeapons.Main and sub == Core._restWeapons.Sub)) then
        Core._restWeapons = nil;
        return;
    end
    -- Give up after a while, for example when the old weapon is no longer in your bags.
    Core._restWeapons.since = Core._restWeapons.since or os.clock();
    if (os.clock() - Core._restWeapons.since > 10) then
        Core._restWeapons = nil;
        return;
    end
    gFunc.EquipSet({ Main = Core._restWeapons.Main, Sub = Core._restWeapons.Sub });
end

-- ---------------------------------------------------------------------------
-- Casting and aiming gear you own, on every job.  Ids, best first, from the
-- Phoenix item tables.
--   Before the cast: Fast Cast, read by the server when the cast starts.
--   During the cast: spell interruption rate down, read on every hit taken.
--   Just before it ends: the potency gear from sets.Midcast.
--   Before a shot:   Snapshot and Rapid Shot.
-- ---------------------------------------------------------------------------
local FASTCAST_GEAR = {
    Head  = { 12513, 15229, 12132, 12133, 12134, },
    Ear1  = { 14812, },
    Body  = { 15091, 14504, 12168, 12169, 12170, 14558, },
    Ring  = { 26219, },
    Back  = { 11544, },
    Legs  = { 15576, 28085, },
    Feet  = { 15350, },
};
local SNAPSHOT_GEAR = {
    Head  = { 12518, 15235, 16159, },
    Body  = { 14510, 15097, },
    Hands = { 15028, 15029, },
};
local INTERRUPT_GEAR = {
    Main  = { 17413, 17441, 17442, },
    Head  = { 15241, 15192, 12490, },
    Neck  = { 13174, },
    Ear1  = { 14758, 15963, },
    Body  = { 14477, 14442, 12642, 11342, 12618, },
    Hands = { 15004, 15037, 14882, 13957, },
    Back  = { 16239, },
    Waist = { 13238, 13190, 13224, 13233, 13234, 13274, 15887, 13235, 13276, 13188, 15874, 15898, 15892,
        13212, 15891, 15458, },
    Legs  = { 16345, 15600, 15123, 15586, 15398, 12847, },
    Feet  = { 15354, 14091, 14092, 15355, 11365, 15336, 15348, 13002, },
};
local FASTCAST_VALUE = {
    [11544]=1, [12132]=2, [12133]=2, [12134]=2, [12168]=5, [12169]=5, [12170]=5, [12513]=10, [14504]=10, [14558]=5, [14812]=2, [15091]=10, [15229]=10, [15350]=3, [15576]=5, [26219]=1, [28085]=1,
};
local POTENCY_LEAD = 0.7;   -- seconds before the cast ends to put potency gear on

-- Fast Cast percent: the pieces precast will wear plus the RDM trait.
local function fastCastPercent()
    local total = gSettings.FastCast or 0;
    local first;
    for slot, ids in pairs(FASTCAST_GEAR) do
        local _, _, id = Core.bestOwned(ids);
        if (id) then total = total + FASTCAST_VALUE[id]; first = id; end
        if (slot == 'Ring' and id) then
            local _, _, second = Core.bestOwned(ids, id);
            if (second) then total = total + FASTCAST_VALUE[second]; end
        end
    end
    local player = gData.GetPlayer();
    local level  = (player.MainJob == 'RDM' and player.MainJobSync) or (player.SubJob == 'RDM' and player.SubJobSync) or 0;
    if     (level >= 55) then total = total + 20;
    elseif (level >= 35) then total = total + 15;
    elseif (level >= 15) then total = total + 10; end
    return math.min(total, 80);
end

-- Use another main weapon for one action.  Only out of combat and with
-- little TP, and restoreWeapons puts yours back afterwards.
local function borrowWeapon(name)
    local player = gData.GetPlayer();
    if (player.TP >= REST_SWAP_TP or player.Status == 'Engaged' or Core.weaponHeld()) then return false; end
    if (not Core._restWeapons) then
        local worn = gData.GetEquipment();
        Core._restWeapons = {
            Main = worn.Main and worn.Main.Name or 'remove',
            Sub  = worn.Sub and worn.Sub.Name or 'remove',
            rest = name,
        };
    end
    Core._restWeapons.since = nil;
    return true;
end

local function interruptGear(spell)
    if (not Core.autoSird or spell.Skill == 'Singing') then return; end   -- songs cannot be interrupted
    local set = buildSet(INTERRUPT_GEAR);
    if (set.Main and not borrowWeapon(set.Main)) then set.Main = nil; end
    if (next(set) == nil) then return; end
    local seconds = (spell.CastTime or 0) / 1000 * (100 - fastCastPercent()) / 100;
    gFunc.InterimEquipSet(set);
    gFunc.SetMidDelay(math.max(seconds - POTENCY_LEAD, 0));
end

-- ---------------------------------------------------------------------------
-- Songs.  On Phoenix a buff song's strength comes from Singing skill, the
-- skill of the instrument in hand and that instrument's bonus (Minuet +1 and
-- so on, which also adds 10% duration per point).  CHR does nothing for buffs.
-- Debuff songs (Lullaby, Elegy, Threnody, Requiem, Finale) use CHR and Singing
-- skill to land.  Ids, best first, from the Phoenix item tables.
-- ---------------------------------------------------------------------------
local SONG_INSTRUMENTS = {
    minuet   = { 18342, 17369, 17846, 17344 },
    madrigal = { 18342, 17375, 17845, 17348 },
    march    = { 18342, 17853, 17349, 17835, 17836, 17367 },
    minne    = { 18342, 17374, 17354, 17373 },
    paeon    = { 18342, 17833, 17848, 17357 },
    ballad   = { 18342 },
    prelude  = { 18342, 17378, 17350 },
    mambo    = { 18342, 17850, 17370, 17849, 17351 },
    etude    = { 18342, 17834, 17376, 17359, 17355 },
    carol    = { 18342, 17377, 17847, 17361 },
    hymnus   = { 18342, 17840 },
    mazurka  = { 18342, 17838 },
    scherzo  = { 18342 },
    requiem  = { 17852, 17832, 18342, 17379, 17362, 17346, 17372, 17844 },
    lullaby  = { 18342, 17854, 17841, 17366 },
    finale   = { 18342, 17839 },
    elegy    = { 18342, 17371, 17352 },
    threnody = { 17842, 18342, 17368, 17347 },
    virelai  = { 18342, 17837, 17364 },
};
local WIND_INSTRUMENTS   = { 18342, 17853, 17835, 17836, 17367, 17379, 17854, 18338, 18339, 18340, 18341, 17852, 17838, 17362, 17832, 17849, 17850, 17361, 17377, 17847, 17851, 17350, 17378, 17352, 17371, 17843, 17349, 17348, 17375, 17845, 17346, 17351, 17370, 17366, 17347, 17368, 17344, 17369, 17846, 17345, 17372, 17844, 17365 };
local STRING_INSTRUMENTS = { 17837, 17364, 17840, 17359, 17834, 17842, 17357, 17833, 17841, 17848, 17356, 17355, 17376, 17839, 17354, 17374, 17353, 17373 };
local WIND_SKILL_GEAR = {
    Head  = { 16096, 13923, 15254, 15081, 13922 },
    Neck  = { 13161, 16278 },
    Ear1  = { 15961, 14779, 14781 },
    Body  = { 13804 },
    Hands = { 14899, 13970, 14918, 15111 },
    Ring  = { 15814, 15813 },
    Back  = { 15473, 11534 },
    Waist = { 15953 },
    Legs  = { 15570, 15637, 14223 },
    Feet  = { 11377, 11409, 28221 },
};
local STRING_SKILL_GEAR = {
    Head  = { 16096, 13923, 15254, 15081, 13922 },
    Neck  = { 13160 },
    Ear1  = { 15961, 14779, 14780 },
    Body  = { 14482, 12647, 13804 },
    Hands = { 14899, 13970 },
    Back  = { 15473, 16240 },
    Feet  = { 15723, 28221, 11409, 15141, 15674 },
};
local SONG_DEBUFFS = { requiem = true, lullaby = true, finale = true, elegy = true, threnody = true, virelai = true };
local SONG_STAFF        = { 17133 };          -- Chanter's Staff: Singing +4, CHR +6
local SONG_STAFF_DEBUFF = { 17133, 17132 };   -- or Monster Signa: CHR +8
local SKILL_STRING, SKILL_WIND = 41, 42;

local function combatSkill(id)
    local ok, value = pcall(function() return AshitaCore:GetMemoryManager():GetPlayer():GetCombatSkill(id):GetSkill(); end);
    return ok and value or 0;
end

-- Everything for one song: instrument, skill pieces and, when it costs no TP,
-- the staff.  Call it after the job's own CHR set.
function Core.songSet(name)
    local family;
    for key in pairs(SONG_INSTRUMENTS) do
        if (name:lower():find(key, 1, true)) then family = key; end
    end
    local debuff = SONG_DEBUFFS[family] == true;

    local range, res = nil, nil;
    if (family) then range, res = Core.bestOwned(SONG_INSTRUMENTS[family]); end
    if (not range) then   -- no bonus instrument: the one you are better at, or the CHR one for debuffs
        local first, second = WIND_INSTRUMENTS, STRING_INSTRUMENTS;
        if (not debuff and combatSkill(SKILL_STRING) > combatSkill(SKILL_WIND)) then first, second = second, first; end
        range, res = Core.bestOwned(first);
        if (not range) then range, res = Core.bestOwned(second); end
    end

    local set = buildSet(res and res.Skill == SKILL_STRING and STRING_SKILL_GEAR or WIND_SKILL_GEAR);
    set.Range = range;
    local staff = Core.bestOwned(debuff and SONG_STAFF_DEBUFF or SONG_STAFF);
    if (staff and borrowWeapon(staff)) then set.Main = staff; end
    return set;
end

-- Stay in shooting gear between shots instead of swapping back every time.
local SHOOTING_STANCE = 20;   -- seconds after the last shot
Core._shotAt = nil;

-- ---------------------------------------------------------------------------
-- Wire it all into a job profile.
-- ---------------------------------------------------------------------------
function Core.install(profile, sets)
    local jobMidshot  = profile.HandleMidshot;
    local ownsMidshot = (type(jobMidshot) == 'function');
    local function shotGear()
        if (ownsMidshot) then jobMidshot(); end
        gFunc.EquipSet(Core.rangedOverlay(sets, ownsMidshot));
    end
    dropWeapons(sets.TP);
    dropWeapons(sets.WS);

    -- The engine only calls HandleDefault, so send combat to HandleEngaged.
    local jobDefault, jobEngaged = profile.HandleDefault, profile.HandleEngaged;
    profile.HandleDefault = function()
        updateHeld();
        if (jobEngaged and gData.GetPlayer().Status == 'Engaged') then
            jobEngaged();
            Core.tick();
        else
            jobDefault();
        end
    end

    local function after(name, extra)
        local job = profile[name];
        profile[name] = function(...)
            if (job) then job(...); end
            extra();
        end
    end

    after('OnLoad', function()
        ashita.events.register('packet_in', 'chhar_core_sneak', onPacketIn);
        ashita.events.register('packet_out', 'chhar_core_hold', onPacketOut);
        gFunc.ChharBaseEquipSet = rawget(gFunc, 'ChharBaseEquipSet') or gFunc.EquipSet;
        gFunc.EquipSet = function(set) gFunc.ChharBaseEquipSet(Core.wearable(set)); end
    end);
    after('OnUnload', function()
        ashita.events.unregister('packet_in', 'chhar_core_sneak');
        ashita.events.unregister('packet_out', 'chhar_core_hold');
        for slot = 1, 16 do
            if (_held[slot]) then releaseSlot(slot); end
        end
        gFunc.EquipSet = rawget(gFunc, 'ChharBaseEquipSet') or gFunc.EquipSet;
    end);

    after('HandleDefault', function()
        if (Core._throwAt and os.clock() >= Core._throwAt) then
            Core._throwAt = nil;
            Core.auto('/ra <t>');
        end
        local player  = gData.GetPlayer();
        local mounted = Core.buffActive(BUFF_MOUNTED);
        if (player.Status == 'Resting') then restingGear(); else restoreWeapons(sets); end
        if (player.Status == 'Idle') then
            if (not Core._throwAt and not gState.ForceSet) then equipWeapons(sets); end
            if (Core._shotAt and os.clock() - Core._shotAt < SHOOTING_STANCE and weaponKind()) then shotGear(); end
        end
        if (player.IsMoving and player.Status ~= 'Engaged' and not mounted) then
            local speed, inCity = Core.speedSet();
            gFunc.EquipSet(speed);
            if (inCity and sets.MovementTown) then gFunc.EquipSet(sets.MovementTown); end
        end
        if (player.Status ~= 'Engaged') then
            local situation = situationSet();
            if (situation) then gFunc.EquipSet(situation); end
        end
        if (sets.Costume and player.Status ~= 'Engaged'
            and (Core.buffActive(BUFF_COSTUME) or Core.buffActive(BUFF_COSTUME2))) then
            gFunc.EquipSet(sets.Costume);
        end
        if (sets.Mount and mounted) then gFunc.EquipSet(sets.Mount); end
        if (not Core._throwAt and not gState.ForceSet) then keepAmmo(); end
        if (os.clock() < Core._sneakUntil) then gFunc.EquipSet(Core.OVERLAY_SNEAK); end
    end);

    local jobCommand = profile.HandleCommand or Core.handleCommand;
    profile.HandleCommand = function(args)
        rawset(_G, '__chharAskedUntil', os.clock() + 3);
        jobCommand(args);
    end

    after('HandleMidcast', function()
        local spell = gData.GetAction();
        if (spell and spell.Name == 'Sneak') then gFunc.EquipSet(Core.OVERLAY_SNEAK); end
        if (spell) then interruptGear(spell); end
    end);
    after('HandlePrecast', function() gFunc.EquipSet(buildSet(FASTCAST_GEAR)); end);
    after('HandlePreshot', function() gFunc.EquipSet(buildSet(SNAPSHOT_GEAR)); end);
    after('HandleItem', function()
        local item = gData.GetAction();
        for _, held in pairs(_held) do
            if (item and held.id == item.Id) then held.used = true; end
        end
        if (item and item.Name == 'Silent Oil') then gFunc.EquipSet(Core.OVERLAY_SNEAK); end
    end);
    after('HandleAbility', function()
        local ja = gData.GetAction();
        if (ja and ja.Name == 'Spectral Jig') then gFunc.EquipSet(Core.OVERLAY_SNEAK); end
    end);

    profile.HandleMidshot = function()
        shotGear();
        Core._shotAt = os.clock();
    end
end

return Core;
