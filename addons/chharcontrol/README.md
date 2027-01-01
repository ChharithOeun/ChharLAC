# ChharControl

Saves automaton setups by name and puts them back on: the exact head, frame and
attachment in every slot.

1. Put the setup on your automaton.
2. `/cc save rng`
3. Later, with the automaton deactivated: `/cc equip rng`, or click it in the window.

Changes go through the game's own equip function, one per second. Each one is
checked before the next, and anything the server refuses is named at the end.

| Command | |
|---|---|
| `/cc` | show or hide the window |
| `/cc save <name>` | save what the automaton wears now |
| `/cc equip <name>` or `/cc <name>` | equip a set |
| `/cc show [name]` | list a set, or what is worn now |
| `/cc list`, `/cc delete <name>`, `/cc stop` | |

`/lac fwd setup <name>` in the PUP profile picks the maneuver pattern and equips
the set with the same name.

Reading the equipment in memory and the equip function come from PupSets by
Sippius, based on BluSets by atom0s (GPL v3).
