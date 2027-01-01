--[[
ChharTarget -- placeholder, notorious monster and respawn information.

Target a monster and the window tells you if it is a placeholder, for which NM
and at what chance, or when a timed NM comes back.  Kills you see start a timer.
On Blue Mage it also shows spells you can still learn from the target.

  /ct               show or hide the window
  /ct nm <name>     look up an NM
  /ct timers        list the running timers
  /ct clear         forget the timers
  /ct id            show the id of every monster you target, or only useful ones
  /ct help

The data comes from the Phoenix server source (see ph_database.lua).
Started as a port of TargetInfo by Arcon (Windower).
]]--

addon.name     = 'chhartarget';
addon.author   = 'Chharizard';
addon.version  = '2.0.0';
addon.desc     = 'Placeholder, NM and respawn information for your target.';
addon.commands = { '/chhartarget', '/ct' };

require('common');
local chat     = require('chat');
local settings = require('settings');
local ui       = require('chharui');
local data     = require('ph_database');
local learn    = require('blu_from_checkmate');

local BLU       = 16;
local MONSTER   = 0x10;                                    -- spawn flag
local DEATHS    = { [6] = true, [20] = true };             -- "defeats", "falls to the ground"
local MAX_LINES = 4;

-- deaths[id] = time of death, kept between sessions
local config = settings.load(T{ window = true, ids = true, deaths = T{} });
settings.register('settings', 'chhartarget_settings', function(s)
    if (s) then config = s; end
end);

local function say(text) print(chat.header('ChharTarget'):append(chat.message(text))); end
local function complain(text) print(chat.header('ChharTarget'):append(chat.error(text))); end

-- 42s, 12m, 3h 05m
local function span(seconds)
    seconds = math.max(0, math.floor(seconds));
    if (seconds < 60) then return seconds .. 's'; end
    if (seconds < 600) then return string.format('%d:%02d', math.floor(seconds / 60), seconds % 60); end
    if (seconds < 3600) then return math.floor(seconds / 60) .. 'm'; end
    return string.format('%dh %02dm', math.floor(seconds / 3600), math.floor(seconds % 3600 / 60));
end

local function hex(id) return string.format('%03X', bit.band(id, 0xFFF)); end
local function zoneOf(id) return bit.band(bit.rshift(id, 12), 0xFFF); end

-- ---------------------------------------------------------------------------
-- Timers
-- ---------------------------------------------------------------------------
-- When this one is back: first possible time, last possible time.
local function window(id)
    local died = config.deaths[id];
    if (not died) then return nil; end
    local nm, ph = data.nm[id], data.ph[id];
    if (nm and nm[4]) then return died + nm[4], died + nm[5]; end
    if (nm) then return died + nm[3], died + nm[3]; end
    return died + ph[1], died + ph[1];
end

-- A timer is over 2 minutes after a placeholder is back, or after an NM window ends.
local function expired(id)
    local _, last = window(id);
    return not last or os.time() > last + 120;
end

ashita.events.register('packet_in', 'chhartarget_packet', function(e)
    if (e.id ~= 0x029) then return; end
    local id = struct.unpack('L', e.data, 0x08 + 1);
    if (not DEATHS[bit.band(struct.unpack('H', e.data, 0x18 + 1), 0x3FF)]) then return; end
    if (not data.nm[id] and not data.ph[id]) then return; end
    config.deaths[id] = os.time();
    for old in pairs(config.deaths) do
        if (expired(old)) then config.deaths[old] = nil; end
    end
    settings.save();
end);

