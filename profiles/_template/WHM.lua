-- Chharizard WHM - LAC profile (healer, era)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

-- Hidden trainer: cycles Cure (Healing), Protect (Enhancing).
-- Dia is an enfeeble and cannot self-cast; it's dispatched only when a
-- mob is targeted.  Toggle via `/lac fwd train on` (or `toggle`).
-- Hidden from help.  Aurora-safe (Core.auto no-op).
-- Spells rotated by the trainer.  Unlearned spells are silently skipped
-- via Core.nextLearnedSpell (which also advances the index past them).
local selfSpells = { 'Cure', 'Protect' };
local mobSpells  = { 'Dia' };
local selfIdx, mobIdx = 1, 1;
local function whmTrainer(ply, party)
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
    Head="Nashira Turban", Neck="Uggalepih Pendant", Ear1="Loquac. Earring", Ear2="Moldavite Earring",
    Body="Nashira Manteel", Hands="Summoner's Bracers", Ring1="Ether Ring", Ring2="Star Ring",
    Back="Rainbow Cape", Waist="Sacro Cord", Legs="Nashira Seraweels", Feet="Herald's Gaiters",
    Main="Chatoyant Staff", Sub="Caster's Cesti",
};
sets.Movement = { Feet="Herald's Gaiters" };
sets.Resting = { Head="Nashira Turban", Body="Dalmatica", Waist="Penitent's Rope" };
sets.TP = sets.Idle;

sets.Precast = {
    FastCast = { Ear1="Loquac. Earring", Body="Dalmatica", Legs="Nashira Seraweels" },
};
sets.Midcast = {
    Cure       = { Head="Walahra Turban", Neck="Phalaina Locket", Ear1="Loquac. Earring", Ear2="Moldavite Earring",
                   Body="Alb Cornette", Hands="Summoner's Bracers", Ring1="Ether Ring", Ring2="Star Ring",
                   Back="Nexus Cape", Waist="Cleric's Belt", Legs="Cleric's Pantaloons", Feet="Herald's Gaiters" },
    CureII     = nil,  -- fallback to Cure
    Enhancing  = { Head="Nashira Turban", Neck="Colossus's Torque", Body="Nashira Manteel", Hands="Nashira Gages" },
    Enfeebling = { Head="Nashira Turban", Neck="Uggalepih Pendant", Body="Nashira Manteel", Hands="Nashira Gages", Feet="Summoner's Pigaches" },
    Elemental  = { Head="Walahra Turban", Neck="Uggalepih Pendant", Body="Igqira Weskit", Hands="Summoner's Bracers", Ring1="Star Ring", Feet="Summoner's Pigaches" },
    Divine     = { Head="Nashira Turban", Neck="Uggalepih Pendant", Body="Nashira Manteel" },
    Utsusemi   = { Head="Walahra Turban" },
    Healing    = { Ring1="Ether Ring" },
};

sets.WS = { Default = { Head="Walahra Turban", Body="Nashira Manteel", Hands="Summoner's Bracers" } };

sets.JA = {};
sets.JA["Benediction"]  = { Body="Cleric's Briault" };
sets.JA["Divine Seal"]  = { Head="Cleric's Cap" };
sets.JA["Devotion"]     = { Head="Cleric's Cap" };
sets.JA["Afflatus Solace"] = { Body="Cleric's Briault" };
sets.JA["Afflatus Misery"] = { Body="Cleric's Briault" };

profile.OnLoad = function()
    gSettings.AllowAddSet = true;
    Core.registerTrainer(whmTrainer);
    Sub.echo("[Chharizard WHM] loaded.");
end
profile.OnUnload = function()
    Core.unregisterTrainer(); Core.training = false;
    Sub.echo("[Chharizard WHM] unloaded.");
end
profile.HandleDefault = function()
    gFunc.EquipSet(sets.Idle);
    if (gData.GetPlayer().IsMoving) then gFunc.EquipSet(sets.Movement); end
    if (gData.GetPlayer().Status == 'Resting') then gFunc.EquipSet(sets.Resting); end
    Sub.tick(true);
    Core.trainTick();
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); end
profile.HandleWeaponskill = function() gFunc.EquipSet(sets.WS.Default); end
profile.HandleAbility = function()
    local ja = gData.GetAction().Name;
    if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end
profile.HandlePrecast = function() gFunc.EquipSet(sets.Precast.FastCast); end
profile.HandleMidcast = function()
    local sp = gData.GetAction();
    if (sp.Name:contains('Cure') or sp.Name:contains('Cura')) then gFunc.EquipSet(sets.Midcast.Cure);
    elseif (sp.Skill == 'Enhancing Magic') then gFunc.EquipSet(sets.Midcast.Enhancing);
    elseif (sp.Skill == 'Enfeebling Magic') then gFunc.EquipSet(sets.Midcast.Enfeebling);
    elseif (sp.Skill == 'Elemental Magic') then gFunc.EquipSet(sets.Midcast.Elemental);
    elseif (sp.Skill == 'Divine Magic') then gFunc.EquipSet(sets.Midcast.Divine);
    elseif (sp.Name:contains('Utsusemi')) then gFunc.EquipSet(sets.Midcast.Utsusemi); end
end
profile.HandleCommand = function(args)
    if (#args<1) then return; end
    if (Core.handleCommand(args)) then return; end   -- modes + hidden train
    if (Sub.handleCommand(args)) then return; end
    if (args[1]:lower()=='debug') then Sub.debug(); end
end
return profile;
