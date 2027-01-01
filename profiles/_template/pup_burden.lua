-- ============================================================================
-- pup_burden.lua -- burden tracker and the ChharPUP window
--
-- The look comes from addons/libs/chharui.lua, which copies your XIUI theme.
--
-- Burden rules, from the Phoenix server source:
--   * Activating (or zoning with the automaton out) starts every element at 35.
--   * Every element drops by 1 each 3 seconds, by 2 with Heatsink.
--   * A maneuver adds 14 when your matching stat is 4+ above the automaton's,
--     19 minus the difference from 0 to 3, and 20 below it.  Dark adds 14, or 8
--     on the Valoredge and Sharpshot frames.
--   * The limit is 30, +5 with Pup. Dastanas worn for the maneuver.  Above it
--     the overload chance is burden - limit + 5 percent.
--   * The server sends that number with every maneuver, which gives the exact
--     burden back whenever it is above 0.
-- Flame Holder: x1.25 / x1.5 / x1.75 weaponskill damage for 1 / 2 / 3 Fire,
-- and the weaponskill uses up every Fire Maneuver.
-- ============================================================================

local ui = require('chharui');
local B = {};

local ELEMENTS = { 'fire', 'ice', 'wind', 'earth', 'thunder', 'water', 'light', 'dark' };
local INDEX = {};
for i, e in ipairs(ELEMENTS) do INDEX[e] = i; end

local START_BURDEN   = 35;
local BASE_LIMIT     = 30;
local DECAY_SECONDS  = 3;
local MANEUVER_TIME  = 60;
local MANEUVER_BUFF  = 299;      -- + element index: Fire 300 ... Dark 307
local OVERLOAD_BUFF  = 299;
local RECAST_MANEUVER = 210;
local MAX_RISK       = 10;       -- automation does not fire above this chance

-- Overload limit gear, by item id.
local LIMIT_GEAR = { [14930] = 5, [15030] = 5, [16281] = 5, [16282] = 5 };

-- Attachments, as sent by the server (item id - 0x2100).
local FLAME_HOLDER, HEATSINK, OPTIC_FIBER, OPTIC_FIBER_2 = 7, 162, 198, 206;

-- Client stat order is STR DEX VIT AGI INT MND CHR.
local STAT = { fire = 0, thunder = 1, earth = 2, wind = 3, ice = 4, water = 5, light = 6 };

-- Weaponskills per frame.  The automaton uses the one whose element has the
-- most maneuvers up; ties go to the higher skill requirement, then later in
-- this list.
local FRAMES = {
    [0x20] = { name = 'Harlequin',  { 'Slapstick', 'thunder', 0 }, { 'Knockout', 'wind', 145 } },
    [0x21] = { name = 'Valoredge',  { 'Chimera Ripper', 'fire', 0 }, { 'String Clipper', 'thunder', 0 },
               { 'Cannibal Blade', 'dark', 150 } },
    [0x22] = { name = 'Sharpshot',  ranged = true, { 'Arcuballista', 'fire', 0 }, { 'Daze', 'thunder', 150 } },
    [0x23] = { name = 'Stormwaker', { 'Slapstick', 'thunder', 0 }, { 'Knockout', 'wind', 145 } },
};
local FLAME_BONUS = { 1.25, 1.5, 1.75 };

B.visible  = true;
B.safeMode = false;                          -- overload immunity
B.hasDastanas = function() return false; end -- PUP.lua fills this in

-- State survives the profile reload that happens on every zone.
local S = rawget(_G, '__chharPupBurden');
if (not S) then
    S = { burden = {}, gain = {}, casts = {}, attach = {}, stats = {}, out = false, tickAt = os.clock() };
    for _, e in ipairs(ELEMENTS) do S.burden[e] = 0; end
    rawset(_G, '__chharPupBurden', S);
end
B.burden = S.burden;

-- ---------------------------------------------------------------------------
-- Burden
-- ---------------------------------------------------------------------------
local function setAll(value)
    for _, e in ipairs(ELEMENTS) do S.burden[e] = value; end
    S.tickAt = os.clock();
end

local function decay()
    local steps = math.floor((os.clock() - S.tickAt) / DECAY_SECONDS);
    if (steps <= 0) then return; end
    S.tickAt = S.tickAt + steps * DECAY_SECONDS;
    local lost = steps * (S.attach[HEATSINK] and 2 or 1);
    for _, e in ipairs(ELEMENTS) do S.burden[e] = math.max(0, S.burden[e] - lost); end
