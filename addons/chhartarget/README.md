# ChharTarget

Target a monster and the window tells you whether it is a placeholder, for which
NM and at what chance, or when a timed NM returns. Kills you see start a timer.
On Blue Mage it also shows spells you can still learn from the target.

| Command | |
|---|---|
| `/ct` | show or hide the window |
| `/ct nm <name>` | look up an NM |
| `/ct timers`, `/ct clear` | respawn timers |
| `/ct id` | ids for every monster, or only useful ones |

`ph_database.lua` is generated from the Phoenix server source: 455 NMs and 447
placeholders by exact id, with the server's own chances and timers. It is not
valid on other servers.

Started as a port of TargetInfo by Arcon (Windower).
