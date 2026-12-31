-- Chharizard SMN - LAC profile (avatars, era)
local profile = {}; local sets = {}; profile.Sets = sets;
local Sub = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/subjob_features.lua');
local Core = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/_template/lac_core.lua');
local Avatar = dofile(AshitaCore:GetInstallPath() .. 'config/addons/luashitacast/Chharizard_3679/smn_avatar.lua');

-- Hidden trainer: summon -> release loop for Summoning Magic skillup.
-- Each summon counts as a magic cast attempt, which grants a skillup
-- roll.  Carbuncle has no MP cost to summon and perpetuation is cheap,
-- so the cycle is sustainable at low level.  Toggle via
-- /lac fwd train toggle (silent).  Stops silently if MP too low (handled
-- by Core.handleRestCycle).
local smnSpells = { 'Carbuncle' };   -- grows as avatars are learned
local smnIdx    = 1;
local function smnTrainer(ply, party)
    if (Core.handleRestCycle(ply, party)) then return; end
    local pet = nil;
    pcall(function() pet = gData.GetPet(); end);
    if (pet) then
        -- Avatar is out -- release it.  The server consumes the Release JA
        -- but it's unrelated to skillup; it just frees us to re-summon.
        Core.auto('/pet "Release" <me>');
        return;
    end
    local sp, nextIdx = Core.nextLearnedSpell(smnSpells, smnIdx);
    if (sp) then
        smnIdx = nextIdx;
        Core.auto(string.format('/ma "%s" <me>', sp));
    end
end

sets.Idle = {
    Head="Nashira Turban", Neck="Uggalepih Pendant", Ear1="Loquac. Earring", Ear2="Moldavite Earring",
    Body="Summoner's Doublet", Hands="Summoner's Bracers", Ring1="Ether Ring", Ring2="Star Ring",
    Back="Summoner's Doublet", Waist="Sacro Cord", Legs="Nashira Seraweels", Feet="Herald's Gaiters",
    Main="Chatoyant Staff", Sub="Caster's Cesti",
};
sets.Movement = { Feet="Herald's Gaiters" };
sets.Mount    = {};   -- worn while riding; fill in what you like
sets.MovementTown = {};   -- extra pieces while moving in a nation city
sets.Costume  = {};   -- worn while in a costume
sets.Resting = { Head="Nashira Turban", Body="Dalmatica", Waist="Penitent's Rope" };
sets.TP = sets.Idle;

-- Pet perpetuation reduction
sets.Perp = {
    Head="Summoner's Horn", Body="Summoner's Doublet", Hands="Summoner's Bracers", Legs="Summoner's Spats", Feet="Summoner's Pigaches",
    Ring1="Sattva Ring", Waist="Warlock's Sash",
};

sets.Precast = { FastCast = { Ear1="Loquac. Earring", Body="Summoner's Doublet" } };
-- BP Rage/Ward scale from Summoning skill + Pet: MAB/Pot, NOT master INT.
-- The full Summoner's AF set is the right base.  Cure uses master MND
-- when subbed /WHM.
sets.Midcast = {
    BloodPactRage = { Head="Summoner's Horn", Body="Summoner's Doublet",
                      Hands="Summoner's Bracers", Legs="Summoner's Spats",
                      Feet="Summoner's Pigaches" },
    BloodPactWard = { Head="Summoner's Horn", Body="Summoner's Doublet",
                      Hands="Summoner's Bracers" },
    Cure = Core.STAT_MND,
    ['Enhancing Magic'] = { Neck="Colossus's Torque" },
    Utsusemi = { Head="Walahra Turban" },
};

sets.WS = { Default = { Head="Nashira Turban", Body="Summoner's Doublet" } };

sets.JA = {};
sets.JA["Astral Flow"] = { Feet="Summoner's Pigaches" };
sets.JA["Elemental Siphon"] = { Head="Summoner's Horn" };

profile.OnLoad = function()
    gSettings.AllowAddSet=true;
    Core.ensurePlugin('NoBlink');  -- anti-flicker across gear swaps
    Avatar.hook(); Avatar.hookHUD();
    Core.registerTrainer(smnTrainer);
    Sub.echo("[Chharizard SMN] loaded (avatar HUD + BP tracker active).");
end
profile.OnUnload = function()
    Avatar.unhook();
    Core.unregisterTrainer(); Core.training = false;
    Sub.echo("[Chharizard SMN] unloaded.");
end

