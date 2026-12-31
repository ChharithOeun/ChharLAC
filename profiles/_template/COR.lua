-- Chharizard COR - LAC profile (corsair, quickdraw + rolls, era)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

sets.Idle = {
    Head="Walahra Turban", Neck="Peacock Amulet", Ear1="Merman's Earring", Ear2="Ethereal Earring",
    Body="Corsair's Frac", Hands="Corsair's Gants", Ring1="Sniper's Ring", Ring2="Sniper's Ring",
    Back="Amemet Mantle +1", Waist="Warwolf Belt", Legs="Corsair's Trews", Feet="Corsair's Bottes",
    Main="Nirvana", Sub="Pole Grip", Ammo="Bullet", Range="Culverin",
};
sets.Movement = {};   -- speed gear you own is picked automatically; add pieces to force them
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.TP = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Assault Earring",
    Body="Homam Corazza", Hands="Dusk Gloves", Ring1="Rajas Ring", Ring2="Sniper's Ring",
    Back="Amemet Mantle +1", Waist="Swift Belt", Legs="Homam Cosciales", Feet="Homam Gambieras",
};

sets.Preshot = { Head="Walahra Turban", Legs="Nashira Seraweels" };
sets.Midshot = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Volley Earring", Ear2="Assault Earring",
    Body="Corsair's Frac", Hands="Corsair's Gants", Ring1="Rajas Ring", Ring2="Woodsman Ring",
    Back="Amemet Mantle +1", Waist="Elanid Belt", Legs="Nashira Seraweels", Feet="Corsair's Bottes",
};

sets.WS = {};
sets.WS.Default = {                           -- ranged WS (Slug Shot, Detonator)
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Assault Earring", Ear2="Merman's Earring",
    Body="Corsair's Frac", Hands="Corsair's Gants", Ring1="Rajas Ring", Ring2="Woodsman Ring",
    Back="Cerberus Mantle", Waist="Elanid Belt", Legs="Corsair's Trews", Feet="Corsair's Bottes",
};
sets.WS["Slug Shot"]     = sets.WS.Default;
sets.WS["Detonator"]     = sets.WS.Default;
sets.WS["Leaden Salute"] = sets.WS.Default;
sets.WS["Wildfire"]      = sets.WS.Default;
sets.WS["Last Stand"]    = sets.WS.Default;

sets.JA = {};
sets.JA["Phantom Roll"]   = { Head="Corsair's Tricorne", Hands="Corsair's Gants" };
sets.JA["Wild Card"]      = { Feet="Corsair's Bottes" };
sets.JA["Random Deal"]    = { Body="Corsair's Frac" };
sets.JA["Snake Eye"]      = { Legs="Corsair's Trews" };
sets.JA["Double-Up"]      = { Ring1="Barataria Ring" };
sets.JA["Fold"]           = { Hands="Corsair's Gants" };
sets.JA["Bust"]           = {};

-- Quickdraw shots (elemental)
sets.Precast = { FastCast = { Ear2="Loquac. Earring" } };
sets.Midcast = {
    QuickDraw = { Head="Corsair's Tricorne", Neck="Uggalepih Pendant", Hands="Corsair's Gants",
                  Ring1="Snow Ring", Legs="Corsair's Trews" },
    Utsusemi  = { Head="Walahra Turban" },
    Cure      = {},
};

profile.OnLoad = function() gSettings.AllowAddSet=true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Sub.echo("[Chharizard COR] loaded."); end
profile.OnUnload = function() Sub.echo("[Chharizard COR] unloaded."); end

profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'hp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); end
profile.HandlePreshot = function() gFunc.EquipSet(sets.Preshot); end
profile.HandleMidshot = function() gFunc.EquipSet(sets.Midshot); end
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
    if (sp.Name:contains('Shot')) then gFunc.EquipSet(sets.Midcast.QuickDraw);
    elseif (sp.Name:contains('Cure')) then gFunc.EquipSet(sets.Midcast.Cure);
    elseif (sp.Name:contains('Utsusemi')) then gFunc.EquipSet(sets.Midcast.Utsusemi); end
end
profile.HandleCommand = function(args)
    if (#args<1) then return; end
    if (Core.handleCommand(args)) then return; end   -- hidden /lac fwd train|autosird|rng
    if (Sub.handleCommand(args)) then return; end
    if (args[1]:lower()=='debug') then Sub.debug(); end
end
Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
