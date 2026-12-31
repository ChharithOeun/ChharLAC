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
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.Resting = { Head="Nashira Turban", Body="Dalmatica", Waist="Penitent's Rope" };
sets.TP = sets.Idle;

sets.Precast = {
    FastCast = { Ear1="Loquac. Earring", Body="Dalmatica", Legs="Nashira Seraweels" },
};
-- Midcast: layer Core stat templates (MND/INT/CHR) with per-spell polish.
-- Phoenix magic.lua: MND drives Cure power, INT drives nuke dmg, Healing
-- Magic skill drives both Cure power and Esuna/Erase success.
sets.Midcast = {
    -- Cures: MND + Cure Potency stack.  Loquac Ear1 kept for FastCast tail.
    Cure       = Core.layer(Core.STAT_MND, { Ear1="Loquac. Earring" }),
    -- Healing-skill overlay (applied by resolveMidcast for any Healing Magic
    -- including Esuna/Erase).  Same base as Cure for simplicity.
    ['Healing Magic'] = Core.STAT_MND,

    -- Enhancing: Enh skill + duration; Cleric's Belt + Nashira buffs song dur.
    ['Enhancing Magic'] = { Head="Nashira Turban", Neck="Colossus's Torque",
                            Body="Nashira Manteel", Hands="Nashira Gages",
                            Waist="Cleric's Belt" },

    -- Enfeebling: MACC first, then INT for landing stones etc.
    ['Enfeebling Magic'] = Core.layer(Core.STAT_INT, {
        Head="Nashira Turban", Neck="Uggalepih Pendant",
        Body="Nashira Manteel", Hands="Nashira Gages",
    }),

    -- Elemental (Banish-shaped DD): INT/MATT template.
    ['Elemental Magic'] = Core.STAT_INT,

    -- Divine Magic: Banish/Holy -- MND drives damage per Phoenix.
    ['Divine Magic'] = Core.layer(Core.STAT_MND, {
        Neck="Uggalepih Pendant",   -- MACC trumps MND on resist floors
    }),

    Utsusemi   = { Head="Walahra Turban" },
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
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Core.registerTrainer(whmTrainer);
    Sub.echo("[Chharizard WHM] loaded.");
end
profile.OnUnload = function()
    Core.unregisterTrainer(); Core.training = false;
    Sub.echo("[Chharizard WHM] unloaded.");
end
profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'mp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); end
profile.HandleWeaponskill = function() gFunc.EquipSet(Core.resolveWS(sets, gData.GetAction().Name)); end
profile.HandleAbility = function()
    local ja = gData.GetAction().Name;
    if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end
profile.HandlePrecast = function() gFunc.EquipSet(sets.Precast.FastCast); end
profile.HandleMidcast = function()
    local sp = gData.GetAction();
    -- Cures first (name match wins over skill since all Cures are Healing).
    if (sp.Name:contains('Cure') or sp.Name:contains('Cura')) then
        gFunc.EquipSet(sets.Midcast.Cure);
    elseif (sp.Skill and sets.Midcast[sp.Skill]) then
        gFunc.EquipSet(sets.Midcast[sp.Skill]);          -- 'Enhancing Magic' / 'Elemental Magic' / etc.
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
