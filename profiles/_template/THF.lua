-- Chharizard THF - LAC profile (DA/crit, SA+TA, era)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

sets.Idle = {
    Head="Empress Hairpin", Neck="Peacock Amulet", Ear1="Merman's Earring", Ear2="Ethereal Earring",
    Body="Assassin's Vest", Hands="Assassin's Armlets +1", Ring1="Sniper's Ring", Ring2="Sniper's Ring",
    Back="Amemet Mantle +1", Waist="Warwolf Belt", Legs="Homam Cosciales", Feet="Homam Gambieras",
    Main="Mandau", Sub="Mandau", Ammo="Fire Bomblet",
};
sets.Movement = {};   -- speed gear you own is picked automatically; add pieces to force them
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.TP = {
    Head="Walahra Turban", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Suppanomimi",
    Body="Scorpion Harness", Hands="Homam Manopolas", Ring1="Rajas Ring", Ring2="Sniper's Ring",
    Back="Cerberus Mantle", Waist="Swift Belt", Legs="Homam Cosciales", Feet="Homam Gambieras",
};
sets.TH = { Hands="Assassin's Armlets +1", Waist="Chaac Belt", Feet="Raider's Poulaines" };

-- ---------------------------------------------------------------------------
-- Weaponskill sets -- per-WS stat routing.  THF-specific nuance from
-- Phoenix weaponskills.lua: SA (sneakApplicable) adds DEX*AUGMENTS_SA to
-- first hit; TA (trickApplicable) adds AGI*AUGMENTS_TA.  This means on
-- SA/TA chains, DEX or AGI gear on WS pays double.  Resolver below assumes
-- the typical SA+TA chain; non-SA WSes still favor DEX for the multi-hit
-- THF kit.
-- ---------------------------------------------------------------------------
sets.WS = {};

-- Default: balanced STR WS for non-signature.
sets.WS.Default = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Assault Earring",
    Body="Scorpion Harness", Hands="Homam Manopolas", Ring1="Rajas Ring", Ring2="Woodsman Ring",
    Back="Cerberus Mantle", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Homam Gambieras",
};

-- Dancing Edge -- 4-hit DEX 60% + STR 40%.  Phoenix multi-attack rolls
-- per hit, so DEX + ACC + DA/TA/STP pays.  Peacock Charm floor.
sets.WS["Dancing Edge"]    = Core.layer(sets.WS.Default, {
    Head="Optical Hat",
    Neck="Peacock Charm",      -- ACC/DEX
    Ear1="Brutal Earring",
    Body="Scorpion Harness", Hands="Homam Manopolas",
    Ring1="Rajas Ring", Ring2="Toreador's Ring",
    Back="Amemet Mantle +1",
    Waist="Swift Belt",
    Legs="Enkidu's Subligar",
    Feet="Homam Gambieras",
});

-- Evisceration -- 5-hit DEX-weighted, crit-biased.  Phoenix critVaries
-- -> calculateSwingCriticalRate; crit gear + DEX compound.
sets.WS["Evisceration"]    = Core.layer(sets.WS.Default, {
    Head="Optical Hat",
    Neck="Peacock Charm",
    Ear1="Brutal Earring",
    Body="Assassin's Vest",    -- crit+ if upgraded
    Hands="Homam Manopolas",
    Ring1="Rajas Ring", Ring2="Toreador's Ring",
    Back="Cerberus Mantle",
    Waist="Swift Belt",
    Legs="Enkidu's Subligar",
    Feet="Homam Gambieras",
});

-- Shark Bite / Mercy Stroke -- STR-dominant single hit.  Pump STR + ATT
-- + first-hit damage.  Pair with SA (DEX*2 to leadoff).
sets.WS["Shark Bite"]      = Core.layer(sets.WS.Default, {
    Ear1="Brutal Earring",
    Ring1="Rajas Ring", Ring2="Flame Ring",
    Waist="Warwolf Belt",
});
sets.WS["Mercy Stroke"]    = sets.WS["Shark Bite"];

-- Mandalic Stab / Rudra's Storm -- WoTG era dagger WSes, DEX-heavy.
-- Rudra uses a flat fTP with DEX as dSTAT at high TP; prioritize DEX.
sets.WS["Mandalic Stab"]   = Core.layer(sets.WS.Default, {
    Head="Optical Hat",
    Neck="Peacock Charm",
    Ear1="Brutal Earring",
    Hands="Homam Manopolas",
    Ring1="Rajas Ring", Ring2="Toreador's Ring",
    Back="Cerberus Mantle",
    Waist="Swift Belt",
    Legs="Enkidu's Subligar",
});
sets.WS["Rudra's Storm"]   = sets.WS["Mandalic Stab"];

sets.JA = {};
sets.JA["Sneak Attack"]   = { Head="Assassin's Bonnet +1", Body="Assassin's Vest", Legs="Assassin's Culottes +1", Ring1="Rajas Ring" };
sets.JA["Trick Attack"]   = { Hands="Assassin's Armlets +1", Legs="Raider's Trousers", Feet="Raider's Poulaines" };
sets.JA["Hide"]           = { Body="Assassin's Vest" };
sets.JA["Flee"]           = { Feet="Rogue's Poulaines" };
sets.JA["Perfect Dodge"]  = { Hands="Assassin's Armlets +1" };
sets.JA["Steal"]          = { Head="Assassin's Bonnet +1", Hands="Rogue's Armlets", Feet="Rogue's Poulaines" };
sets.JA["Mug"]            = { Head="Assassin's Bonnet +1" };

sets.Precast = { FastCast = { Ear2="Loquac. Earring" } };
sets.Midcast = { Utsusemi = { Head="Walahra Turban" } };

profile.OnLoad = function() gSettings.AllowAddSet=true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Sub.echo("[Chharizard THF] loaded."); end
profile.OnUnload = function() Sub.echo("[Chharizard THF] unloaded."); end

profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'hp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function()
    gFunc.EquipSet(sets.TP);
    -- Layer TH on top (TH gear is a superset of TP gear anyway for THF)
    gFunc.EquipSet(sets.TH);
    Sub.tick(true);
end
profile.HandleWeaponskill = function()
    local ws = gData.GetAction().Name;
    gFunc.EquipSet(Core.resolveWS(sets, ws));
end
profile.HandleAbility = function()
    local ja = gData.GetAction().Name; if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end
profile.HandlePrecast = function() gFunc.EquipSet(sets.Precast.FastCast); end
profile.HandleMidcast = function()
    local sp = gData.GetAction();
    if (sp.Name:contains('Utsusemi')) then gFunc.EquipSet(sets.Midcast.Utsusemi); end
end
profile.HandleCommand = function(args)
    if (#args<1) then return; end
    if (Core.handleCommand(args)) then return; end   -- hidden /lac fwd train|autosird|rng
    if (Sub.handleCommand(args)) then return; end
    if (args[1]:lower()=='debug') then Sub.debug(); end
end
Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
