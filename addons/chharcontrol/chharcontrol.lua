--[[
ChharControl -- save automaton setups by name and put them back on.

A set is the exact head, frame and attachment in every slot, so rng, tank, whm,
rdm, blm, turtle or any other name you like comes back the way you saved it.

  /cc                 show or hide the window; click a set to equip it.
                      It hides by itself while the automaton is out.
  /cc save <name>     save what the automaton wears now
  /cc equip <name>    equip a set (/cc <name> works too)
  /cc show [name]     list a set, or what is worn now
  /cc list            list your sets
  /cc delete <name>
  /cc stop            stop equipping
  /cc help

The automaton must be deactivated to change equipment; that is a server rule.
Changes go through the game's own equip function, one per second, and each one
is checked before the next.

Reading the equipment in memory and the equip function come from PupSets by
Sippius, which is based on BluSets by atom0s (GPL v3).
]]--

addon.name     = 'chharcontrol';
addon.author   = 'Chharizard';
addon.version  = '2.0.0';
addon.desc     = 'Saves and equips automaton sets by name.';
addon.commands = { '/chharcontrol', '/cc' };

require('common');
local chat     = require('chat');
local ffi      = require('ffi');
local settings = require('settings');
local ui       = require('chharui');

ffi.cdef[[
    typedef uint8_t (__cdecl *chhar_equipex_t)(uint8_t isSubJob, uint16_t jobType, uint16_t index, uint8_t id);
]];

local PUP         = 18;
local SLOTS       = 14;            -- 1 head, 2 frame, 3 to 14 attachments
local STEP        = 1.0;           -- seconds between changes
local PATIENCE    = 4.0;           -- seconds to wait for the server to confirm one
local TRIES       = 3;
local FIRST_NAMES = { 'rng', 'tank', 'whm', 'rdm', 'blm', 'turtle' };

local config = settings.load(T{ sets = T{}, window = true });
settings.register('settings', 'chharcontrol_settings', function(s)
    if (s) then config = s; end
end);

local function say(text) print(chat.header('ChharControl'):append(chat.message(text))); end
local function complain(text) print(chat.header('ChharControl'):append(chat.error(text))); end

-- ---------------------------------------------------------------------------
-- What the automaton wears
-- ---------------------------------------------------------------------------
local EQUIP_OFFSET = ashita.memory.find('FFXiMain.dll', 0, 'C1E1032BC8B0018D????????????B9????????F3A55F5E5B', 10, 0);
local EQUIP_CALL   = ashita.memory.find('FFXiMain.dll', 0, '8B0D????????81EC9C00000085C95356570F??????????8B', 0, 0);
local equipex      = EQUIP_CALL ~= 0 and ffi.cast('chhar_equipex_t', EQUIP_CALL) or nil;

local worn = nil;          -- last setup the server sent

-- 'main', 'sub' or nil
local function pupSlot()
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    if (player:GetMainJob() == PUP) then return 'main'; end
    if (player:GetSubJob() == PUP) then return 'sub'; end
    return nil;
end

local function valid(set)
    return set ~= nil and set[1] > 0 and set[1] < 0x20 and set[2] >= 0x20 and set[2] < 0x30;
end

local function fromMemory()
    if (EQUIP_OFFSET == 0) then return nil; end
    local base = ashita.memory.read_uint32(AshitaCore:GetPointerManager():Get('inventory'));
    base = base ~= 0 and ashita.memory.read_uint32(base) or 0;
    if (base == 0) then return nil; end
    base = base + ashita.memory.read_uint32(EQUIP_OFFSET) + (pupSlot() == 'sub' and 0xA0 or 0x04);
    local set = T{};
    for i = 1, SLOTS do set[i] = ashita.memory.read_uint8(base + i - 1); end
    return valid(set) and set or nil;
end

local function current() return worn or fromMemory(); end

ashita.events.register('packet_in', 'chharcontrol_packet', function(e)
    if (e.id == 0x00A) then
        worn = nil;
    elseif (e.id == 0x044 and e.data:byte(0x04 + 1) == PUP) then
        local set = T{};
        for i = 1, SLOTS do set[i] = e.data:byte(0x08 + i); end
        if (valid(set)) then worn = set; end
    end
end);

local PARTS = {
    [1] = 'Harlequin', [2] = 'Valoredge', [3] = 'Sharpshot', [4] = 'Stormwaker', [5] = 'Soulsoother', [6] = 'Spiritreaver',
    [0x20] = 'Harlequin', [0x21] = 'Valoredge', [0x22] = 'Sharpshot', [0x23] = 'Stormwaker',
};

