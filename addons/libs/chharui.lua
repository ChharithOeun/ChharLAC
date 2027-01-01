-- ============================================================================
-- chharui.lua -- the classic window look shared by the Chhar addons
--
-- Copies XIUI: reads your XIUI theme, font, colours and scale, and uses the
-- window art and status icons in the XIUI folder.  Without XIUI it draws a
-- plain classic blue window.
--
--   local ui = require('chharui');
--   ui.window('MyAddon', width, height, function(dl, x, y, k) ... end);
-- ============================================================================

local UI = {};

local imgui = require('imgui');
local ffi   = require('ffi');
local d3d8  = require('d3d8');
local WHITE = 0xFFFFFFFF;

local function readTable(path)
    local chunk = loadfile(path);
    if (not chunk) then return nil; end
    setfenv(chunk, { require = function() end, T = function(t) return t; end });
    local ok, result = pcall(chunk);
    return ok and type(result) == 'table' and result or nil;
end

local function loadLook()
    local base = AshitaCore:GetInstallPath() .. 'config/addons/xiui/';
    local party = AshitaCore:GetMemoryManager():GetParty();
    local char = readTable(string.format('%s%s_%d/settings.lua', base, party:GetMemberName(0), party:GetMemberServerId(0)));
    local file = readTable(string.format('%sprofiles/%s.lua', base, char and char.currentProfile or 'Default'));
    local user = file and file.userSettings or {};
    local bar  = user.petBarAutomaton or {};
    local cols = user.colorCustomization or {};
    local col  = cols.petBarAutomaton or {};
    local back = (cols.shared or {}).backgroundGradient or {};
    return {
        theme    = bar.backgroundTheme or 'Window1',
        bg       = col.bgColor or 0xFFFFFFFF,
        bgAlpha  = bar.backgroundOpacity or 1,
        border   = col.borderColor or 0xFFFFFFFF,
        bdAlpha  = bar.borderOpacity or 1,
        text     = col.nameTextColor or 0xFFFFFFFF,
        barBack  = { back.start or '#01122b', (back.enabled ~= false and back.stop) or back.start or '#061c39' },
        barLine  = user.barBorderThickness or 1,
        rounding = user.noBookendRounding or 4,
        icons    = user.statusIconTheme or 'XIView',
        font     = (user.fontFamily or 'Tahoma'):lower(),
        bold     = (user.fontWeight or 'Bold') == 'Bold',
        outline  = math.max(0, math.min(2, user.fontOutlineWidth or 1)),
        scale    = user.globalScale or 1,
        locked   = user.lockPositions == true,
    };
end

-- ARGB number, or '#rrggbb', to the ABGR number the draw list wants.
local function colour(c, alpha)
    local r, g, b, a;
    if (type(c) == 'string') then
        r, g, b, a = tonumber(c:sub(2, 3), 16), tonumber(c:sub(4, 5), 16), tonumber(c:sub(6, 7), 16), 255;
    else
        if (c < 0) then c = c + 0x100000000; end
        a, r, g, b = math.floor(c / 0x1000000), math.floor(c / 0x10000) % 256, math.floor(c / 0x100) % 256, c % 256;
    end
    if (alpha) then a = math.floor(alpha * 255); end
    return a * 0x1000000 + b * 0x10000 + g * 0x100 + r;
end

-- Textures and fonts are kept across profile reloads; the game may still be
-- drawing them in the frame a reload happens.
local cache = rawget(_G, '__chharArt');
if (not cache) then
    cache = {};
    rawset(_G, '__chharArt', cache);
end

local function keep(key, make)
    if (cache[key] == nil) then
        local ok, result = pcall(make);
        cache[key] = ok and result or false;
    end
    return cache[key] or nil;
end

