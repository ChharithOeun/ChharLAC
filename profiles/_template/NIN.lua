-- Chharizard NIN - LAC profile (dual wield / ninjutsu, era)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

-- Hidden trainer: Ninjutsu skillup via Utsusemi: Ichi self-cast.
-- Needs Shihei (paper) tools -- each cast burns 1.  When tools run out
-- the trainer stops silently instead of pulsing "You do not have the
-- proper tools" every tick.
-- Cycle lists stay small on purpose: Ichi tier is the cheapest, most-
-- available, and always self-castable.  Future tiers (Ni, San) added as
-- learned.  Toggle via /lac fwd train toggle (silent).
local ninSpells = { 'Utsusemi: Ichi' };
local ninTools  = { ['Utsusemi: Ichi'] = 'Shihei' };   -- spell -> required tool
local ninIdx    = 1;
local function ninTrainer(ply, party)
    if (Core.handleRestCycle(ply, party)) then return; end
    local sp, nextIdx = Core.nextLearnedSpell(ninSpells, ninIdx);
    if (not sp) then return; end
    local tool = ninTools[sp];
    if (tool and not Core.hasItem(tool)) then
        -- Out of tools -- stop silently.  Rotate past this spell so if the
        -- user adds more spells later, one without tool-gating can fire.
        ninIdx = nextIdx;
        return;
    end
    ninIdx = nextIdx;
    Core.auto(string.format('/ma "%s" <me>', sp));
end

sets.Idle = {
    Head="Walahra Turban", Neck="Peacock Amulet", Ear1="Suppanomimi", Ear2="Ethereal Earring",
    Body="Hachiya Chainmail", Hands="Ninja Tekko", Ring1="Sniper's Ring", Ring2="Sniper's Ring",
    Back="Amemet Mantle +1", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Ninja Kyahan",
    -- Sub="Bloody Bolts" was a bug -- bolts aren't a sub-weapon.  Leaving
    -- Sub unset so LAC doesn't try (user may sub their own dagger/shield).
    -- Ammo="Fire Bomblet" gives +fire additional effect during melee.
    -- When /lac fwd rng is active, Core.resolveIdle swaps Ammo to the
    -- captured arrow/bullet to prevent clobber-every-tick on auto-range.
    Main="Kikoku", Ammo="Fire Bomblet",
};
sets.Movement = {};   -- speed gear you own is picked automatically; add pieces to force them
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.TP = {
    Head="Walahra Turban", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Suppanomimi",
    Body="Hachiya Chainmail", Hands="Dusk Gloves", Ring1="Rajas Ring", Ring2="Sniper's Ring",
    Back="Cerberus Mantle", Waist="Swift Belt", Legs="Byakko's Haidate", Feet="Homam Gambieras",
    Main="Kikoku", Sub="Destroyers",
};

-- ---------------------------------------------------------------------------
-- Weaponskill sets -- per-WS stat routing anchored to Phoenix wsc values.
-- Blade Jin/Ten/Ku/Metsu/Shun are physical (doPhysicalWeaponskill); Blade
-- Hi/Chi hit doMagicWeaponskill with dStat INT/AGI.
-- ---------------------------------------------------------------------------
sets.WS = {};

-- Default: balanced STR+DEX for katana WSes without overrides.
sets.WS.Default = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Merman's Earring",
    Body="Hachiya Chainmail", Hands="Dusk Gloves", Ring1="Rajas Ring", Ring2="Woodsman Ring",
    Back="Cerberus Mantle", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Rutter Sabatons",
};

-- Blade: Ten -- single-hit STR -- pure STR + ATT + first-hit damage.
-- Phoenix ALL_WSDMG_FIRST_HIT only applies once; multi-attack worthless.
sets.WS["Blade: Ten"]   = Core.layer(sets.WS.Default, {
    Ring1="Flame Ring", Ring2="Rajas Ring",
    Waist="Warwolf Belt",
    Back="Amemet Mantle +1",
});
sets.WS["Blade: Teki"]  = sets.WS["Blade: Ten"];
sets.WS["Blade: Ku"]    = sets.WS["Blade: Ten"];      -- STR-dominant single hit

-- Blade: Jin -- 3-hit STR.  Multi-attack gear (Brutal, Haubergeon alt,
-- Dusk Gloves STP) + ATT.  Phoenix getMultiAttacks procs DA/TA on hits
-- 2 and 3, so multi mods pay back on 2/3 of the WS.
sets.WS["Blade: Jin"]   = Core.layer(sets.WS.Default, {
    Ear1="Brutal Earring",    -- DA
    Hands="Dusk Gloves",      -- STP (feeds next WS)
    Ring1="Rajas Ring", Ring2="Toreador's Ring",
    Back="Amemet Mantle +1",
    Waist="Swift Belt",
    Feet="Homam Gambieras",
});
sets.WS["Blade: Metsu"] = sets.WS["Blade: Jin"];      -- 3-hit, STR

