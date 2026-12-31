-- Chharizard BRD -- LAC profile (Core-driven, Mote-style)
--
-- Server: Phoenix / Horizon / Aurora (automation gated by Core.automationAllowed)
-- Era cap: ToAU (75) -- gear here is Phoenix/Horizon-appropriate.
--
-- Features:
--   * Mote-style modes: /lac mode offense|defense|idle|weaponskill|casting
--   * Idle sub-states: Field / Town / DT / Refresh
--   * Instrument table (Potency/Honor/Aria/Idle/TP/FastCast) selected per song
--     type -- modeled on Mirdain Windower pattern, adapted to era instruments.
--   * Fast Cast first-class: sets.Precast.FastCast base + per-skill overlays
--     ('Singing', 'Enfeebling Magic') + per-spell overlays.
--   * SIRD overlay (sets.Midcast.SIRD) auto-swaps when hit mid-cast.
--   * Instrument swap by song type (Wind / String / Lyre) in Range slot.
--
-- Rollback: cp _pre-core-backup/BRD.lua.bak over this file to restore.

local profile = {}; local sets = {}; profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

-- Runtime idle Range.
--   Default rule: sub /PUP -> Animator (for pet-ability use),
--                 anything else -> Ryl.Spr. Horn (song-safe).
--   /lac fwd range <item>      -- manual override; wins until /lac fwd range auto
--   /lac fwd range auto        -- clear override, return to the /PUP rule
--   /lac fwd range             -- show current resolved value
--   /lac fwd verbose on|off    -- echo swaps to chat (default: off)
-- Use the in-game short name; wiki calls it "Royal Spearman's Horn".
local RANGE_DEFAULT   = "Ryl.Spr. Horn";
local RANGE_SUB_PUP   = "Animator";
local rangeOverride   = nil;    -- non-nil = user forced a value via /lac fwd range
local verbose         = false;

local function resolveRange()
    if (rangeOverride) then return rangeOverride; end
    local ok, sub = pcall(function() return Sub.subJob(); end);
    if (ok and sub == 'PUP') then return RANGE_SUB_PUP; end
    return RANGE_DEFAULT;
end

-- ---------------------------------------------------------------------------
-- IDLE sets -- base + sub-states
-- ---------------------------------------------------------------------------
sets.Idle = {
    Head="Bard's Roundlet", Neck="Flute Belt", Ear1="Loquac. Earring", Ear2="Musical Earring",
    Body="Bard's Jstcorps", Hands="Bard's Cuffs", Ring1="Sniper's Ring", Ring2="Star Ring",
    Back="Rainbow Cape", Waist="Corsette +1", Legs="Bard's Cannions", Feet="Bard's Slippers",
    Main="Joyeuse", Sub="Genbu's Shield",
    -- Range intentionally omitted here -- resolveRange() injects it below.
    
};
-- Sub-states layer on top of Idle (separate table -- Core resolver reads here,
-- so sets.Idle stays pure equipment keys and EquipSet(sets.Idle) iterates clean).
sets.IdleStates = {
    Field   = {},
    Town    = { Body="Cleric's Briault" },                            -- CP+ in town (if owned)
    DT      = { Head="Gnadbhod's Helm", Body="Mekira-oi" },           -- -DT emphasis
    Refresh = { Neck="Justice Torque", Body="Bard's Jstcorps" },
};

-- Movement overlay (applied by resolver when IsMoving)
sets.Movement = {};   -- speed gear you own is picked automatically; add pieces to force them
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume

-- Defense overlays (applied when DefenseMode != None)
sets.Defense = {
    PDT = { Head="Gnadbhod's Helm", Body="Mekira-oi", Hands="Dusk Gloves +1", Legs="Byakko's Haidate" },
    MDT = { Head="Walahra Turban",  Neck="Justice Torque", Body="Mekira-oi" },
};

-- ---------------------------------------------------------------------------
-- TP sets -- base + OffenseMode overlays
-- ---------------------------------------------------------------------------
sets.TP = {
    Head="Walahra Turban", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Suppanomimi",
    Body="Bard's Jstcorps", Hands="Dusk Gloves", Ring1="Rajas Ring", Ring2="Sniper's Ring",
    Back="Cerberus Mantle", Waist="Swift Belt", Legs="Byakko's Haidate", Feet="Homam Gambieras",
    Main="Joyeuse", Sub="Genbu's Shield",
    -- Range intentionally omitted -- keep whatever idle resolved to.
};
-- OffenseMode overlays live in a sibling table (same reason as IdleStates).
sets.TPModes = {
    Acc    = { Neck="Peacock Charm", Ring1="Toreador's Ring", Legs="Enkidu's Subligar" },
    Att    = { Ring1="Flame Ring", Ring2="Ulthalam's Ring", Waist="Warwolf Belt" },
    MaxAcc = { Head="Optical Hat", Neck="Peacock Charm", Hands="Enkidu's Mittens", Ring1="Toreador's Ring", Ring2="Woodsman Ring" },
};

