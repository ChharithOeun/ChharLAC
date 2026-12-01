-- ChharLAC - Chharizard's fork of LuAshitacast
--
-- Based on LuAshitacast 2.14 by Thorny (github.com/ThornyFFXI/LuAshitacast),
-- MIT-licensed; original copyright and license preserved in LICENSE.
--
-- This fork adds (via lac_core.lua on top of the engine):
--   * Mote-style state machine (Offense/Defense/Idle/WS/Hybrid/Casting/Pet)
--   * Per-skill-stat midcast templates (STAT_MND/INT/CHR)
--   * Per-WS stat routing + era-75 WS_STR/DEX/VIT/AGI templates
--   * Resting gear templates (REST_MP/REST_HP) with auto-apply on /heal
--   * SIRD mode + auto-SIRD on Engaged/HPP<95
--   * Auto-ranged (/chharlac fwd rng toggle) with ammo auto-refresh
--   * Hidden trainer (/chharlac fwd train toggle) for 8 mage jobs
--   * Element-matched obi auto-overlay on day/weather
--   * NoBlink plugin auto-load on profile load
--   * Collapsed HandleDefault to single EquipSet per frame
addon.name      = 'ChharLAC';
addon.author    = 'Chharizard (fork of LuAshitacast by Thorny)';
addon.version   = '3.0.0';
addon.desc      = "Chharizard's LAC fork with Core/trainer/ranged/SIRD/weather automation";
addon.link      = 'https://github.com/ChharithOeun/ChharLAC';

require('common');
chat = require('chat');
local jit = require('jit');
jit.off();
if (ashita.addons_version >= 4.3) then
    addon.instance:enable_feature(addon_feature.use_packet_chunks);
end

gConfigGUI           = require('config');
gData                = require('data');
gFunc                = require('func');
gEquip               = require('equip');
gFileTools           = require('filetools');
gIntegration         = require('integration');
gState               = require('state');
gCommandHandlers     = require('commandhandlers');
gPacketHandlers      = require('packethandlers');
gSetDisplay          = require('setdisplay');
gPreservedGlobalKeys = T{};

ashita.events.register('load', 'luashitacast_load_cb', function ()
    --Create a list of all globals the ashita environment has created.
    --This will be used to clear all leftover globals when loading a new profile.
    for key,_ in pairs(_G) do
        gPreservedGlobalKeys[key] = true;
    end
    gState.Init();
end);

ashita.events.register('unload', 'luashitacast_unload_cb', function ()
    gState.UnloadProfile();
end);

ashita.events.register('d3d_present', 'luashitacast_render', function()
    gConfigGUI:Render();
    gSetDisplay:Render();
end);

ashita.events.register('packet_in', 'luashitacast_packet_in_cb', function (e)
    gPacketHandlers.HandleIncomingPacket(e);
end);

ashita.events.register('packet_out', 'luashitacast_packet_out_cb', function (e)
    gPacketHandlers.HandleOutgoingPacket(e);
end);

ashita.events.register('command', 'luashitacast_command_cb', function (e)
    gCommandHandlers.HandleCommand(e);
end);