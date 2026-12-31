-- Chharizard BLM - LAC profile (nuker, era)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

sets.Idle = {
    Head="Nashira Turban", Neck="Uggalepih Pendant", Ear1="Loquac. Earring", Ear2="Moldavite Earring",
    Body="Igqira Weskit", Hands="Summoner's Bracers", Ring1="Ether Ring", Ring2="Star Ring",
    Back="Rainbow Cape", Waist="Sacro Cord", Legs="Nashira Seraweels", Feet="Herald's Gaiters",
    Main="Chatoyant Staff", Sub="Caster's Cesti",
};
sets.Movement = { Feet="Herald's Gaiters" };
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.Resting = { Head="Nashira Turban", Body="Dalmatica", Ring1="Dark Ring", Waist="Penitent's Rope" };
sets.TP = sets.Idle;

sets.Precast = {
    FastCast = { Ear1="Loquac. Earring", Body="Summoner's Doublet", Hands="Summoner's Bracers", Legs="Nashira Seraweels" },
};

-- Elemental staves table -- LAC will swap based on element
local staff = {
    Fire="Fire Staff", Ice="Ice Staff", Wind="Wind Staff", Earth="Earth Staff",
    Lightning="Thunder Staff", Water="Water Staff", Light="Light Staff", Dark="Dark Staff",
};

-- Midcast: Phoenix magic.lua -- dINT is the dominant stat for all nukes.
-- Core.STAT_INT is a full ERA-75 INT/MACC/MAB kit; overlay per-element gear
-- on top (Uggalepih for MACC floor, element-obi later for day/weather burst).
sets.Midcast = {
    ['Elemental Magic'] = Core.layer(Core.STAT_INT, {
        Ear1 = "Loquac. Earring",       -- FC tail (BLM gets no innate FC)
        Waist = "Sacro Cord",            -- MP > Elemental Obi floor when off-day
    }),
    ['Enfeebling Magic'] = Core.layer(Core.STAT_INT, {
        Neck = "Uggalepih Pendant",     -- MACC trumps INT here
        Feet = "Summoner's Pigaches",   -- Enfeebling Magic skill
    }),
    ['Enhancing Magic'] = { Neck="Colossus's Torque", Body="Nashira Manteel",
                            Hands="Nashira Gages" },
    ['Dark Magic'] = Core.layer(Core.STAT_INT, {
        Head = "Nashira Turban",
        Neck = "Uggalepih Pendant",     -- Drain/Aspir want MACC
    }),
    -- Cures while subbed -- MND wins (just like WHM).
    Cure = Core.layer(Core.STAT_MND, { Ear1="Loquac. Earring" }),
    Utsusemi = { Head="Walahra Turban" },
};

sets.WS = { Default = { Head="Walahra Turban", Body="Igqira Weskit" } };

sets.JA = {};
sets.JA["Manafont"]        = { Body="Sorcerer's Coat" };
sets.JA["Elemental Seal"]  = { Head="Sorcerer's Petasos" };
sets.JA["Convert"]         = {};

-- Hidden trainer: cycles single-target nukes (Elemental) + Drain (Dark). All
-- self-cast to burn MP for skillup. `/lac fwd train on`. Hidden from help.
-- BLM trainer: nukes cycle on a targeted mob; when no mob is targeted,
-- idle out (no self-cast fallback -- all BLM spells need <t>).  Drain
-- joins the rotation at MP > 20%.  Aurora-safe via Core.auto.
local trainSpells = { 'Stone', 'Water', 'Aero', 'Fire', 'Blizzard', 'Thunder', 'Drain' };
local trainIdx    = 1;
local function blmTrainer(ply, party)
    if (not Core.hasValidMobTarget()) then return; end
    if (Core.handleRestCycle(ply, party)) then return; end
    -- Skip any tier the player hasn't learned yet.
    local sp, nextIdx = Core.nextLearnedSpell(trainSpells, trainIdx);
    if (sp) then
        trainIdx = nextIdx;
        Core.auto(string.format('/ma "%s" <t>', sp));
    end
end

profile.OnLoad = function()
    gSettings.AllowAddSet=true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Core.registerTrainer(blmTrainer);
    Sub.echo("[Chharizard BLM] loaded.");
end
profile.OnUnload = function()
    Core.unregisterTrainer(); Core.training = false;
    Sub.echo("[Chharizard BLM] unloaded.");
end
profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'mp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); end
profile.HandleWeaponskill = function() gFunc.EquipSet(Core.resolveWS(sets, gData.GetAction().Name)); end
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
        -- Element-matched staff overlay for nukes; adds MAB on matching day.
        if (sp.Skill == 'Elemental Magic' and sp.Element and staff[sp.Element]) then
            gFunc.EquipSet({ Main = staff[sp.Element] });
        end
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
