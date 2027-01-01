--[[
ChharBurst -- shows the magic burst window and your best spell for it.

When a skillchain closes on your alliance's target, a small window shows the
chain, the seconds left and the strongest spell you can land in time.  Bind one
key to cast it:

  /bind F9 /chb cast

  /chb              show or hide the window
  /chb cast         cast the suggested spell (one press, one spell)
  /chb auto         cast by itself, until you log out or type it again
  /chb help

Auto is off every time the addon loads.  Casting without a key press is
automation, and servers can treat that as botting.

Started from autoMB by ekrividus (Windower, MIT).
]]--

addon.name     = 'chharburst';
addon.author   = 'Chharizard';
addon.version  = '2.0.0';
addon.desc     = 'Magic burst window and spell suggestion.';
addon.commands = { '/chharburst', '/chb' };

require('common');
local chat     = require('chat');
local settings = require('settings');
local ui       = require('chharui');

local config = settings.load(T{ window = true });
settings.register('settings', 'chharburst_settings', function(s)
    if (s) then config = s; end
end);

local function say(text) print(chat.header('ChharBurst'):append(chat.message(text))); end
local function complain(text) print(chat.header('ChharBurst'):append(chat.error(text))); end

-- Skillchain message ids and the elements that burst on them.
local CHAINS = {
    [288] = { 'Light', 'Light', 'Fire', 'Wind', 'Thunder' },
    [289] = { 'Darkness', 'Dark', 'Earth', 'Water', 'Ice' },
    [290] = { 'Gravitation', 'Dark', 'Earth' },
    [291] = { 'Fragmentation', 'Wind', 'Thunder' },
    [292] = { 'Distortion', 'Water', 'Ice' },
    [293] = { 'Fusion', 'Light', 'Fire' },
    [294] = { 'Compression', 'Dark' },
    [295] = { 'Liquefaction', 'Fire' },
    [296] = { 'Induration', 'Ice' },
    [297] = { 'Reverberation', 'Water' },
    [298] = { 'Transfixion', 'Light' },
    [299] = { 'Scission', 'Earth' },
    [300] = { 'Detonation', 'Wind' },
    [301] = { 'Impaction', 'Thunder' },
};

-- Single target damage spells, strongest first.
local SPELLS = {
    Fire    = { 'Fire IV', 'Fire III', 'Fire II', 'Fire', 'Katon: Ni', 'Katon: Ichi' },
    Ice     = { 'Blizzard IV', 'Blizzard III', 'Blizzard II', 'Blizzard', 'Hyoton: Ni', 'Hyoton: Ichi' },
    Wind    = { 'Aero IV', 'Aero III', 'Aero II', 'Aero', 'Huton: Ni', 'Huton: Ichi' },
    Earth   = { 'Stone IV', 'Stone III', 'Stone II', 'Stone', 'Doton: Ni', 'Doton: Ichi' },
    Thunder = { 'Thunder IV', 'Thunder III', 'Thunder II', 'Thunder', 'Raiton: Ni', 'Raiton: Ichi' },
    Water   = { 'Water IV', 'Water III', 'Water II', 'Water', 'Suiton: Ni', 'Suiton: Ichi' },
    Light   = { 'Holy', 'Banish III', 'Banish II', 'Banish' },
    Dark    = { 'Drain' },
};
local STRONGEST_FIRST = { 'Thunder', 'Ice', 'Fire', 'Wind', 'Water', 'Earth', 'Light', 'Dark' };

local WINDOW     = 10;        -- the server keeps a chain open 10 seconds, 1 less per link
local REACTION   = 0.5;       -- seconds between the key press and the cast starting
local RANGE      = 21;
local burst      = nil;       -- { target, index, name, elements, started, ends, links, used }
local auto       = false;

-- ---------------------------------------------------------------------------
-- Picking a spell
-- ---------------------------------------------------------------------------
local function canCast(spell, left)
    local mm = AshitaCore:GetMemoryManager();
    local player = mm:GetPlayer();
    if (not player:HasSpell(spell.Index) or player:GetMP() < spell.ManaCost) then return nil; end
    if (mm:GetRecast():GetSpellTimer(spell.Index) > 0) then return nil; end
    if (spell.CastTime * 0.25 + REACTION > left) then return nil; end
    local main, sub = spell.LevelRequired[player:GetMainJob() + 1], spell.LevelRequired[player:GetSubJob() + 1];
    if (main > 0 and main < 255 and player:GetMainJobLevel() >= main) then return main; end
    if (sub > 0 and sub < 255 and player:GetSubJobLevel() >= sub) then return sub; end
    return nil;
end

-- The highest level spell that bursts and still fits in the time left.
local function bestSpell(left)
    local best, bestLevel = nil, 0;
    for _, element in ipairs(STRONGEST_FIRST) do
        if (burst.elements[element]) then
            for _, name in ipairs(SPELLS[element]) do
                local spell = AshitaCore:GetResourceManager():GetSpellByName(name, 0);
                local level = spell and canCast(spell, left);
                if (level) then
                    if (level > bestLevel) then best, bestLevel = name, level; end
                    break;
                end
            end
        end
    end
    return best;
