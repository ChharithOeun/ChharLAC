-- Chharizard RDM - LAC profile (enfeeble/enhance/melee hybrid, era)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

-- Hidden trainer: Enhancing (Protect) + Enfeebling (Dia) + Elemental (Stone)
-- self-cast rotation. `/lac fwd train on`. Hidden from help.
-- RDM trainer: Protect self-casts (Enhancing); Dia and Stone need a mob
-- target (Enfeebling + Elemental).  Split so the trainer is useful solo
-- too -- Protect always rolls even without a mob, and the mob cycle is
-- added when something is engaged.
local selfSpells = { 'Protect' };
local mobSpells  = { 'Dia', 'Stone' };
local selfIdx, mobIdx = 1, 1;
local function rdmTrainer(ply, party)
    if (Core.handleRestCycle(ply, party)) then return; end
    if (Core.hasValidMobTarget()) then
        local sp, nextIdx = Core.nextLearnedSpell(mobSpells, mobIdx);
        if (sp) then
            mobIdx = nextIdx;
            Core.auto(string.format('/ma "%s" <t>', sp));
        end
    else
        local sp, nextIdx = Core.nextLearnedSpell(selfSpells, selfIdx);
        if (sp) then
            selfIdx = nextIdx;
            Core.auto(string.format('/ma "%s" <me>', sp));
        end
    end
end

sets.Idle = {
    Head="Walahra Turban", Neck="Uggalepih Pendant", Ear1="Loquac. Earring", Ear2="Snow Ear",
    Body="Duelist's Tabard", Hands="Duelist's Gloves", Ring1="Ether Ring", Ring2="Diamond Ring",
    Back="Errant Cape", Waist="Sacro Cord", Legs="Duelist's Tights", Feet="Herald's Gaiters",
    Main="Joyeuse", Sub="Genbu's Shield", Ammo="Fire Bomblet",
};
sets.Movement = { Feet="Herald's Gaiters" };
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.Resting = { Head="Duelist's Chapeau", Waist="Penitent's Rope" };
sets.TP = {
    Head="Walahra Turban", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Suppanomimi",
    Body="Duelist's Tabard", Hands="Dusk Gloves", Ring1="Rajas Ring", Ring2="Sniper's Ring",
    Back="Cerberus Mantle", Waist="Swift Belt", Legs="Homam Cosciales", Feet="Homam Gambieras",
    Main="Joyeuse", Sub="Genbu's Shield",
};

sets.Precast = { FastCast = { Head="Duelist's Chapeau", Ear1="Loquac. Earring", Body="Duelist's Tabard", Hands="Duelist's Gloves", Legs="Duelist's Tights" } };
-- Midcast: layer Core stat templates with RDM AF overlays.
-- Duelist's set adds enhancing/enfeebling skill, which stacks on top.
sets.Midcast = {
    Cure = Core.layer(Core.STAT_MND, { Legs="Duelist's Tights" }),
    ['Enhancing Magic'] = { Head="Duelist's Chapeau", Neck="Colossus's Torque",
                            Body="Duelist's Tabard", Hands="Duelist's Gloves" },
    ['Enfeebling Magic'] = Core.layer(Core.STAT_INT, {
        Head="Duelist's Chapeau",     -- Enf skill
        Neck="Uggalepih Pendant",     -- MACC
        Body="Duelist's Tabard",      -- MP
        Hands="Duelist's Gloves",     -- Enf skill
        Feet="Duelist's Boots",       -- Enf skill
    }),
    ['Elemental Magic'] = Core.STAT_INT,
    ['Dark Magic'] = Core.layer(Core.STAT_INT, {
        Head="Duelist's Chapeau", Neck="Uggalepih Pendant",
    }),
    Utsusemi = { Head="Walahra Turban" },
};

sets.WS = {};
sets.WS.Default = {
    Head="Optical Hat", Neck="Peacock Amulet", Ear1="Brutal Earring", Ear2="Merman's Earring",
    Body="Duelist's Tabard", Hands="Dusk Gloves", Ring1="Rajas Ring", Ring2="Woodsman Ring",
    Back="Cerberus Mantle", Waist="Warwolf Belt", Legs="Byakko's Haidate", Feet="Rutter Sabatons",
};
sets.WS["Vorpal Blade"]   = sets.WS.Default;
sets.WS["Swift Blade"]    = sets.WS.Default;
sets.WS["Savage Blade"]   = sets.WS.Default;
sets.WS["Chant du Cygne"] = sets.WS.Default;
sets.WS["Death Blossom"]  = sets.WS.Default;   -- Rapier

sets.JA = {};
sets.JA["Chainspell"] = { Body="Warlock's Tabard" };
sets.JA["Convert"]    = { Body="Duelist's Tabard" };
sets.JA["Composure"]  = { Head="Duelist's Chapeau" };
sets.JA["Saboteur"]   = { Hands="Duelist's Gloves" };

profile.OnLoad = function()
    gSettings.AllowAddSet=true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Core.registerTrainer(rdmTrainer);
    Sub.echo("[Chharizard RDM] loaded.");
end
profile.OnUnload = function()
    Core.unregisterTrainer(); Core.training = false;
    Sub.echo("[Chharizard RDM] unloaded.");
end
profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'mp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); end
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
    if (sp.Name:contains('Cure')) then
        gFunc.EquipSet(sets.Midcast.Cure);
    elseif (sp.Skill and sets.Midcast[sp.Skill]) then
        gFunc.EquipSet(sets.Midcast[sp.Skill]);
    elseif (sp.Name:contains('Utsusemi')) then
        gFunc.EquipSet(sets.Midcast.Utsusemi);
    end
end
profile.HandleCommand = function(args)
    if (#args<1) then return; end
    if (Core.handleCommand(args)) then return; end   -- modes + hidden train
    if (Sub.handleCommand(args)) then return; end
    if (args[1]:lower()=='debug') then Sub.debug(); end
end
Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