-- Blade: Shun -- 5-hit DEX-weighted.  Phoenix wsc_dex 0.3, wsc_str 0.5,
-- but multi-hit math means DEX pumps hit rate + ATT via crits, and DA/TA
-- compound 5x.  Pump DEX + crit + multi-attack hard.
sets.WS["Blade: Shun"]  = Core.layer(sets.WS.Default, {
    Head="Optical Hat",        -- ACC+DEX
    Neck="Peacock Charm",      -- ACC
    Ear1="Brutal Earring",
    Hands="Dusk Gloves",       -- STP
    Ring1="Toreador's Ring",   -- DEX+ACC
    Ring2="Rajas Ring",
    Back="Amemet Mantle +1",
    Waist="Swift Belt",
    Legs="Enkidu's Subligar",  -- DEX
    Feet="Homam Gambieras",
});

-- Blade: Hi -- hybrid magic, dSTAT = AGI.  Phoenix doMagicWeaponskill
-- reads AGI for ranged-style fint calc.  Dark element: Zodiac Ring
-- or weather belt boost the magic portion when the day/weather matches.
sets.WS["Blade: Hi"]    = Core.layer(sets.WS.Default, {
    Head="Optical Hat",
    -- Uggalepih Pendant only procs at <50% MP; omitted here for the
    -- default case.  Add it to a /chd fwd low-mp overlay if desired.
    Ring1="Rajas Ring", Ring2="Snow Ring",      -- INT for magic portion
    Back="Cerberus Mantle",
});

-- Blade: Chi -- hybrid magic, dSTAT = INT.
sets.WS["Blade: Chi"]   = Core.layer(sets.WS.Default, {
    Head="Optical Hat",
    Ear1="Moldavite Earring",   -- MATT+4 (real, lvl 60; LAC skips if missing)
    Ring1="Snow Ring",          -- INT+2 (lvl 24)
    Ring2="Tamas Ring",         -- INT+5 etc. (lvl 28)
    Back="Cerberus Mantle",
});

sets.JA = {};
sets.JA["Mijin Gakure"]  = { Feet="Ninja Kyahan" };
sets.JA["Futae"]         = { Hands="Ninja Tekko" };
sets.JA["Sange"]         = { Legs="Ninja Hakama" };
sets.JA["Yonin"]         = { Body="Hachiya Chainmail" };
sets.JA["Innin"]         = { Head="Ninja Hatsuburi" };

sets.Precast = {
    FastCast = { Head="Walahra Turban", Ear2="Loquac. Earring", Body="Hachiya Chainmail", Hands="Ninja Tekko", Legs="Ninja Hakama" },
    Utsusemi = { Head="Walahra Turban", Neck="Magoraga Beads", Ear2="Loquac. Earring", Feet="Ninja Kyahan" },
};
sets.Midcast = {
    Ninjutsu       = { Head="Ninja Hatsuburi", Neck="Uggalepih Pendant", Body="Hachiya Chainmail", Hands="Hachiya Tekko", Feet="Ninja Kyahan" },
    NinjutsuDmg    = { Neck="Uggalepih Pendant", Hands="Hachiya Tekko" },
    NinjutsuEnfeeb = { Hands="Hachiya Tekko", Feet="Ninja Kyahan" },
    Utsusemi       = { Neck="Magoraga Beads", Ear2="Loquac. Earring", Feet="Ninja Kyahan" },
    Cure           = {},
};

profile.OnLoad = function()
    gSettings.AllowAddSet=true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Core.registerTrainer(ninTrainer);
    Sub.echo("[Chharizard NIN] loaded.");
end
profile.OnUnload = function()
    Core.unregisterTrainer(); Core.training = false;
    Sub.echo("[Chharizard NIN] unloaded.");
end

profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'hp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); Core.tick(); end  -- trainer + auto-ranged
profile.HandleWeaponskill = function()
    local ws = gData.GetAction().Name;
    gFunc.EquipSet(Core.resolveWS(sets, ws));
end
profile.HandleAbility = function()
    local ja = gData.GetAction().Name; if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end
profile.HandlePrecast = function()
    local sp = gData.GetAction();
    if (sp.Name and sp.Name:contains('Utsusemi')) then
        gFunc.EquipSet(sets.Precast.Utsusemi);
    else
        gFunc.EquipSet(sets.Precast.FastCast);
    end
end
profile.HandleMidcast = function()
    local sp = gData.GetAction();
    if (sp.Name:contains('Utsusemi')) then gFunc.EquipSet(sets.Midcast.Utsusemi);
    elseif (sp.Skill == 'Ninjutsu') then
        -- differentiate damage nins vs enfeeb nins
        if (sp.Name:contains(': Ni') or sp.Name:contains(': Ichi') or sp.Name:contains(': San')) then
            gFunc.EquipSet(sets.Midcast.NinjutsuDmg);
        else
            gFunc.EquipSet(sets.Midcast.NinjutsuEnfeeb);
        end
    elseif (sp.Name:contains('Cure')) then gFunc.EquipSet(sets.Midcast.Cure); end
end
profile.HandleCommand = function(args)
    if (#args<1) then return; end
    if (Core.handleCommand(args)) then return; end   -- modes + hidden train
    if (Sub.handleCommand(args)) then return; end
    if (args[1]:lower()=='debug') then Sub.debug(); end
end
Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
