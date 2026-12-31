-- ============================================================================
-- Chharizard MNK - LuAshitaCast profile (era-progressive)
-- Weapons: H2H. Focus: TP acceleration, WS burst, Chakra self-heal.
-- ============================================================================
local profile = {};
local sets = {};
profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

sets.Idle = {
    Head="Empress Hairpin", Neck="Peacock Amulet", Ear1="Merman's Earring", Ear2="Merman's Earring",
    Body="Melee Cyclas", Hands="Dusk Gloves", Ring1="Sniper's Ring", Ring2="Toreador's Ring",
    Back="Amemet Mantle +1", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Melee Gaiters",
    Main="Destroyers", Sub="", Ammo="Fire Bomblet",
};
sets.Movement = {};   -- speed gear you own is picked automatically; add pieces to force them
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.TP = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Suppanomimi",
    Body="Scorpion Harness", Hands="Melee Gloves", Ring1="Rajas Ring", Ring2="Sniper's Ring",
    Back="Forager's Mantle", Waist="Swift Belt", Legs="Byakko's Haidate", Feet="Dune Boots",
    Main="Destroyers",
};

-- ---------------------------------------------------------------------------
-- Weaponskill sets -- per-WS stat routing.  H2H specifics from Phoenix
-- weaponskills.lua: getMeleeDmg adds h2hSkill*0.11 + 3 to BOTH hands, and
-- Footwork routes damage through KICK_DMG mod (Dragon Kick).
-- ---------------------------------------------------------------------------
sets.WS = {};

-- Default: balanced STR WS.
sets.WS.Default = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Merman's Earring",
    Body="Scorpion Harness", Hands="Melee Gloves", Ring1="Rajas Ring", Ring2="Woodsman Ring",
    Back="Cerberus Mantle", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Rutter Sabatons",
};

-- Raging Fists -- 5-hit STR/VIT.  H2H multi-hit gold standard: DA/TA
-- compound 5x, STP feeds the next WS.  Phoenix multi-attack rolls per
-- hit, so Brutal + Dusk + Haste gear pay heavily.
sets.WS["Raging Fists"]     = Core.layer(sets.WS.Default, {
    Ear1="Brutal Earring",
    Body="Scorpion Harness", Hands="Melee Gloves",
    Ring1="Rajas Ring", Ring2="Toreador's Ring",
    Back="Amemet Mantle +1",
    Waist="Swift Belt",
    Feet="Homam Gambieras",
});
sets.WS["Combo"]            = sets.WS["Raging Fists"];    -- 2-hit, same pattern

-- Asuran Fists -- 8-hit STR (strongest H2H multi).  Same multi-attack
-- pattern cranked; ACC matters more than for 3-5 hit since all 8 must land.
sets.WS["Asuran Fists"]     = Core.layer(sets.WS.Default, {
    Head="Optical Hat",       -- ACC
    Neck="Peacock Charm",     -- ACC
    Ear1="Brutal Earring",
    Body="Scorpion Harness", Hands="Melee Gloves",
    Ring1="Rajas Ring", Ring2="Toreador's Ring",
    Back="Amemet Mantle +1",
    Waist="Swift Belt",
    Legs="Enkidu's Subligar",
    Feet="Homam Gambieras",
});

-- Victory Smite / Ascetic's Fury -- STR-heavy 3-hit, ATT dominant.
sets.WS["Victory Smite"]    = Core.layer(sets.WS.Default, {
    Ear1="Brutal Earring",
    Ring1="Rajas Ring", Ring2="Flame Ring",
    Waist="Warwolf Belt",
});
sets.WS["Ascetic's Fury"]   = sets.WS["Victory Smite"];

-- Howling Fist -- VIT-weighted single-hit.  Pump VIT + ATT.
sets.WS["Howling Fist"]     = Core.layer(sets.WS.Default, {
    Head="Adaman Celata",     -- VIT
    Ring1="Flame Ring", Ring2="Rajas Ring",
    Waist="Warwolf Belt",
    Legs="Byakko's Haidate",
});

-- Dragon Kick -- hybrid.  With Footwork active (not at MNK 20 yet; at 60),
-- damage routes through KICK_DMG mod + MND component.  Without Footwork,
-- plain STR.  Default here is STR + minor MND slot; the hybrid piece is
-- handled by trying both.
sets.WS["Dragon Kick"]      = Core.layer(sets.WS.Default, {
    Ear1="Brutal Earring",
    Ring1="Rajas Ring", Ring2="Tamas Ring",
    Feet="Melee Gaiters",     -- Kick+ gear if MNK-kick boots obtained
});

sets.JA = {};
sets.JA["Boost"]          = { Hands="Temple Gloves" };
sets.JA["Focus"]          = { Head="Temple Crown" };
sets.JA["Dodge"]          = { Feet="Temple Gaiters" };
sets.JA["Counterstance"]  = { Feet="Melee Gaiters" };
sets.JA["Chakra"]         = { Hands="Temple Gloves", Body="Temple Cyclas" };
sets.JA["Chi Blast"]      = { Head="Optical Hat", Hands="Temple Gloves" };
sets.JA["Hundred Fists"]  = { Legs="Temple Hose" };

sets.Precast = { FastCast = { Ear2="Loquac. Earring" } };
sets.Midcast = {
    Utsusemi = { Head="Walahra Turban" },
    Cure     = { Neck="Justice Badge" },
};

profile.OnLoad = function()
    gSettings.AllowAddSet = true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Sub.echo("[Chharizard MNK] Profile loaded.");
end
profile.OnUnload = function() Sub.echo("[Chharizard MNK] Profile unloaded."); end

profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'hp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); end
profile.HandleWeaponskill = function()
    local ws = gData.GetAction().Name;
    gFunc.EquipSet(Core.resolveWS(sets, ws));
end
profile.HandleAbility = function()
    local ja = gData.GetAction().Name;
    if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end
profile.HandlePrecast = function() gFunc.EquipSet(sets.Precast.FastCast); end
profile.HandleMidcast = function()
    local sp = gData.GetAction();
    if (sp.Name:contains('Cure')) then gFunc.EquipSet(sets.Midcast.Cure);
    elseif (sp.Name:contains('Utsusemi')) then gFunc.EquipSet(sets.Midcast.Utsusemi); end
end

profile.HandleCommand = function(args)
    if (#args < 1) then return; end
    if (Core.handleCommand(args)) then return; end   -- hidden /lac fwd train|autosird|rng
    if (Sub.handleCommand(args)) then return; end
    if (args[1]:lower() == 'debug') then Sub.debug(); end
end

Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