end

-- What one more maneuver would add, from the stats the client shows now.
local function statGain(elem)
    if (elem == 'dark') then return (S.frame == 0x21 or S.frame == 0x22) and 8 or 14; end
    local stat = STAT[elem];
    local pet = S.stats[stat];
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    if (not pet or not player) then return nil; end
    local diff = player:GetStat(stat) + player:GetStatModifier(stat) - pet;
    if (diff >= 4) then return 14; end
    if (diff >= 0) then return 19 - diff; end
    return 20;
end

-- Gear goes on for the maneuver itself, so the last real one is the best guide.
local function expectedGain(elem)
    return S.gain[elem] or statGain(elem) or 20;
end

local function limit()
    local bonus = S.limitBonus;
    if (bonus == nil) then bonus = B.hasDastanas() and 5 or 0; end
    return BASE_LIMIT + bonus;
end

-- Overload chance in percent if you used this maneuver right now.
function B.risk(elem)
    if (B.safeMode) then return 0; end
    decay();
    local over = S.burden[elem] + expectedGain(elem) - limit();
    if (over <= 0) then return 0; end
    return math.min(100, over + 5);
end

function B.canFire(elem)
    return not B.isOverloaded() and B.risk(elem) <= MAX_RISK;
end

local function onManeuver(elem, message, param)
    local now = os.clock();
    if (S.lastElem == elem and now - S.lastAt < 3) then return; end   -- same packet sent twice
    S.lastElem, S.lastAt = elem, now;
    decay();

    local bonus = 0;
    for _, item in pairs(gData.GetEquipment()) do
        bonus = bonus + (LIMIT_GEAR[item.Item.Id] or 0);
    end
    S.limitBonus = bonus;

    local before = S.burden[elem];
    local gain = statGain(elem);
    S.gain[elem] = gain or S.gain[elem];
    S.burden[elem] = before + expectedGain(elem);
    if (param > 0) then
        local exact = param + limit() - 5;
        if (elem ~= 'dark' and exact - before >= 13 and exact - before <= 21) then
            S.gain[elem] = math.max(14, math.min(20, exact - before));
        end
        S.burden[elem] = exact;
    else
        S.burden[elem] = math.min(S.burden[elem], limit() - 5);
    end

    if (message == 799) then
        S.casts = {};
        S.overloadUntil = now + math.max(0, S.burden[elem] - limit());
    else
        S.casts[#S.casts + 1] = { elem = elem, at = now };
        if (#S.casts > 12) then table.remove(S.casts, 1); end
    end
end

-- ---------------------------------------------------------------------------
-- Damage tracker: what the automaton did last, and its last hit of each kind
-- ---------------------------------------------------------------------------
local PET_MOVES = {
    [1944] = 'Shield Bash',    [1945] = 'Provoke',         [1946] = 'Shock Absorber', [1947] = 'Flashbulb',
    [1948] = 'Mana Converter', [1949] = 'Ranged Attack',   [2021] = 'Eraser',         [2031] = 'Reactive Shield',
    [2068] = 'Economizer',     [2132] = 'Replicator',      [2745] = 'Heat Capacitor', [2746] = 'Barrage Turbine',
    [2747] = 'Disruptor',      [3485] = 'Regulator',
};
local PET_WEAPONSKILLS = {
    [1940] = 'Chimera Ripper', [1941] = 'String Clipper',  [1942] = 'Arcuballista',   [1943] = 'Slapstick',
    [2065] = 'Cannibal Blade', [2066] = 'Daze',            [2067] = 'Knockout',       [2299] = 'Bone Crusher',
    [2300] = 'Armor Piercer',  [2301] = 'Magic Mortar',    [2743] = 'String Shredder', [2744] = 'Armor Shatterer',
};
local RANGED_MOVES = { [1949] = true, [2746] = true };

-- Battle message ids, from the Phoenix message list.
local function ids(...)
    local t = {};
    for _, id in ipairs({ ... }) do t[id] = true; end
    return t;
end
local MSG_DAMAGE = ids(1, 2, 67, 77, 157, 185, 187, 197, 227, 252, 264, 265, 274, 281, 317, 352, 353);
local MSG_STRONG = ids(67, 252, 265, 274, 353);            -- critical hits and magic bursts
local MSG_HEAL   = ids(7, 24, 103, 238, 263, 306, 367);
local MSG_MISS   = ids(15, 30, 32, 69, 70, 188, 282, 354);
local MSG_NOTE   = { [31] = 'Shadow', [75] = 'No effect', [85] = 'Resisted', [114] = 'Failed', [189] = 'No effect',
                     [284] = 'Resisted', [355] = 'No effect' };

-- Adds up every hit in an action packet.
local function readHits(e)
    local function bits(at, len) return ashita.bits.unpack_be(e.data_raw, 0, at, len); end
    local sum = { damage = 0, heal = 0, chain = 0 };
    local at = 150;
    for _ = 1, bits(72, 6) do
        local results = bits(at + 32, 4);
        at = at + 36;
        for _ = 1, results do
            local param, message = bits(at + 27, 17), bits(at + 44, 10);
            if (MSG_DAMAGE[message]) then
                sum.hit = true;
                sum.damage = sum.damage + param;
                if (MSG_STRONG[message] or bit.band(bits(at + 17, 5), 2) ~= 0) then sum.strong = true; end
            elseif (MSG_HEAL[message]) then sum.heal = sum.heal + param;
            elseif (MSG_MISS[message]) then sum.note = sum.note or 'Miss';
            else sum.note = sum.note or MSG_NOTE[message]; end
            local extra = bits(at + 85, 1) == 1;
            at = at + 86;
            if (extra) then
                local kind = bits(at + 27, 10);
                if (kind >= 288 and kind <= 302) then sum.chain = sum.chain + bits(at + 10, 17); end   -- skillchain
                at = at + 37;
            end
            at = at + 1 + (bits(at, 1) == 1 and 34 or 0);
        end
    end
    return sum;
end

S.hits = S.hits or {};
local function onPetAction(e, kind, id)
    local slot, name;
    if (kind == 1) then slot = 'melee';
    elseif (kind == 4) then
        local spell = AshitaCore:GetResourceManager():GetSpellById(id);
        slot, name = 'magic', spell and spell.Name[1]:gsub('%z.*$', '') or 'Magic';
    elseif (kind == 11) then
        name = PET_WEAPONSKILLS[id] or PET_MOVES[id] or 'Ability';
        slot = (PET_WEAPONSKILLS[id] and 'ws') or (RANGED_MOVES[id] and 'ranged') or nil;
    else
        return;
    end

    local sum = readHits(e);
    local hit = {
        text   = (sum.hit and tostring(sum.damage)) or (sum.heal > 0 and '+' .. sum.heal) or sum.note or '',
        strong = sum.strong,
        heal   = not sum.hit and sum.heal > 0,
        missed = not sum.hit and sum.note ~= nil,
    };
    -- Cures and enfeebles are not magic damage, so they leave that number alone.
    if (slot and (sum.hit or (sum.note and slot ~= 'magic'))) then S.hits[slot] = hit; end
    if (name) then                                            -- swings have their own number
        S.lastAction = { name = name, hit = hit, chain = sum.chain };
    end
end

local function onAction(e)
    local pet = gData.GetPet();
    if (pet and struct.unpack('L', e.data, 0x05 + 1) == pet.Id) then
        onPetAction(e, ashita.bits.unpack_be(e.data_raw, 10, 2, 4), ashita.bits.unpack_be(e.data_raw, 10, 6, 16));
        return;
    end
    local me = AshitaCore:GetMemoryManager():GetParty():GetMemberServerId(0);
    if (struct.unpack('L', e.data, 0x05 + 1) ~= me) then return; end
    if (ashita.bits.unpack_be(e.data_raw, 10, 2, 4) ~= 6) then return; end   -- 6: job ability
    local id = ashita.bits.unpack_be(e.data_raw, 10, 6, 16);
    if (id == 136 or id == 310) then
        S.casts, S.gain, S.hits, S.lastAction = {}, {}, {}, nil;
        setAll(START_BURDEN);
        S.out = true;
    elseif (id == 139) then
        setAll(0);
        S.out = false;
    elseif (id >= 141 and id <= 148) then
        onManeuver(ELEMENTS[id - 140],
            ashita.bits.unpack_be(e.data_raw, 28, 6, 10),
            ashita.bits.unpack_be(e.data_raw, 0, 213, 17));
    end
end

-- 0x044: frame, attachments, skills and stats of the automaton.
local function onJobInfo(e)
    if (#e.data < 0x9C or e.data:byte(0x04 + 1) ~= 18) then return; end
    S.frame = e.data:byte(0x09 + 1);
    S.attach = {};
    for i = 0, 11 do
        local id = e.data:byte(0x0A + i + 1);
        if (id > 0) then S.attach[id] = true; end
    end
    S.melee  = struct.unpack('H', e.data, 0x70 + 1);
    S.ranged = struct.unpack('H', e.data, 0x74 + 1);
    for stat = 0, 6 do
        S.stats[stat] = struct.unpack('H', e.data, 0x80 + stat * 4 + 1)
                      + struct.unpack('H', e.data, 0x82 + stat * 4 + 1);
    end
end

local function onPacket(e)
    if (e.id == 0x028) then onAction(e);
    elseif (e.id == 0x044) then onJobInfo(e);
    elseif (e.id == 0x00A) then   -- zoned: the automaton is made new
        S.casts, S.gain = {}, {};
        setAll(START_BURDEN);
    end
end

-- Kenkonken: no overload.  Only ever clears what it set itself, so
-- /lac fwd safe keeps working.
local _kenkonken = false;
function B.updateSafeMode(equipment)
    local worn = false;
    for _, item in pairs(equipment or {}) do
        if (type(item) == 'table' and type(item.Name) == 'string' and item.Name:lower():find('kenkon', 1, true)) then
            worn = true;
        end
    end
    if (worn ~= _kenkonken) then _kenkonken, B.safeMode = worn, worn; end
end

-- ---------------------------------------------------------------------------
-- Maneuvers that are up, and the next weaponskill
-- ---------------------------------------------------------------------------
local function readBuffs()
    local counts, total, overloaded = {}, 0, false;
    local player = AshitaCore:GetMemoryManager():GetPlayer();
    local buffs = player and player:GetBuffs();
    for i = 1, 32 do
        local id = buffs and buffs[i];
        local elem = id and ELEMENTS[id - MANEUVER_BUFF];
        if (elem) then
            counts[elem] = (counts[elem] or 0) + 1;
            total = total + 1;
        elseif (id == OVERLOAD_BUFF) then
            overloaded = true;
        end
    end
    return counts, total, overloaded;
end

function B.isOverloaded()
    local _, _, overloaded = readBuffs();
    return overloaded;
end

-- One entry per maneuver up, oldest first, with seconds left when known.
local function activeManeuvers(counts)
    local now, list, left = os.clock(), {}, {};
    for e, n in pairs(counts) do left[e] = n; end
    for i = #S.casts, 1, -1 do
        local cast = S.casts[i];
        if ((left[cast.elem] or 0) > 0 and now - cast.at < MANEUVER_TIME + 3) then
            left[cast.elem] = left[cast.elem] - 1;
            table.insert(list, 1, { elem = cast.elem, left = math.max(0, MANEUVER_TIME - (now - cast.at)) });
        end
    end
    for _, e in ipairs(ELEMENTS) do      -- cast before the addon was loaded
        for _ = 1, left[e] or 0 do table.insert(list, 1, { elem = e }); end
    end
    return list;
end

local function pickWeaponskill(frame, counts)
    local skill = (frame.ranged and S.ranged or S.melee) or 0;
    local best, bestCount;
    for _, ws in ipairs(frame) do
        local n = counts[ws[2]] or 0;
        if (skill >= ws[3] and (not best or n > bestCount or (n == bestCount and ws[3] >= best[3]))) then
            best, bestCount = ws, n;
        end
    end
    return best;
end

-- Returns the weaponskill name, its Flame Holder bonus, and what to cast now.
function B.nextWeaponskill(pet, counts, list)
    local frame = FRAMES[S.frame or 0];
    if (not frame) then return nil; end
    local ws = pickWeaponskill(frame, counts);
    if (not ws) then return nil; end
    if (not S.attach[FLAME_HOLDER]) then return ws[1]; end
    local fire = counts.fire or 0;
    if (fire > 0) then return ws[1], FLAME_BONUS[math.min(fire, 3)]; end

    local cue = nil;
    if (pet.Status == 'Engaged' and pet.TP >= 750 and pet.TP < 1000 and not B.isOverloaded()) then
        local after = {};
        for e, n in pairs(counts) do after[e] = n; end
        if (#list >= 3) then after[list[1].elem] = after[list[1].elem] - 1; end   -- a fourth drops the oldest
        after.fire = 1;
        -- Strongest one: the highest skill requirement the automaton meets.
        local strongest = pickWeaponskill(frame, {});
        cue = (pickWeaponskill(frame, after) == strongest) and 'fire' or strongest[2];
    end
    return ws[1], nil, cue;
end

local function maneuverRecast()
    local recast = AshitaCore:GetMemoryManager():GetRecast();
    for slot = 0, 31 do
        if (recast:GetAbilityTimerId(slot) == RECAST_MANEUVER) then
            return recast:GetAbilityTimer(slot) / 60;
        end
    end
    return 0;
end

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------
local GOLD, RED, DIM = ui.GOLD, ui.PINK, ui.DIM;

local function icon(dl, elem, x, y, size, alpha)
    if (not ui.status(dl, MANEUVER_BUFF + INDEX[elem], x, y, size, alpha)) then
        ui.text(dl, elem:sub(1, 1):upper() .. elem:sub(2, 2), x, y, size * 0.6);
    end
end

local function title(elem) return elem:sub(1, 1):upper() .. elem:sub(2); end

local WIDTH, ROW, LINE = 190, 17, 15;
local function drawContent(dl, x, y, k, pet, counts, overloaded, list, ws, bonus, cue)
    local width, row, line = WIDTH * k, ROW * k, LINE * k;

    -- Title and maneuver recast
    ui.text(dl, 'Maneuvers', x, y, 12 * k);
    local recast = maneuverRecast();
    if (overloaded) then
        local left = (S.overloadUntil or 0) - os.clock();
        ui.right(dl, left > 0 and string.format('Overload %ds', math.ceil(left)) or 'Overload', x + width, y + 1 * k, 10 * k, RED);
    elseif (recast > 0) then ui.right(dl, string.format('%ds', math.ceil(recast)), x + width, y + 1 * k, 10 * k, DIM);
    else ui.right(dl, 'Ready', x + width, y + 1 * k, 10 * k, 0xFFBFE07D); end
    y = y + 18 * k;

    -- Three slots with time left
    for i = 1, 3 do
        local sx, slot = x + (i - 1) * (width / 3), list[i];
        if (slot) then
            icon(dl, slot.elem, sx, y, 22 * k);
            if (slot.left) then
                ui.text(dl, string.format('%ds', math.ceil(slot.left)), sx + 26 * k, y + 4 * k, 10 * k,
                    slot.left <= 10 and GOLD or nil);
            end
        else
            ui.slot(dl, sx, y, 22 * k);
        end
    end
    y = y + 28 * k;

    -- Burden: how full each element is, and the overload chance of one more
    ui.text(dl, 'Overload risk', x, y - 1 * k, 9 * k, DIM);
    y = y + 14 * k;
    local cell = (width - 10 * k) / 2;
    for i, elem in ipairs(ELEMENTS) do
        local cx = x + ((i - 1) % 2) * (cell + 10 * k);
        local cy = y + math.floor((i - 1) / 2) * row;
        local risk = B.risk(elem);
        local colours = (risk == 0 and ui.GREEN) or (risk <= 20 and ui.YELLOW) or ui.RED;
        icon(dl, elem, cx, cy, 14 * k, counts[elem] and 1 or 0.75);
        ui.bar(dl, cx + 18 * k, cy + 4 * k, cell - 50 * k, 6 * k, S.burden[elem] / limit(), colours);
        ui.right(dl, risk .. '%', cx + cell, cy + 1 * k, 10 * k, risk > 0 and (risk <= 20 and GOLD or RED) or nil);
    end
    y = y + row * 4;

    -- Next weaponskill, or what to cast right now
    if (ws) then
        if (cue) then
            local glow = 0.65 + 0.35 * math.sin(os.clock() * 8);
            local text = cue == 'fire' and 'Use Fire now!' or ('Use ' .. title(cue) .. ', then Fire');
            ui.text(dl, text, x, y + 3 * k, 12 * k, 0xFFF5D77A - math.floor((1 - glow) * 0x50) * 0x10101);
            ui.right(dl, string.format('TP %d%%', math.floor(pet.TP / 10)), x + width, y + 4 * k, 10 * k);
        else
            ui.text(dl, 'Next: ' .. ws, x, y + 4 * k, 10 * k);
            if (bonus) then
                local plus = (S.attach[OPTIC_FIBER] or S.attach[OPTIC_FIBER_2]) and '+' or '';
                ui.right(dl, string.format('Fire x%s%s', tostring(bonus), plus), x + width, y + 4 * k, 10 * k, GOLD);
            end
        end
        y = y + 18 * k;
    end

    -- Last action, then the last hit of each kind
    ui.line(dl, x, y + 3 * k, width);
    y = y + 6 * k;
    local function hitColour(hit)
        return (hit.strong and GOLD) or (hit.heal and 0xFFBFE07D) or (hit.missed and DIM) or nil;
    end
    local last = S.lastAction;
    ui.text(dl, last and 'Last: ' .. last.name or 'Last: -', x, y, 10 * k, not last and DIM or nil);
    if (last) then
        local right = x + width;
        if (last.chain > 0) then                              -- skillchain damage goes after the hit
            local chain = ' +' .. last.chain .. ' SC';
            ui.right(dl, chain, right, y, 10 * k, GOLD);
            right = right - ui.measure(chain, 10 * k);
        end
        ui.right(dl, last.hit.text, right, y, 10 * k, hitColour(last.hit));
    end
    for i, kind in ipairs({ { 'Melee', 'melee' }, { 'Ranged', 'ranged' }, { 'Magic', 'magic' }, { 'WS', 'ws' } }) do
        local cx = x + ((i - 1) % 2) * (cell + 10 * k);
        local cy = y + line * (1 + math.floor((i - 1) / 2));
        local hit = S.hits[kind[2]];
        ui.text(dl, kind[1], cx, cy, 10 * k, DIM);
        ui.right(dl, hit and hit.text or '-', cx + cell, cy, 10 * k, hit and hitColour(hit) or (not hit and DIM) or nil);
    end
end

local function renderHUD()
    if (not B.visible) then return; end
    local pet = gData.GetPet();
    if (not pet or pet.HPP <= 0) then
        if (S.out) then S.out = false; setAll(0); S.casts = {}; end
        return;
    end
    if (not S.out) then S.out = true; setAll(START_BURDEN); end      -- it was already out
    decay();
    local counts, _, overloaded = readBuffs();
    local list = activeManeuvers(counts);
    local ws, bonus, cue = B.nextWeaponskill(pet, counts, list);
    local height = 18 + 28 + 14 + ROW * 4 + (ws and 18 or 0) + 6 + LINE * 3;
    local ok, err = ui.window('ChharPUP', WIDTH, height, function(dl, x, y, k)
        drawContent(dl, x, y, k, pet, counts, overloaded, list, ws, bonus, cue);
    end);
    if (not ok) then
        B.visible = false;                                           -- say it once, not every frame
        print('[ChharPUP] window turned off after an error: ' .. tostring(err));
    end
end

-- ---------------------------------------------------------------------------
-- Hooks and commands
-- ---------------------------------------------------------------------------
function B.hook()
    ashita.events.register('packet_in', 'chhar_pup_burden_pkt', onPacket);
end

function B.hookHUD()
    ashita.events.register('d3d_present', 'chhar_pup_burden_hud', renderHUD);
end

function B.unhook()
    ashita.events.unregister('packet_in', 'chhar_pup_burden_pkt');
    ashita.events.unregister('d3d_present', 'chhar_pup_burden_hud');
end

function B.toggleHUD(on)
    if (on == nil) then on = not B.visible; end
    B.visible = on;
    return on;
end

-- Lines for /lac fwd burden
function B.snapshot()
    decay();
    local frame = FRAMES[S.frame or 0];
    local lines = { string.format('Limit %d  Drops %d every 3s  %s%s', limit(), S.attach[HEATSINK] and 2 or 1,
        frame and frame.name or 'frame unknown', B.safeMode and '  (no overload)' or '') };
    for _, e in ipairs(ELEMENTS) do
        lines[#lines + 1] = string.format('%-8s burden %d, next adds %d, overload risk %d%%',
            title(e), S.burden[e], expectedGain(e), B.risk(e));
    end
    return lines;
end

return B;