end

local function cast()
    local left = burst and burst.ends - os.clock() or 0;
    if (left <= 0) then return; end
    local spell = bestSpell(left);
    if (not spell) then return; end
    local mm = AshitaCore:GetMemoryManager();
    local target = mm:GetEntity():GetServerId(mm:GetTarget():GetTargetIndex(0)) == burst.target and '<t>' or '<bt>';
    AshitaCore:GetChatManager():QueueCommand(1, string.format('/ma "%s" %s', spell, target));
    burst.used = true;
end

-- ---------------------------------------------------------------------------
-- Seeing skillchains
-- ---------------------------------------------------------------------------
local function claimedByUs(index)
    local mm = AshitaCore:GetMemoryManager();
    local claim, party = mm:GetEntity():GetClaimStatus(index), mm:GetParty();
    if (claim == 0) then return false; end
    for i = 0, 17 do
        if (party:GetMemberIsActive(i) == 1 and party:GetMemberServerId(i) == claim) then return true; end
    end
    return false;
end

local function onChain(id, chain)
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    local index = bit.band(id, 0x7FF);
    if (entity:GetServerId(index) ~= id or not claimedByUs(index)) then return; end
    local now = os.clock();
    if (burst and burst.target == id and now - burst.started < 1) then return; end     -- same packet twice
    local links = (burst and burst.target == id and now < burst.ends) and burst.links + 1 or 1;
    local elements = {};
    for i = 2, #chain do elements[chain[i]] = true; end
    burst = { target = id, index = index, name = chain[1], elements = elements, started = now,
              ends = now + math.max(1, WINDOW - links), links = links, used = false };
end

ashita.events.register('packet_in', 'chharburst_packet', function(e)
    if (e.id == 0x00A) then burst = nil; return; end
    if (e.id ~= 0x028) then return; end
    local function bits(at, len) return ashita.bits.unpack_be(e.data_raw, 0, at, len); end
    local at = 150;
    for _ = 1, bits(72, 6) do
        local id, results = bits(at, 32), bits(at + 32, 4);
        at = at + 36;
        for _ = 1, results do
            local extra = bits(at + 85, 1) == 1;
            at = at + 86;
            if (extra) then
                local chain = CHAINS[bits(at + 27, 10)];
                if (chain) then onChain(id, chain); return; end
                at = at + 37;
            end
            at = at + 1 + (bits(at, 1) == 1 and 34 or 0);
        end
    end
end);

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------
local WIDTH = 190;
ashita.events.register('d3d_present', 'chharburst_present', function()
    if (not burst) then return; end
    local now = os.clock();
    local left = burst.ends - now;
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    if (left <= 0 or entity:GetHPPercent(burst.index) == 0) then burst = nil; return; end
    if (auto and not burst.used and now - burst.started > REACTION) then cast(); end
    if (not config.window) then return; end

    local spell = bestSpell(left);
    local far = math.sqrt(entity:GetDistance(burst.index)) > RANGE;
    local ok, err = ui.window('ChharBurst', WIDTH, 48, function(dl, x, y, k)
        local right = x + WIDTH * k;
        ui.text(dl, burst.name, x, y, 12 * k);
        ui.right(dl, string.format('%.1fs', left), right, y + k, 10 * k, left < 3 and ui.PINK or nil);
        ui.bar(dl, x, y + 20 * k, WIDTH * k, 6 * k, left / (burst.ends - burst.started), left < 3 and ui.RED or ui.BLUE);
        ui.text(dl, spell or 'No spell in time', x, y + 32 * k, 11 * k, spell and ui.GOLD or ui.DIM);
        if (far) then ui.right(dl, 'Too far', right, y + 33 * k, 10 * k, ui.PINK); end
    end);
    if (not ok) then
        config.window = false;
        complain('Window turned off after an error: ' .. tostring(err));
    end
end);

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------
ashita.events.register('command', 'chharburst_command', function(e)
    local args = e.command:args();
    if (#args == 0 or (args[1]:lower() ~= '/chb' and args[1]:lower() ~= '/chharburst')) then return; end
    e.blocked = true;
    local sub = (args[2] or ''):lower();
    if (sub == '') then
        config.window = not config.window;
        settings.save();
    elseif (sub == 'cast') then
        cast();
    elseif (sub == 'auto') then
        auto = not auto;
        say('Casting by itself: ' .. (auto and 'on' or 'off'));
    else
        say('/chb -- show or hide the window');
        say('/chb cast -- cast the suggested spell; bind it to a key');
        say('/chb auto -- cast by itself (off each time the addon loads)');
    end
end);

ashita.events.register('unload', 'chharburst_unload', function() settings.save(); end);