local function itemName(slot, id)
    if (slot <= 2) then return (PARTS[id] or '?') .. (slot == 1 and ' head' or ' frame'); end
    local item = AshitaCore:GetResourceManager():GetItemById(0x2100 + id);
    return item and (item.Name[1]:gsub('%z.*$', '')) or ('item ' .. id);
end

local function attachmentCount(set)
    local n = 0;
    for i = 3, SLOTS do if (set[i] > 0) then n = n + 1; end end
    return n;
end

-- "Sharpshot head, Sharpshot frame, 9 attachments"
local function describe(set)
    return string.format('%s, %s, %d attachments', itemName(1, set[1]), itemName(2, set[2]), attachmentCount(set));
end

local function same(a, b)
    for i = 1, SLOTS do if (a[i] ~= b[i]) then return false; end end
    return true;
end

-- ---------------------------------------------------------------------------
-- Equipping
-- ---------------------------------------------------------------------------
local job = nil;           -- { name, want, slot, id, sentAt, tries, skip, total }

local function automatonOut()
    local mm = AshitaCore:GetMemoryManager();
    return mm:GetEntity():GetPetTargetIndex(mm:GetParty():GetMemberTargetIndex(0)) ~= 0;
end

-- The next slot to change, and what to put there.  Everything that has to come
-- off goes first, so the new head and frame are on before new attachments need
-- their element capacity.
local function nextChange(have, want, skip)
    for i = 3, SLOTS do
        if (have[i] ~= 0 and have[i] ~= want[i] and not skip[i]) then return i, 0; end
    end
    for i = 1, SLOTS do
        if (have[i] ~= want[i] and want[i] ~= 0 and not skip[i]) then return i, want[i]; end
    end
    return nil;
end

local function changesLeft(have, want)
    local n = 0;
    for i = 1, SLOTS do if (have[i] ~= want[i]) then n = n + 1; end end
    return n;
end

local function startEquip(name)
    local want = config.sets[name];
    if (not want) then
        complain(string.format('No set called %s yet. Put it on your automaton, then /cc save %s', name, name));
        return;
    end
    if (not pupSlot()) then complain('You need to be on Puppetmaster, main or sub.'); return; end
    if (not equipex) then complain('This game version is not supported for changing equipment. Saving still works.'); return; end
    if (automatonOut()) then complain('Deactivate your automaton first.'); return; end
    local have = current();
    if (not have) then complain('Could not read your automaton yet. Open its equipment menu once, then try again.'); return; end
    if (same(have, want)) then say(name .. ' is already on.'); return; end
    job = { name = name, want = want, skip = {}, tries = 0, sentAt = 0, total = changesLeft(have, want) };
end

