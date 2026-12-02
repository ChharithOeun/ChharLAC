# Contributing to ChharLAC

Thanks for considering a contribution.  ChharLAC is a hobby project,
not a full-time one — I'll do my best to review PRs within a week.

## Scope

ChharLAC is specifically for **era-75 (ToAU/WoTG-cap) FFXI private
servers running Ashita v4**.  It's tested on Phoenix XI and Horizon XI.
It should work on any LandSandBoat-descended server; it may work on
later-era servers with gear overrides.

Great contributions:
- Gear fixes for era-75 pieces I missed or misspelled
- Compatibility notes for other private servers (CatsEyeXI, etc.)
- Additional per-WS overlays for jobs I don't play
- Test harness improvements
- Documentation clarity

Out of scope:
- Retail-era (iLevel) gear — stays on a separate branch if ever added
- Non-Ashita clients (Windower parity)
- Features that could be bannable on most servers (auto-attack, auto-cure
  on party, pathing, etc.)  See the audit series in `docs/` for the lines
  I've drawn.

## Repo layout

```
addons/chharlac/          — the engine fork (don't edit unless upstreaming)
profiles/_template/       — shared gear defs; what every character inherits
profiles/_template/
  lac_core.lua            — the behaviour layer (biggest file; where most
                            PRs land)
  subjob_features.lua     — shared /WAR, /NIN, etc. automation
  <JOB>.lua               — per-job sets + handlers
  era_gear.lua            — era-75 reference catalog
docs/                     — audits, API references, security notes
tools/                    — build / lint / extraction scripts
DEPLOY-CHHARLAC.ps1       — public installer
LINT.ps1                  — pre-commit syntax + drift check
```

## Before you push

Run the lint script:

```powershell
.\LINT.ps1
```

It checks:
1. Lua syntax (`luac -p`) on every profile
2. Core and subjob_features load clean
3. No drift between repo profiles and your deployed Ashita config
4. Common bad patterns (missing commas, duplicate keys, etc.)

All checks should pass.

## PR etiquette

- One topic per PR.  "Fix PUP ammo refresh" and "Add new WHM cure
  overlay" are two PRs, not one.
- Reference the Phoenix/LSB source when you can — `scripts/globals/*.lua`
  is the canonical answer for "does gear X actually do Y".
- Update `CHANGELOG.md` with a one-line entry.
- If your PR adds a new helper to `lac_core.lua`, add a harness test in
  `tests/` (lupa-runnable) demonstrating the expected behaviour.

## Gear accuracy

When you add or correct a gear piece, please verify:
- The item exists in era (Phoenix sql/items.sql or BG-wiki confirms)
- The exact in-game short name (Ashita matches resource names, not wiki
  long-names — e.g. `"Ryl.Spr. Horn"`, not `"Royal Spearman's Horn"`)
- The stat is what you say it is (BG-wiki or in-game `/check` on a
  wearer)

If you're not sure, mark it with a `-- UNVERIFIED` comment and open the
PR anyway — I'll help verify.

## Server-specific tweaks

If your private server has different tuning (longer song durations,
nerfed trainer rates, blocked commands), prefer a **runtime flag** over a
hardcoded value.  Example:

```lua
if Core.server == 'horizon' then
    maxCures = 3   -- Horizon caps WHM auto-cure stack
end
```

Set `Core.server` in `lac_core.lua`; the DEPLOY script can bake the right
value for your install.

## License

By submitting a PR you agree your contribution is MIT-licensed (same as
the rest of the project + upstream LuAshitacast).

## Questions?

Open a GitHub issue, tag it "question".  I usually reply within a day.
