-- Chharizard SCH - LAC profile (scholar, stratagems, WoTG)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub  = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');

-- Hidden trainer: Grimoire-aware rotation.  Phoenix SCH buffs:
--   Light Arts  -> Healing / Enhancing / Divine get recast/potency boost
--   Dark Arts   -> Elemental / Enfeebling / Dark get recast/potency boost
-- The trainer rotates the matching-school spells so the Arts buff isn't
-- wasted.  When neither is up (lvl <5 or just zoned), fall back to a
-- school-agnostic Cure/Stone split.  Toggle via /lac fwd train toggle.
local LIGHT_SELF = { 'Cure', 'Protect' };                -- Healing + Enhancing on <me>
local LIGHT_MOB  = { 'Banish', 'Dia' };                   -- Divine + Enfeebling on <t>
local DARK_SELF  = { 'Stoneskin', 'Aquaveil', 'Blink' }; -- Enhancing fallback at low lvl
local DARK_MOB   = { 'Stone', 'Water', 'Aero', 'Dia' };   -- Elemental + Enfeebling on <t>
local NEUTRAL_SELF = { 'Cure', 'Protect' };
local NEUTRAL_MOB  = { 'Stone', 'Dia' };

local lsI, lmI, dsI, dmI, nsI, nmI = 1, 1, 1, 1, 1, 1
local function schTrainer(ply, party)
    if (Core.handleRestCycle(ply, party)) then return; end
    local hasLight = Core.hasBuff('Light Arts') or Core.hasBuff('Addendum: White');
    local hasDark  = Core.hasBuff('Dark Arts')  or Core.hasBuff('Addendum: Black');
    local self, mob, selfI, mobI, writeback;
    if (hasLight) then
        self, mob = LIGHT_SELF, LIGHT_MOB;
        selfI, mobI = lsI, lmI;
        writeback = function(ns, nm) lsI, lmI = ns or lsI, nm or lmI; end;
    elseif (hasDark) then
        self, mob = DARK_SELF, DARK_MOB;
        selfI, mobI = dsI, dmI;
        writeback = function(ns, nm) dsI, dmI = ns or dsI, nm or dmI; end;
    else
        self, mob = NEUTRAL_SELF, NEUTRAL_MOB;
        selfI, mobI = nsI, nmI;
        writeback = function(ns, nm) nsI, nmI = ns or nsI, nm or nmI; end;
    end
    if (Core.hasValidMobTarget()) then
        local sp, ni = Core.nextLearnedSpell(mob, mobI);
        if (sp) then
            writeback(nil, ni);
            Core.auto(string.format('/ma "%s" <t>', sp));
        end
    else
        local sp, ni = Core.nextLearnedSpell(self, selfI);
        if (sp) then
            writeback(ni, nil);
            Core.auto(string.format('/ma "%s" <me>', sp));
        end
    end
end

sets.Idle = {
    Head="Nashira Turban", Neck="Uggalepih Pendant", Ear1="Loquac. Earring", Ear2="Moldavite Earring",
    Body="Scholar's Gown", Hands="Scholar's Bracers", Ring1="Ether Ring", Ring2="Star Ring",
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
    FastCast = { Ear1="Loquac. Earring", Body="Scholar's Gown", Legs="Nashira Seraweels" },
};
-- Midcast: Core templates + SCH AF overlays.  Scholar's Mortarboard (AF
-- head) is a keep in every midcast -- MP recovered while healing +3 for
-- rest cycles, and skill boost while casting.
sets.Midcast = {
    Cure = Core.layer(Core.STAT_MND, {
        Head="Scholar's Mortarboard", Body="Scholar's Gown",
        Hands="Scholar's Bracers", Legs="Scholar's Pants",
        Feet="Scholar's Loafers",
    }),
    ['Enhancing Magic'] = { Head="Scholar's Mortarboard",
                            Neck="Colossus's Torque", Body="Scholar's Gown" },
    ['Enfeebling Magic'] = Core.layer(Core.STAT_INT, {
        Head="Scholar's Mortarboard", Neck="Uggalepih Pendant",
        Body="Scholar's Gown",
    }),
    ['Elemental Magic'] = Core.layer(Core.STAT_INT, {
        Head="Scholar's Mortarboard", Body="Scholar's Gown",
    }),
    ['Dark Magic'] = Core.layer(Core.STAT_INT, {
        Head="Scholar's Mortarboard", Body="Scholar's Gown",
    }),
    ['Divine Magic'] = Core.layer(Core.STAT_MND, {
        Neck="Uggalepih Pendant",  -- MACC
    }),
    Helix = Core.layer(Core.STAT_INT, {
        Head="Scholar's Mortarboard", Body="Scholar's Gown",
        Hands="Scholar's Bracers",
    }),
    Utsusemi = { Head="Walahra Turban" },
};

sets.WS = { Default = { Head="Scholar's Mortarboard", Body="Scholar's Gown" } };

sets.JA = {};
sets.JA["Light Arts"]     = { Body="Scholar's Gown" };
sets.JA["Dark Arts"]      = { Body="Scholar's Gown" };
sets.JA["Sublimation"]    = { Head="Scholar's Mortarboard" };
sets.JA["Tabula Rasa"]    = { Legs="Scholar's Pants" };
sets.JA["Enlightenment"]  = { Body="Scholar's Gown" };
-- Stratagems (free arts; gear doesn't matter but keep hook)
sets.JA["Penury"]      = { Legs="Scholar's Pants" };
sets.JA["Parsimony"]   = { Legs="Scholar's Pants" };
sets.JA["Celerity"]    = { Feet="Scholar's Loafers" };
sets.JA["Alacrity"]    = { Feet="Scholar's Loafers" };
sets.JA["Rapture"]     = { Head="Scholar's Mortarboard" };
sets.JA["Ebullience"]  = { Head="Scholar's Mortarboard" };

profile.OnLoad = function()
    gSettings.AllowAddSet = true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Core.registerTrainer(schTrainer);
    if (not Sub.jobLive('SCH')) then
        Sub.echo("[Chharizard SCH] WARNING: SCH not yet unlocked on server '"..Sub.server..
              "' (WoTG content). Profile loaded but you can't play the job here.");
    end
    Sub.echo("[Chharizard SCH] loaded.");
end
profile.OnUnload = function()
    Core.unregisterTrainer(); Core.training = false;
    Sub.echo("[Chharizard SCH] unloaded.");
end

profile.HandleDefault = function()
    gFunc.EquipSet(Core.resolveIdle(sets, 'mp'));  -- Idle+Movement+Resting in one swap
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function() gFunc.EquipSet(sets.TP); Sub.tick(true); Core.tick(); end  -- trainer + auto-ranged
profile.HandleWeaponskill = function() gFunc.EquipSet(Core.resolveWS(sets, gData.GetAction().Name)); end
profile.HandleAbility = function()
    local ja = gData.GetAction().Name; if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end
profile.HandlePrecast = function() gFunc.EquipSet(sets.Precast.FastCast); end
profile.HandleMidcast = function()
    local sp = gData.GetAction();
    if (sp.Name:contains('Cure') or sp.Name:contains('Cura')) then
        gFunc.EquipSet(sets.Midcast.Cure);
    elseif (sp.Name:contains('Helix')) then
        gFunc.EquipSet(sets.Midcast.Helix);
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