-- Hybrid overlays (toggled with /lac mode hybrid)
sets.Hybrid = {
    PDT     = { Head="Gnadbhod's Helm", Body="Mekira-oi" },
    Reraise = { Head="Reraise Hairpin", Body="Reraise Gorget" },
};

-- ---------------------------------------------------------------------------
-- PRECAST -- Fast Cast base + skill/name overlays
-- ---------------------------------------------------------------------------
sets.Precast = {
    FastCast = {
        Head="Bard's Roundlet", Ear1="Loquac. Earring",
        Body="Bard's Jstcorps", Hands="Bard's Cuffs",
        Legs="Bard's Cannions",
        -- Range omitted: don't swap during precast, let midcast handle it.
    },
    -- Per-skill overlay (walks spell.Skill):
    ['Singing']           = { Legs="Bard's Cannions" },      -- +song precast if owned
    -- Per-spell overlays (walk spell.Name):
    ['Honor March']       = { Range="Marsyas" },
    ['Sleep']             = { Head="Walahra Turban" },
    ['Sleep II']          = { Head="Walahra Turban" },
};

-- ---------------------------------------------------------------------------
-- MIDCAST -- per-skill, per-name, SIRD, CastingMode overlays
-- ---------------------------------------------------------------------------
sets.Midcast = {
    Default = { Head="Bard's Roundlet", Body="Bard's Jstcorps" },

    -- Per-skill (spell.Skill): CHR + Singing skill drive song potency per
    -- Phoenix bard.lua; Core.STAT_CHR is the full ERA-75 kit.  The
    -- instrument and skill pieces are added in HandleMidcast.
    ['Singing']            = Core.STAT_CHR,
    ['Enfeebling Magic']   = Core.layer(Core.STAT_INT, {
        Neck="Uggalepih Pendant", Head="Walahra Turban",
    }),
    ['Healing Magic']      = Core.layer(Core.STAT_MND, {
        Body="Bard's Jstcorps",  -- keep BRD cure boost
    }),

    -- Per-spell (spell.Name): Cures layer on MND template above.
    ['Cure']               = Core.STAT_MND,
    ['Cure II']            = Core.STAT_MND,
    ['Cure III']           = Core.STAT_MND,
    ['Utsusemi: Ichi']     = { Head="Walahra Turban" },
    ['Utsusemi: Ni']       = { Head="Walahra Turban" },

    -- CastingMode overlays (/lac mode casting MB -> uses sets.Midcast.MB):
    MB   = { Head="Walahra Turban", Neck="Stoicheion Medal",
             Ring1="Snow Ring", Ring2="Icesoul Ring" },   -- INT + ice MACC

    -- Auto-applied by Core when hit while casting:
    SIRD = { Head="Walahra Turban", Body="Mekira-oi", Hands="Dusk Gloves +1",
             Legs="Byakko's Haidate", Ring1="Dark Ring" },
};

-- ---------------------------------------------------------------------------
-- Weaponskills
-- ---------------------------------------------------------------------------
sets.WS = {};
sets.WS.Default = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Merman's Earring",
    Body="Bard's Jstcorps", Hands="Dusk Gloves", Ring1="Rajas Ring", Ring2="Woodsman Ring",
    Back="Cerberus Mantle", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Rutter Sabatons",
    Main="Joyeuse",
};
-- Common BRD weaponskills:
sets.WS["Mercy Stroke"]  = sets.WS.Default;
sets.WS["Vorpal Blade"]  = sets.WS.Default;
sets.WS["Savage Blade"]  = sets.WS.Default;
sets.WS["Mordant Rime"]  = sets.WS.Default;   -- not in era but harmless
-- WeaponskillMode overlays:
sets.WS.Acc  = { Neck="Peacock Charm", Ring1="Toreador's Ring" };
sets.WS.Mod  = { Head="Optical Hat", Hands="Enkidu's Mittens", Ring2="Woodsman Ring" };

-- ---------------------------------------------------------------------------
-- Job abilities
-- ---------------------------------------------------------------------------
sets.JA = {
    ["Nightingale"]  = { Feet="Bard's Slippers" },
    ["Troubadour"]   = { Body="Bard's Jstcorps" },
    ["Soul Voice"]   = { Body="Bard's Jstcorps" },
    ["Pianissimo"]   = {},
};

-- Songs: sets.Midcast.Singing (CHR) first, then Core.songSet picks the best
-- instrument you own for that song and any singing or instrument skill gear.