local lastAutoFire = 0;
local function autoTick()
    local now = os.time();
    if ((now - lastAutoFire) < 2) then return; end
    -- Auto-Release at low MP floor
    if (Avatar.autoRelease and Avatar.shouldRelease()
        and Avatar.recastReady('Release')) then
        AshitaCore:GetChatManager():QueueCommand(1, '/ja "Release" <me>');
        Sub.echo(string.format('[SMN] Auto-Release (MP %d%% < %d%%)',
            Avatar.playerMPP(), Avatar.releaseMppFloor));
        lastAutoFire = now;
        return;
    end
    -- Auto-Siphon (free MP) when ready and we have an avatar out
    if (Avatar.autoSiphon and Avatar.canSiphon()) then
        AshitaCore:GetChatManager():QueueCommand(1, '/ja "Elemental Siphon" <me>');
        Sub.echo('[SMN] Auto-Siphon');
        lastAutoFire = now;
    end
end
profile._autoTick = autoTick;

profile.HandleDefault = function()
    local pet = gData.GetPet();
    if (pet) then gFunc.EquipSet(sets.Perp);
    else gFunc.EquipSet(sets.Idle); end
    if (gData.GetPlayer().IsMoving) then gFunc.EquipSet(sets.Movement); end
    if (gData.GetPlayer().Status == 'Resting') then Core.applyResting(sets, 'mp'); end
    autoTick();
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleEngaged = function()
    gFunc.EquipSet(sets.TP);
    autoTick();
    Sub.tick(true);
    Core.tick();   -- trainer + auto-ranged
end
profile.HandleWeaponskill = function() gFunc.EquipSet(Core.resolveWS(sets, gData.GetAction().Name)); end
profile.HandleAbility = function()
    local ja = gData.GetAction().Name; if (sets.JA[ja]) then gFunc.EquipSet(sets.JA[ja]); end
end
profile.HandlePrecast = function() gFunc.EquipSet(sets.Precast.FastCast); end
profile.HandleMidcast = function()
    local sp = gData.GetAction();
    if (sp.Skill == 'BloodPactRage') then gFunc.EquipSet(sets.Midcast.BloodPactRage);
    elseif (sp.Skill == 'BloodPactWard') then gFunc.EquipSet(sets.Midcast.BloodPactWard);
    elseif (sp.Name:contains('Cure')) then gFunc.EquipSet(sets.Midcast.Cure);
    elseif (sp.Skill and sets.Midcast[sp.Skill]) then gFunc.EquipSet(sets.Midcast[sp.Skill]);
    elseif (sp.Name:contains('Utsusemi')) then gFunc.EquipSet(sets.Midcast.Utsusemi); end
end
profile.HandleCommand = function(args)
    if (#args<1) then return; end
    if (Core.handleCommand(args)) then return; end   -- modes + hidden train
    if (Sub.handleCommand(args)) then return; end
    local sub = args[1]:lower();
    local function tri(f, w)
        if (w=='on') then return true; end
        if (w=='off') then return false; end
        return not f;
    end
    local w2 = args[2] and args[2]:lower() or nil;

    if (sub=='auto') then
        Avatar.autoRelease = not Avatar.autoRelease;
        Avatar.autoSiphon  = Avatar.autoRelease;
        Sub.echo('[SMN] Auto (Release + Siphon): '
              .. (Avatar.autoRelease and 'ON' or 'OFF'));
        return;
    end
    if (sub=='release') then
        Avatar.autoRelease = tri(Avatar.autoRelease, w2);
        Sub.echo('[SMN] Auto-Release: ' .. (Avatar.autoRelease and 'ON' or 'OFF')
              .. ' (fires below ' .. Avatar.releaseMppFloor .. '% MP)');
        return;
    end
    if (sub=='siphon') then
        Avatar.autoSiphon = tri(Avatar.autoSiphon, w2);
        Sub.echo('[SMN] Auto-Siphon: ' .. (Avatar.autoSiphon and 'ON' or 'OFF'));
        return;
    end
    if (sub=='floor' and args[2]) then
        local n = tonumber(args[2]);
        if (n and n>0 and n<=100) then
            Avatar.releaseMppFloor = n;
            Sub.echo('[SMN] Release floor set to ' .. n .. '% MP');
        end
        return;
    end
    if (sub=='hud') then
        local on = Avatar.toggleHUD(w2=='on' and true or w2=='off' and false or nil);
        Sub.echo('[SMN] Avatar HUD: ' .. (on and 'ON' or 'OFF'));
        return;
    end
    if (sub=='avatar' or sub=='config') then
        for _, line in ipairs(Avatar.snapshot()) do Sub.echo('[SMN] ' .. line); end
        return;
    end
    if (sub=='debug') then Sub.debug(); return; end

    Sub.echo('[SMN] Unknown: ' .. sub
          .. '  (auto|release|siphon|floor|hud|avatar|debug)');
end
Core.install(profile, sets);   -- shared Sneak / Mount / ranged / claim
return profile;