local function finish()
    local missing = {};
    for i in pairs(job.skip) do
        if (job.want[i] ~= 0) then missing[#missing + 1] = itemName(i, job.want[i]); end
    end
    if (next(job.skip) == nil) then say(job.name .. ' equipped.');
    elseif (#missing > 0) then complain(string.format('%s is on, except: %s', job.name, table.concat(missing, ', ')));
    else complain(job.name .. ' is on, but something would not come off.'); end
    job = nil;
end

local function work()
    if (not job) then return; end
    local have, now = current(), os.clock();
    if (not have or not pupSlot()) then job = nil; return; end          -- zoned or changed job
    if (automatonOut()) then
        complain('Stopped: the automaton was activated.');
        job = nil;
        return;
    end
    if (now - job.sentAt < STEP) then return; end
    if (job.slot and have[job.slot] ~= job.id and now - job.sentAt < PATIENCE) then return; end

    if (job.slot and have[job.slot] ~= job.id) then                     -- the server did not take it
        job.tries = job.tries + 1;
        if (job.tries >= TRIES) then job.skip[job.slot], job.tries = true, 0; end
    else
        job.tries = 0;
    end
    job.slot, job.id = nextChange(have, job.want, job.skip);
    if (not job.slot) then finish(); return; end
    job.sentAt = now;
    equipex(pupSlot() == 'sub' and 1 or 0, 0x1200, job.slot - 1, job.id);
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------
-- The usual names first, then yours in alphabetical order.
local function setNames()
    local names, seen, extra = {}, {}, {};
    for _, name in ipairs(FIRST_NAMES) do names[#names + 1] = name; seen[name] = true; end
    for name in pairs(config.sets) do if (not seen[name]) then extra[#extra + 1] = name; end end
    table.sort(extra);
    for _, name in ipairs(extra) do names[#names + 1] = name; end
    return names;
end

local WIDTH, ROW = 190, 17;
local function draw()
    if (not config.window or not pupSlot() or automatonOut()) then return; end   -- nothing to change while it is out
    local names, have = setNames(), current();
    local ok, err = ui.window('ChharControl', WIDTH, 20 + #names * ROW + (job and 14 or 0), function(dl, x, y, k)
        local right = x + WIDTH * k;
        ui.text(dl, 'Automaton sets', x, y, 12 * k);
        y = y + 20 * k;
        for _, name in ipairs(names) do
            local set = config.sets[name];
            local on = set and have and same(set, have);
            local colour = (on and ui.LIME) or (not set and ui.DIM) or nil;
            if (ui.button(dl, 'set_' .. name, name, x, y, WIDTH * k, ROW * k, 10 * k, colour) and set) then startEquip(name); end
            local note = (on and 'On') or (set and (PARTS[set[2]] or '?') .. ' ' .. attachmentCount(set)) or 'empty';
            ui.right(dl, note, right, y + 2 * k, 10 * k, on and ui.LIME or ui.DIM);
            y = y + ROW * k;
        end
        if (job and have) then
            ui.bar(dl, x, y + 4 * k, WIDTH * k, 6 * k, 1 - changesLeft(have, job.want) / math.max(1, job.total), ui.BLUE);
        end
    end);
    if (not ok) then
        config.window = false;
        complain('Window turned off after an error: ' .. tostring(err));
    end
end

ashita.events.register('d3d_present', 'chharcontrol_present', function()
    work();
    draw();
end);

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------
local HELP = {
    '/cc -- show or hide the window; click a set to equip it',
    '/cc save <name> -- save what the automaton wears now',
    '/cc equip <name> -- equip a set',
    '/cc show [name] -- list a set, or what is worn now',
    '/cc list, /cc delete <name>, /cc stop',
};

local function listSet(title, set)
    say(title .. ': ' .. itemName(1, set[1]) .. ', ' .. itemName(2, set[2]));
    for i = 3, SLOTS do
        if (set[i] > 0) then say(string.format('  %2d  %s', i - 2, itemName(i, set[i]))); end
    end
end

ashita.events.register('command', 'chharcontrol_command', function(e)
    local args = e.command:args();
    if (#args == 0 or (args[1]:lower() ~= '/cc' and args[1]:lower() ~= '/chharcontrol')) then return; end
    e.blocked = true;
    local sub  = (args[2] or ''):lower();
    local name = (args[3] or ''):lower();

    if (sub == '') then
        config.window = not config.window;
        settings.save();
    elseif (sub == 'help') then
        for _, line in ipairs(HELP) do say(line); end
    elseif (sub == 'save') then
        if (name == '') then complain('Give it a name, like /cc save rng'); return; end
        if (not pupSlot()) then complain('You need to be on Puppetmaster, main or sub.'); return; end
        local set = current();
        if (not set) then complain('Could not read your automaton yet. Open its equipment menu once, then try again.'); return; end
        local copy = T{};
        for i = 1, SLOTS do copy[i] = set[i]; end
        config.sets[name] = copy;
        settings.save();
        say(string.format('Saved %s: %s.', name, describe(copy)));
    elseif (sub == 'equip') then
        if (name == '') then complain('Which set? For example /cc equip rng'); return; end
        startEquip(name);
    elseif (sub == 'show') then
        local set = name == '' and current() or config.sets[name];
        if (set) then listSet(name == '' and 'Worn now' or name, set); else complain('Nothing saved as ' .. name .. '.'); end
    elseif (sub == 'list') then
        for _, n in ipairs(setNames()) do
            say(string.format('%s: %s', n, config.sets[n] and describe(config.sets[n]) or 'empty'));
        end
    elseif (sub == 'delete') then
        if (not config.sets[name]) then complain('Nothing saved as ' .. name .. '.'); return; end
        config.sets[name] = nil;
        settings.save();
        say('Deleted ' .. name .. '.');
    elseif (sub == 'stop') then
        job = nil;
    elseif (config.sets[sub]) then
        startEquip(sub);
    else
        complain(string.format('No set or command called %s. Try /cc help', sub));
    end
end);

ashita.events.register('unload', 'chharcontrol_unload', function() settings.save(); end);