-- ---------------------------------------------------------------------------
-- Load / Unload
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
-- Hidden trainer: song skillup loop.
-- ---------------------------------------------------------------------------
-- Rotation cycles through Army's Paeon II (Singing+String) and Valor Minuet
-- (Singing+Wind). Each tick: if sitting + MP full -> stand, if MP low -> sit,
-- else queue the next song. Caps Singing/String/Wind together.
-- Toggle via `/lac fwd train on`. Hidden from help output.
local trainSongs = { "Army's Paeon II", "Valor Minuet" };
local trainIdx   = 1;
local function brdTrainer(ply, party)
    if (Core.handleRestCycle(ply, party)) then return; end   -- sitting/resting
    local song, nextIdx = Core.nextLearnedSpell(trainSongs, trainIdx);
    if (song) then
        trainIdx = nextIdx;
        Core.auto(string.format('/ma "%s" <me>', song));
    end
end

profile.OnLoad = function()
    gSettings.AllowAddSet = true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Core.registerTrainer(brdTrainer);   -- hidden skillup loop
    Core.echo('[Chharizard BRD] loaded (server=%s, auto=%s).',
        Core.server, tostring(Core.automationAllowed));
end
profile.OnUnload = function()
    Core.unregisterTrainer();
    Core.training = false;
    Core.echo('[Chharizard BRD] unloaded.');
end

-- ---------------------------------------------------------------------------
-- Handlers -- all delegate to Core resolvers
-- ---------------------------------------------------------------------------
profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets));
    gFunc.EquipSet({ Range = resolveRange() });   -- /PUP -> Animator, else RSH
    if (gData.GetPlayer().Status == 'Resting') then Core.applyResting(sets, 'mp'); end
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged                        -- hidden skillup loop
end

profile.HandleEngaged = function()
    gFunc.EquipSet(Core.resolveTP(sets));
    gFunc.EquipSet({ Range = resolveRange() });   -- carry resolved Range into TP
    Sub.tick(true);
end

profile.HandlePrecast = function()
    local sp = gData.GetAction();
    -- Mirdain pattern: if already FC-capped (Haste up on an FC-trait job),
    -- the precast gear swap is wasted equip time.  Core.fcCap() is a
    -- conservative "probably capped" check -- see lac_core helpers.
    if (not Core.fcCap()) then
        gFunc.EquipSet(Core.resolvePrecast(sets, sp));
    end
    Core.beginCast(sets);
end

profile.HandleMidcast = function()
    local sp = gData.GetAction();
    gFunc.EquipSet(Core.resolveMidcast(sets, sp));
    if (sp.Skill == 'Singing') then
        gFunc.EquipSet(Core.songSet(sp.Name));
        -- Movement overlay -- songs are mobile-safe
        -- but you often cast during travel; keep movement feet.
        local okP, ply = pcall(function() return gData.GetPlayer(); end);
        if (okP and ply and ply.IsMoving and sets.Movement) then
            gFunc.EquipSet(sets.Movement);
        end
    end
end

profile.HandleAbility = function()
    local ja = gData.GetAction().Name;
    if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end

profile.HandleWeaponskill = function()
    local ws = gData.GetAction().Name;
    gFunc.EquipSet(Core.resolveWS(sets, ws));
end

-- ---------------------------------------------------------------------------
-- Command handler: Core first (modes), then Sub (sub-job auto), then local.
-- ---------------------------------------------------------------------------
profile.HandleCommand = function(args)
    if (#args < 1) then return; end
    if (Core.handleCommand(args)) then return; end
    if (Sub.handleCommand(args))  then return; end
    local cmd = args[1]:lower();
    -- /lac fwd range <item>  manual override (wins over sub-job rule)
    -- /lac fwd range auto     clear override, return to /PUP->Animator else RSH
    -- /lac fwd range          show current resolved value + any override
    if (cmd == 'range') then
        if (args[2]) then
            local a2 = args[2]:lower();
            if (a2 == 'auto' or a2 == 'clear' or a2 == 'off' or a2 == 'reset') then
                rangeOverride = nil;
                Core.echo('idle Range override cleared; now %s', resolveRange());
            else
                local v = args[2];
                for i = 3, #args do v = v .. ' ' .. args[i]; end   -- multi-word names
                rangeOverride = v;
                if (verbose) then Core.echo('idle Range override -> %s', v); end
            end
        else
            if (rangeOverride) then
                Core.echo('idle Range = %s  (override; /lac fwd range auto to clear)',
                    rangeOverride);
            else
                Core.echo('idle Range = %s  (auto: sub /PUP -> Animator, else RSH)',
                    resolveRange());
            end
        end
        return;
    end
    -- /lac fwd verbose on|off  (default off; silences range-swap echoes)
    if (cmd == 'verbose') then
        if     (args[2] and args[2]:lower() == 'on')  then verbose = true;
        elseif (args[2] and args[2]:lower() == 'off') then verbose = false;
        else   verbose = not verbose; end
        Core.echo('verbose = %s', verbose and 'ON' or 'OFF');
        return;
    end
    if (cmd == 'debug') then Sub.debug(); end
end

Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
