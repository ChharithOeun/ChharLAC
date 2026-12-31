-- ============================================================================
-- Chharizard WAR - LuAshitaCast profile (era-progressive, ToAU/WoTG)
-- Weapons: Great Axe (Bravura path) primary; G. Sword/Polearm swap-capable.
-- ============================================================================

local profile = {};
local sets = {};
profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

sets.Idle = {
    Head="Walahra Turban", Neck="Peacock Amulet", Ear1="Merman's Earring", Ear2="Ethereal Earring",
    Body="Haubergeon", Hands="Alkyoneus's Bracelets", Ring1="Sniper's Ring", Ring2="Sniper's Ring",
    Back="Amemet Mantle +1", Waist="Warwolf Belt", Legs="Homam Cosciales", Feet="Homam Gambieras",
    Main="Bravura", Sub="Pole Grip", Ammo="Fire Bomblet",
};
sets.Movement = {};   -- speed gear you own is picked automatically; add pieces to force them
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.TP = {
    Head="Walahra Turban", Neck="Chivalrous Chain", Ear1="Brutal Earring", Ear2="Suppanomimi",
    Body="Haubergeon", Hands="Dusk Gloves", Ring1="Toreador's Ring", Ring2="Rajas Ring",
    Back="Forager's Mantle", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Homam Gambieras",
    Main="Bravura", Sub="Pole Grip",
};
sets.PDT = {
    Head="Adaman Celata", Neck="Chivalrous Chain",
    Body="Haubergeon", Hands="Alkyoneus's Bracelets",
    Ring1="Shell Ring", Ring2="Shell Ring", Back="Shadow Mantle",
    Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Homam Gambieras",
};

-- ---------------------------------------------------------------------------
-- Weaponskill sets -- per-WS stat routing anchored to Phoenix wsc values
-- (scripts/globals/weaponskills.lua).  Default is a balanced STR WS; named
-- overlays diverge on dSTAT and multi-hit emphasis.  LAC silently skips
-- missing items so aspirational slots are safe at low level.
-- ---------------------------------------------------------------------------
sets.WS = {};

-- Default: balanced STR WS -- generic.  Attack-leaning.
sets.WS.Default = {
    Head="Optical Hat", Neck="Chivalrous Chain", Ear1="Brutal Earring", Ear2="Merman's Earring",
    Body="Haubergeon", Hands="Alkyoneus's Bracelets",
    Ring1="Rajas Ring", Ring2="Woodsman Ring", Back="Cerberus Mantle",
    Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Rutter Sabatons",
};

-- STR-dominant single-hit WS -- pump STR + ATT + first-hit damage.
-- Phoenix calculateRawWSDmg stores ALL_WSDMG_FIRST_HIT separately -- a
-- gear slot that gives first-hit bonus (e.g., Pole Grip, head cannon)
-- only pays here.  No multi-attack value: single hit.
sets.WS["Raging Rush"]      = Core.layer(sets.WS.Default, {
    -- Era STR+ATT single-hit kit.  Flame Ring + Warwolf Belt + Rajas.
    Neck="Chivalrous Chain",    -- STR+1 ATT+3 (real)
    Ear1="Brutal Earring",      -- DA still useful on crit-roll
    Ring1="Flame Ring", Ring2="Rajas Ring",
    Waist="Warwolf Belt",
});
sets.WS["Metatron Torment"] = sets.WS["Raging Rush"];
sets.WS["Spinning Slash"]   = sets.WS["Raging Rush"];   -- GS, pure STR
sets.WS["Ground Strike"]    = sets.WS["Raging Rush"];

-- STR/VIT hybrid WS -- VIT contributes to WSC.  Phoenix routes these the
-- same way, so VIT gear in addition to STR.
sets.WS["Steel Cyclone"]    = Core.layer(sets.WS.Default, {
    Head="Adaman Celata",       -- VIT+ when available
    Body="Haubergeon",
    Hands="Alkyoneus's Bracelets",
    Ring1="Flame Ring", Ring2="Rajas Ring",
    Waist="Warwolf Belt", Legs="Byakko's Haidate",
});
sets.WS["King's Justice"]   = sets.WS["Steel Cyclone"];

-- Multi-hit Axe -- Rampage 5-hit.  Phoenix getMultiAttacks re-rolls DA/TA
-- on every hit, so DA/TA gear + STP compounds.  First-hit bonus still helps
-- the leadoff; the rest ride on attack + hit-rate.
sets.WS["Rampage"]          = Core.layer(sets.WS.Default, {
    Ear1="Brutal Earring",      -- DA
    Body="Haubergeon",
    Hands="Dusk Gloves",        -- STP
    Ring1="Rajas Ring", Ring2="Toreador's Ring",
    Back="Amemet Mantle +1",    -- ATT + STR
    Waist="Swift Belt",
    Legs="Byakko's Haidate", Feet="Homam Gambieras",
});
sets.WS["Mistral Axe"]      = Core.layer(sets.WS.Default, {
    Ear1="Brutal Earring",
    Ring1="Rajas Ring", Ring2="Flame Ring",
    Waist="Warwolf Belt",
});
sets.WS["Decimation"]       = sets.WS["Rampage"];   -- multi-hit Axe

sets.JA = {};
sets.JA["Berserk"]     = { Body="Warrior's Lorica", Feet="Warrior's Calligae" };
sets.JA["Warcry"]      = { Head="Warrior's Mask" };
sets.JA["Defender"]    = { Hands="Warrior's Mufflers" };
sets.JA["Aggressor"]   = { Head="Warrior's Mask", Body="Warrior's Lorica" };
sets.JA["Mighty Strikes"] = { Hands="Warrior's Mufflers" };
sets.JA["Provoke"]     = { Neck="Chivalrous Chain", Ring1="Wivre Ring" };

sets.Precast = { FastCast = { Ear2="Loquac. Earring", Body="Homam Corazza" } };
sets.Midcast = {
    Utsusemi = { Head="Walahra Turban", Feet="Summoner's Pigaches" },
    Enhancing= {},
    Cure     = {},
};

profile.OnLoad = function()
    gSettings.AllowAddSet = true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Sub.echo("[Chharizard WAR] Profile loaded.");
end
profile.OnUnload = function() Sub.echo("[Chharizard WAR] Profile unloaded."); end

profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'hp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function()
    gFunc.EquipSet(sets.TP); Sub.tick(true);
end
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
    local cmd = args[1]:lower();
    if (cmd == 'pdt') then gFunc.ForceEquipSet(sets.PDT); Sub.echo('[WAR] PDT'); return; end
    if (cmd == 'debug') then Sub.debug(); return; end
end

Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