-- Running timers, soonest first.  Zone is optional.
local function timers(zone)
    local list, now = {}, os.time();
    for id in pairs(config.deaths) do
        if (not expired(id) and (not zone or zoneOf(id) == zone)) then
            local from, to = window(id);
            local nm = data.nm[id];
            local name = nm and nm[1] or (data.nm[data.ph[id][2]][1] .. ' PH');
            local text = (now < from and span(from - now)) or (to > from and 'by ' .. span(to - now)) or 'up';
            list[#list + 1] = { id = id, name = name, text = text, open = now >= from, from = from };
        end
    end
    table.sort(list, function(a, b) return a.from < b.from; end);
    return list;
end

-- ---------------------------------------------------------------------------
-- What to say about a monster
-- ---------------------------------------------------------------------------
-- A placeholder can have several spawn points of the same NM: add those up.
local function placeholderFor(id)
    local result, byName = {}, {};
    local ph = data.ph[id];
    for i = 2, #ph do
        local nm = data.nm[ph[i]];
        local entry = byName[nm[1]];
        if (not entry) then
            entry = { name = nm[1], chance = 0, wait = nil };
            byName[nm[1]] = entry;
            result[#result + 1] = entry;
        end
        local from = window(ph[i]);
        if (from and from > os.time()) then entry.wait = math.min(entry.wait or from, from);
        else entry.chance = entry.chance + (nm[2] or 0); end
    end
    return result;
end

local function placeholdersOf(id)
    local list = {};
    for ph, entry in pairs(data.ph) do
        for i = 2, #entry do if (entry[i] == id) then list[#list + 1] = hex(ph); end end
    end
    table.sort(list);
    return list;
end

local function returns(nm)
    if (nm[4] == nm[5]) then return span(nm[4]); end
    return span(nm[4]) .. ' to ' .. span(nm[5]);
end

local function spellsToLearn(name)
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    if (player:GetMainJob() ~= BLU and player:GetSubJob() ~= BLU) then return {}; end
    local entry, list = learn[name:lower()], {};
    for _, spell in ipairs(entry and entry.spells or {}) do
        if (not player:HasSpell(spell.id)) then list[#list + 1] = spell; end
    end
    return list;
end

-- Lines for the target: { left, right, colour of the right side }
local cached = { id = 0, at = 0, lines = {} };
local function targetLines()
    local mm = AshitaCore:GetMemoryManager();
    local index = mm:GetTarget():GetTargetIndex(0);
    local entity = mm:GetEntity();
    if (index == 0 or bit.band(entity:GetSpawnFlags(index), MONSTER) == 0) then return {}; end
    local id, name = entity:GetServerId(index), entity:GetName(index);
    if (not name or name == '') then return {}; end
    if (cached.id == id and os.clock() - cached.at < 0.5) then return cached.lines; end

    local lines = {};
    local nm = data.nm[id];
    if (data.ph[id]) then
        lines[#lines + 1] = { 'Placeholder', hex(id), ui.DIM };
        for _, entry in ipairs(placeholderFor(id)) do
            if (entry.chance > 0) then lines[#lines + 1] = { entry.name, string.format('%g%%', entry.chance), ui.GOLD };
            else lines[#lines + 1] = { entry.name, entry.wait and 'in ' .. span(entry.wait - os.time()) or '', ui.PINK }; end
        end
    elseif (nm) then
        lines[#lines + 1] = { 'Notorious Monster', hex(id), ui.DIM };
        if (nm[4]) then lines[#lines + 1] = { 'Returns in', returns(nm), ui.GOLD };
        else
            lines[#lines + 1] = { 'Placeholder', table.concat(placeholdersOf(id), ' '), ui.GOLD };
            lines[#lines + 1] = { string.format('%g%% per kill', nm[2]), nm[3] > 0 and 'after ' .. span(nm[3]) or '', ui.GOLD };
        end
    elseif (config.ids) then
        lines[#lines + 1] = { name, hex(id), ui.DIM };
    end
    for _, spell in ipairs(spellsToLearn(name)) do
        lines[#lines + 1] = { 'Learn ' .. spell.name, 'Lv' .. spell.lvl, ui.LIME };
    end
    cached = { id = id, at = os.clock(), lines = lines };
    return lines;
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------
local WIDTH, ROW = 190, 15;
ashita.events.register('d3d_present', 'chhartarget_present', function()
    if (not config.window) then return; end
    local zone = AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0);
    if (zone == 0) then return; end
    local lines, running = targetLines(), timers(zone);
    local shown = math.min(#running, MAX_LINES);
    if (#lines == 0 and shown == 0) then return; end

    local gap = (#lines > 0 and shown > 0) and 6 or 0;
    local ok, err = ui.window('ChharTarget', WIDTH, (#lines + shown) * ROW + gap + 2, function(dl, x, y, k)
        local right = x + WIDTH * k;
        for _, line in ipairs(lines) do
            ui.text(dl, line[1], x, y, 10 * k);
            ui.right(dl, line[2], right, y, 10 * k, line[3]);
            y = y + ROW * k;
        end
        if (gap > 0) then
            ui.line(dl, x, y + 3 * k, WIDTH * k);
            y = y + gap * k;
        end
        for i = 1, shown do
            local timer = running[i];
            ui.text(dl, timer.name .. ' ' .. hex(timer.id), x, y, 10 * k, ui.DIM);
            ui.right(dl, timer.text, right, y, 10 * k, timer.open and ui.LIME or nil);
            y = y + ROW * k;
        end
    end);
    if (not ok) then
        config.window = false;
        complain('Window turned off after an error: ' .. tostring(err));
    end
end);

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------
local function lookup(name)
    local found = false;
    for id, nm in pairs(data.nm) do
        if (nm[1]:lower():find(name, 1, true)) then
            found = true;
            local zone = AshitaCore:GetResourceManager():GetString('zones.names', zoneOf(id)) or '';
            local how = nm[4] and ('returns ' .. returns(nm) .. ' after it dies')
                or string.format('placeholder %s, %g%% per kill%s', table.concat(placeholdersOf(id), ' '), nm[2],
                    nm[3] > 0 and ', not before ' .. span(nm[3]) .. ' after its last death' or '');
            say(string.format('%s (%s, %s): %s', nm[1], (zone:gsub('%z.*$', '')), hex(id), how));
        end
    end
    if (not found) then complain('No NM called ' .. name .. '.'); end
end

ashita.events.register('command', 'chhartarget_command', function(e)
    local args = e.command:args();
    if (#args == 0 or (args[1]:lower() ~= '/ct' and args[1]:lower() ~= '/chhartarget')) then return; end
    e.blocked = true;
    local sub = (args[2] or ''):lower();
    if (sub == '') then
        config.window = not config.window;
        settings.save();
    elseif (sub == 'id') then
        config.ids = not config.ids;
        cached.id = 0;
        settings.save();
    elseif (sub == 'nm' and args[3]) then
        lookup(table.concat(args, ' ', 3):lower());
    elseif (sub == 'timers') then
        local list = timers();
        if (#list == 0) then say('No timers running.'); end
        for _, timer in ipairs(list) do say(string.format('%s %s: %s', timer.name, hex(timer.id), timer.text)); end
    elseif (sub == 'clear') then
        config.deaths = T{};
        settings.save();
    else
        say('/ct -- show or hide the window');
        say('/ct nm <name> -- look up an NM');
        say('/ct timers, /ct clear -- respawn timers');
        say('/ct id -- ids for every monster, or only useful ones');
    end
end);

ashita.events.register('unload', 'chhartarget_unload', function() settings.save(); end);