local function texture(create)
    local out = ffi.new('IDirect3DTexture8*[1]');
    if (create(d3d8.get_device(), out) ~= ffi.C.S_OK) then return nil; end
    local tex = d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', out[0]));
    return { hold = tex, id = tonumber(ffi.cast('uint32_t', tex)) };
end

local function picture(path)
    local art = keep(path, function()
        return texture(function(device, out)
            return ffi.C.D3DXCreateTextureFromFileA(device, AshitaCore:GetInstallPath() .. 'addons/xiui/assets/' .. path, out);
        end);
    end);
    return art and art.id;
end

-- Top to bottom colour blend, built as a tiny bitmap like XIUI does.
local function gradient(top, bottom)
    local art = keep(top .. bottom, function()
        local function rgb(c) return tonumber(c:sub(2, 3), 16), tonumber(c:sub(4, 5), 16), tonumber(c:sub(6, 7), 16); end
        local r1, g1, b1 = rgb(top);
        local r2, g2, b2 = rgb(bottom);
        local rows = {};
        for i = 0, 31 do                                  -- bitmaps are stored bottom row first
            local t = 1 - i / 31;
            rows[#rows + 1] = string.char(
                math.floor(b1 + (b2 - b1) * t), math.floor(g1 + (g2 - g1) * t), math.floor(r1 + (r2 - r1) * t), 0);
        end
        local body = table.concat(rows);
        local file = 'BM' .. struct.pack('LLL', 54 + #body, 0, 54)
                  .. struct.pack('LLLHHLLLLLL', 40, 1, 32, 1, 24, 0, #body, 0, 0, 0, 0) .. body;
        return texture(function(device, out)
            return ffi.C.D3DXCreateTextureFromFileInMemory(device, file, #file, out);
        end);
    end);
    return art and art.id;
end

local FONT_FILES = {
    arial = { 'arial', 'arialbd' }, calibri = { 'calibri', 'calibrib' }, consolas = { 'consola', 'consolab' },
    ['courier new'] = { 'cour', 'courbd' }, georgia = { 'georgia', 'georgiab' }, ['lucida console'] = { 'lucon', 'lucon' },
    ['microsoft sans serif'] = { 'micross', 'micross' }, ['segoe ui'] = { 'segoeui', 'segoeuib' },
    tahoma = { 'tahoma', 'tahomabd' }, ['times new roman'] = { 'times', 'timesbd' },
    ['trebuchet ms'] = { 'trebuc', 'trebucbd' }, verdana = { 'verdana', 'verdanab' },
};

local look, font;
local function loadFont()
    local files = FONT_FILES[look.font] or FONT_FILES.tahoma;
    local path = 'C:\\Windows\\Fonts\\' .. files[look.bold and 2 or 1] .. '.ttf';
    return keep(path, function() return imgui.AddFontFromFileTTF(path, 20.0); end);
end

-- XIUI draws text 2 pixels larger than its size setting.
local function measure(text, size)
    size = size + 2;
    if (font and pcall(imgui.PushFont, font)) then
        local width, line = imgui.CalcTextSize(text), imgui.GetTextLineHeight();
        imgui.PopFont();
        if (line > 0) then return width * size / line; end
    end
    return imgui.CalcTextSize(text) * size / imgui.GetTextLineHeight();
end

local function write(dl, text, x, y, size, c)
    local f, o = font or imgui.GetFont(), look.outline;
    if (o > 0) then
        local black = colour(0xFF000000);
        dl:AddText(f, size + 2, { x - o, y }, black, text);
        dl:AddText(f, size + 2, { x + o, y }, black, text);
        dl:AddText(f, size + 2, { x, y - o }, black, text);
        dl:AddText(f, size + 2, { x, y + o }, black, text);
    end
    dl:AddText(f, size + 2, { x, y }, colour(c), text);
end

local function writeRight(dl, text, right, y, size, c) write(dl, text, right - measure(text, size), y, size, c); end

-- XIUI window art: a background and four corner pieces with 21 pixel lines.
local function drawWindow(dl, x, y, w, h)
    local pad, piece, cut = 8, 21, 21 / 491;
    x, y, w, h = x - pad, y - pad, w + pad * 2, h + pad * 2;
    local function art(name) return picture(string.format('backgrounds/%s-%s.png', look.theme, name)); end
    if (look.theme == '-None-') then return; end
    local bg = art('bg');
    if (not bg) then                                      -- no XIUI: classic blue with light edges
        dl:AddRectFilled({ x, y }, { x + w, y + h }, colour(0xE0242258));
        dl:AddRectFilled({ x, y }, { x + w, y + 1 }, colour(0xFFC8C8DC));
        dl:AddRectFilled({ x, y + h - 1 }, { x + w, y + h }, colour(0xFFC8C8DC));
        return;
    end
    dl:AddImage(bg, { x, y }, { x + w, y + h }, { 0, 0 }, { 1, 1 }, colour(look.bg, look.bgAlpha));
    local tint = colour(look.border, look.bdAlpha);
    local function part(name, x1, y1, x2, y2, uv1, uv2)
        local id = art(name);
        if (id and x2 > x1 and y2 > y1) then dl:AddImage(id, { x1, y1 }, { x2, y2 }, uv1, uv2, tint); end
    end
    local left, top, right, bottom = x - 1, y - 1, x + w - piece + 1, y + h - piece + 1;
    part('br', right, bottom, right + piece, bottom + piece, { 0, 0 }, { 1, 1 });
    part('tr', right, top, right + piece, top + piece, { 0, 0 }, { 1, cut });
    part('tr', right, top + piece, right + piece, bottom, { 0, cut }, { 1, 1 });
    part('tl', left, top, left + piece, top + piece, { 0, 0 }, { cut, cut });
    part('tl', left + piece, top, right, top + piece, { cut, 0 }, { 1, cut });
    part('tl', left, top + piece, left + piece, bottom, { 0, cut }, { cut, 1 });
    part('bl', left, bottom, left + piece, bottom + piece, { 0, 0 }, { cut, 1 });
    part('bl', left + piece, bottom, right, bottom + piece, { cut, 0 }, { 1, 1 });
end

local function drawBar(dl, x, y, w, h, fill, colours)
    local all = ImDrawFlags_RoundCornersAll or ImDrawCornerFlags_All or 15;
    local function strip(width, c)
        local id = gradient(c[1], c[2]);
        if (id) then dl:AddImageRounded(id, { x, y }, { x + width, y + h }, { 0, 0 }, { 1, 1 }, WHITE, look.rounding, all);
        else dl:AddRectFilled({ x, y }, { x + width, y + h }, colour(c[2]), look.rounding, all); end
    end
    strip(w, look.barBack);
    if (fill > 0) then strip(math.max(2, w * math.min(1, fill)), colours); end
    if (look.barLine > 0) then
        local o = look.barLine / 2 + 0.5;
        dl:AddRect({ x - o, y - o }, { x + w + o, y + h + o }, colour(look.barBack[1]), look.rounding + o, all, look.barLine);
    end
end

-- Hidden during cutscenes and NPC dialogue, and when you hide the game interface.
local EVENT_ACTIVE = ashita.memory.find('FFXiMain.dll', 0, 'A0????????84C0741AA1????????85C0741166A1????????663B05????????0F94C0C3', 0, 0);
local UI_HIDDEN    = ashita.memory.find('FFXiMain.dll', 0, '8B4424046A016A0050B9????????E8????????F6D81BC040C3', 0, 0);
local function interfaceHidden()
    local event  = EVENT_ACTIVE ~= 0 and ashita.memory.read_uint32(EVENT_ACTIVE + 1) or 0;
    if (event ~= 0 and ashita.memory.read_uint8(event) == 1) then return true; end
    local hidden = UI_HIDDEN ~= 0 and ashita.memory.read_uint32(UI_HIDDEN + 10) or 0;
    return hidden ~= 0 and ashita.memory.read_uint8(hidden + 0xB4) == 1;
end

-- Loaded the first time a window draws, once your character is known.
local function ready()
    if (look) then return true; end
    local name = AshitaCore:GetMemoryManager():GetParty():GetMemberName(0);
    if (not name or name == '') then return false; end
    look = loadLook();
    font = loadFont();
    return true;
end

UI.GREEN  = { '#9abb5a', '#bfe07d' };
UI.YELLOW = { '#d9a441', '#f5d77a' };
UI.RED    = { '#e26c6c', '#fa9c9c' };
UI.BLUE   = { '#3898ce', '#78c4ee' };
UI.GOLD, UI.PINK, UI.LIME, UI.DIM, UI.WHITE = 0xFFF5D77A, 0xFFFA9C9C, 0xFFBFE07D, 0xFFB4B4C8, 0xFFFFFFFF;

UI.colour, UI.measure = colour, measure;

-- Text at x, or ending at x with right.  Colour defaults to your XIUI text colour.
function UI.text(dl, text, x, y, size, c) write(dl, text, x, y, size, c or look.text); end
function UI.right(dl, text, x, y, size, c) writeRight(dl, text, x, y, size, c or look.text); end

-- Fill is 0 to 1.
function UI.bar(dl, x, y, w, h, fill, colours) drawBar(dl, x, y, w, h, fill, colours); end

function UI.line(dl, x, y, w) dl:AddRectFilled({ x, y }, { x + w, y + 1 }, colour(0xFFFFFFFF, 0.2)); end

function UI.slot(dl, x, y, size)
    dl:AddRect({ x + 1, y + 1 }, { x + size - 1, y + size - 1 }, colour(0xFFFFFFFF, 0.25), 4,
        ImDrawFlags_RoundCornersAll or ImDrawCornerFlags_All or 15, 1);
end

-- Status icon from your XIUI icon theme.  False when there is none.
function UI.status(dl, id, x, y, size, alpha)
    local art = picture(string.format('status/%s/%d.png', look.icons, id)) or picture(string.format('status/XIView/%d.png', id));
    if (not art) then return false; end
    dl:AddImage(art, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, colour(0xFFFFFFFF, alpha or 1));
    return true;
end

-- A clickable row with text.  Returns true on the frame it is clicked.
function UI.button(dl, id, text, x, y, w, h, size, c)
    imgui.SetCursorScreenPos({ x, y });
    imgui.InvisibleButton(id, { w, h });
    local clicked = imgui.IsItemClicked();
    if (imgui.IsItemHovered()) then dl:AddRectFilled({ x - 3, y }, { x + w + 3, y + h }, colour(0xFFFFFFFF, 0.18), 3); end
    write(dl, text, x, y + (h - size - 2) / 2, size, c or look.text);
    return clicked;
end

-- Opens the window and runs draw(dl, x, y, k); k is your XIUI scale, and width
-- and height are before scaling.  Returns false and the message if draw failed.
function UI.window(name, width, height, draw)
    if (not ready() or interfaceHidden()) then return true; end
    local flags = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_AlwaysAutoResize, ImGuiWindowFlags_NoBackground,
        ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoBringToFrontOnFocus,
        look.locked and ImGuiWindowFlags_NoMove or 0);
    local ok, err = true, nil;
    if (imgui.Begin(name, true, flags)) then
        local x, y = imgui.GetCursorScreenPos();
        local k = look.scale;
        ok, err = pcall(function()
            local dl = imgui.GetBackgroundDrawList();
            drawWindow(dl, x, y, width * k, height * k);
            draw(dl, x, y, k);
        end);
        imgui.SetCursorScreenPos({ x, y });
        imgui.Dummy({ width * k, height * k });
    end
    imgui.End();
    return ok, err;
end

return UI;
