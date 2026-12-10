#!/usr/bin/env python3
# era-audit.py
#
# Scan every ChharLAC job profile for gear references and classify each
# item as:
#     OK      -- confirmed era-75 (in era_gear.lua)
#     POST    -- confirmed out-of-era (in era_gear_audit.lua), replacement suggested
#     UNKNOWN -- not catalogued, needs manual verification
#
# Filters out song names, WS names, mode names, LAC keywords.
#
# Usage:
#     python tools/era-audit/era-audit.py                 # all jobs
#     python tools/era-audit/era-audit.py BRD WHM         # specific jobs
#     python tools/era-audit/era-audit.py --json out.json # machine-readable
#
# Exit code: 0 if no POST hits across requested jobs; 1 otherwise.
# Can be wired into LINT.ps1 as a pre-commit check.

import os, re, sys, json, argparse
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
TPL  = REPO / 'profiles' / '_template'

# -----------------------------------------------------------------------------
# Load era catalogues
# -----------------------------------------------------------------------------
def load_catalog(path):
    txt = Path(path).read_text(encoding='utf-8', errors='replace')
    # ["Item Name"]  = { ... }
    return set(re.findall(r'\["([^"]+)"\]\s*=\s*\{', txt))

def load_audit(path):
    txt = Path(path).read_text(encoding='utf-8', errors='replace')
    out = {}
    for m in re.finditer(
        r'\["([^"]+)"\]\s*=\s*\{\s*era=\'(\w+)\'(?:,\s*replace="([^"]+)")?(?:,\s*notes=\'([^\']+)\')?',
        txt):
        name, era_kind, replace, notes = m.groups()
        out[name] = {'era': era_kind, 'replace': replace, 'notes': notes}
    return out

ERA   = load_catalog(TPL / 'era_gear.lua')
AUDIT = load_audit(TPL / 'era_gear_audit.lua')

# -----------------------------------------------------------------------------
# False-positive filters (song/WS/mode/keyword names picked up by the regex)
# -----------------------------------------------------------------------------
NOT_GEAR_SUBSTRINGS = (' Magic',
    # Weaponskills
    'Blade', 'Fists', 'Strike', 'Thrust',
    'Shot', 'Arrow', 'Shoulder', 'Swing', 'Cyclone', 'Burst',
    'Kick', 'Rampage', 'Smite', 'Fury', 'Howling', 'Combo',
    'Hexa', 'Black Halo', 'Spirits Within', 'Vorpal', 'Savage',
    'Dancing Edge', 'Evisceration', 'Shark Bite', 'Mercy Stroke',
    'Mandalic', "Rudra's", 'Shoha', 'Primal Rend', 'Chant du Cygne',
    'Mordant Rime', 'Last Stand', 'Leaden Salute', 'Wildfire',
    'Impulse Drive', 'Wheeling Thrust', 'Spiral Hell',
    'Pyrrhic Kleos', 'Cross Reaper', 'King\'s Justice',
    'Death Blossom', 'Steel Cyclone', 'Raging Rush',
    'Metatron Torment', 'Full Break', 'Shield Break',
    'Armor Break', 'Weapon Break', 'Ground Strike',
    'Spinning Scythe', 'Guillotine', 'Nightmare Scythe',
    "Blade:", "Tachi:", 'Spinning',
    # Songs
    'Minuet', 'March', 'Madrigal', 'Mambo', 'Prelude', 'Scherzo',
    'Ballad', 'Paeon', 'Requiem', 'Threnody', 'Elegy', 'Dirge',
    'Lullaby',  "Army's", 'Honor March',
    # BRD JAs
    'Soul Voice', 'Pianissimo', 'Troubadour', 'Nightingale',
    # WAR / MNK / PLD / DRK
    'Berserk', 'Warcry', 'Aggressor', 'Provoke', 'Defender',
    'Mighty Strikes', 'Restraint', 'Hundred Fists', 'Boost',
    'Focus', 'Dodge', 'Counterstance', 'Chi Blast', 'Chakra',
    'Shield Bash', 'Holy Circle', 'Sentinel', 'Cover', 'Rampart',
    'Divine Emblem', 'Shield Swipe', 'Palisade', 'Sepulcher',
    'Arcane Circle', 'Last Resort', 'Weapon Bash', 'Souleater',
    'Dread Spikes', 'Blood Weapon', 'Nether Void', 'Diabolic Eye',
    # WHM / SCH
    'Benediction', 'Devotion', 'Divine Seal', 'Afflatus',
    'Martyr', 'Protectra', 'Shellra',
    'Manafont', 'Elemental Seal', 'Convert', 'Chainspell',
    'Composure', 'Saboteur',
    'Light Arts', 'Dark Arts', 'Sublimation', 'Tabula Rasa',
    'Enlightenment', 'Penury', 'Parsimony', 'Celerity', 'Alacrity',
    'Rapture', 'Ebullience', 'Immanence', 'Perpetuance',
    'Modus Veritas', 'Addendum',
    # THF
    'Sneak Attack', 'Trick Attack', 'Hide', 'Flee', 'Steal',
    'Perfect Dodge', 'Mug', 'Despoil', 'Collaborator', 'Accomplice',
    'Assassin\'s Charge', 'Feint', 'Aura Steal',
    # NIN
    'Mijin Gakure', 'Futae', 'Sange', 'Yonin', 'Innin',
    # RNG / COR
    'Stealth Shot', 'Flashy Shot', 'Barrage', 'Scavenge',
    'Sharpshot', 'Velocity Shot', 'Bounty Shot', 'Camouflage',
    'Phantom Roll', 'Random Deal', 'Wild Card', 'Double-Up',
    'Snake Eye', 'Fold', 'Winning Streak',
    # BLU
    'Burst Affinity', 'Chain Affinity', 'Azure Lore', 'Convergence',
    'Diffusion', 'Efflux',
    # DRG
    'Jump', 'High Jump', 'Super Jump', 'Spirit Link', 'Ancient Circle',
    'Call Wyvern',
    # SAM
    'Meditate', 'Hasso', 'Seigan', 'Third Eye', 'Warding Circle',
    'Meikyo Shisui', 'Sekkanoki', 'Shikikoyo',
    # BST
    'Call Beast', 'Reward', 'Charm', 'Tame', 'Sic', 'Snarl',
    'Feral Howl', 'Killer Instinct',
    # DNC
    'Spectral Jig', 'Haste Samba', 'Drain Samba', 'Aspir Samba',
    'Chocobo Jig', 'Box Step', 'Stutter Step', 'Feather Step',
    'Quickstep', 'Curing Waltz', 'Divine Waltz', 'Healing Waltz',
    'Fan Dance', 'No Foot Rise', 'Trance', 'Saber Dance',
    'Climactic', 'Reverse', 'Building', 'Wild Flourish',
    'Animated Flourish', 'Desperate Flourish',
    # SMN
    'Elemental Siphon', 'Astral Flow', 'Mana Cede', 'Release',
    # PUP
    'Activate', 'Deploy', 'Deactivate', 'Repair', 'Maintenance',
    'Overdrive', 'Ventriloquy', 'Role Reversal', 'Tactical Switch',
    'Cooldown', 'Fire Maneuver', 'Ice Maneuver', 'Wind Maneuver',
    'Earth Maneuver', 'Thunder Maneuver', 'Water Maneuver',
    'Light Maneuver', 'Dark Maneuver',
    # Misc comment-only
    'Chharmaton', 'Bloody Bolts',    # NIN comment explaining the removed Sub bug
    'Pet Food',   # pet-food variants: Theta, Lambda, etc - items but trainer scope
    'Royal Spearman',    # wiki long-name appears in comment; short name is Ryl.Spr. Horn
    # /BLU subjob spells used as sets.Midcast keys (not items)
    'Head Butt', 'Metallic Body', 'Cocoon', 'Refueling', 'Cannonball', 'Pollen',
    # Axe weaponskills (Mistral Axe / Raging Axe / Rampage are WS, not items)
    'Mistral Axe', 'Raging Axe',
    # PUP chat strings printed via Core.chat (sentence-case comments/prints)
    'want this many', 'Item use', 'cannot use that', 'while healing',
)

JOB_CODES = {'WAR','MNK','WHM','BLM','RDM','THF','PLD','DRK','BST',
             'BRD','RNG','SAM','NIN','DRG','SMN','BLU','COR','PUP',
             'DNC','SCH'}

MODE_NAMES = {'Field','Town','DT','Refresh','Acc','Mod','MaxAcc','Normal',
              'PDT','MDT','Att','None','MB','Resistant','SIRD','Reraise',
              'TP','Default','Hybrid','Cure','Cura','Curaga',
              'Singing','Healing','Enhancing','Enfeebling','Elemental',
              'Divine','Dark','Utsusemi','Ninjutsu','NinjutsuDmg','NinjutsuEnfeeb',
              'BloodPactRage','BloodPactWard','BlueMagic','BlueMagicPhys',
              'BlueMagicMag','BlueMagicHeal','Helix','Perp',
              'Precast','Midcast','FastCast','SongWind','SongString',
              'SongLyre','SongDebuff','PetTP','PetWS','PetSpell',
              'PetHealing','PetOverdrive','TPModes','IdleStates',
              'Hybrid','Defense','Movement','Idle','WS','JA','Resting'}

def is_probably_gear(name):
    if len(name) < 4: return False
    if name.endswith('.'): return False
    if name in JOB_CODES: return False
    if name in MODE_NAMES: return False
    for ss in NOT_GEAR_SUBSTRINGS:
        if ss in name: return False
    # Pure titlecase word with no spaces is usually a code/variable
    if ' ' not in name and name[0].isupper() and name[1:].islower():
        return False
    return True

# -----------------------------------------------------------------------------
# Scan jobs
# -----------------------------------------------------------------------------
def scan(jobfile):
    txt = jobfile.read_text(encoding='utf-8', errors='replace')
    items = sorted(set(re.findall(r'"([A-Z][A-Za-z\x27\. +]+(?:\s*\+?\d)?)"', txt)))
    items = [i for i in items if is_probably_gear(i)]
    ok, post, unknown = [], [], []
    for it in items:
        if it in ERA: ok.append(it)
        elif it in AUDIT: post.append((it, AUDIT[it]))
        else: unknown.append(it)
    return ok, post, unknown

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('jobs', nargs='*', help='Specific jobs to audit (default: all)')
    ap.add_argument('--json', dest='json_out', help='Write machine-readable results here')
    ap.add_argument('--show-ok', action='store_true', help='List OK items too')
    args = ap.parse_args()

    all_jobs = sorted(f.stem for f in TPL.glob('*.lua')
                      if f.stem.isupper() and len(f.stem) == 3)
    jobs = args.jobs if args.jobs else all_jobs

    results = {}
    post_total = 0
    for j in jobs:
        f = TPL / f'{j}.lua'
        if not f.exists():
            print(f'  skip {j}: file not found')
            continue
        ok, post, unknown = scan(f)
        results[j] = {
            'ok': ok,
            'post': [{'name': n, **info} for n,info in post],
            'unknown': unknown,
        }
        post_total += len(post)

    # Pretty print
    print(f'\n=== Era-75 audit across {len(results)} job(s) ===\n')
    print(f'{"JOB":<5} {"OK":>5} {"POST":>5} {"UNK":>5}  worst finding')
    print('-' * 60)
    for j, r in results.items():
        worst = ''
        if r['post']:
            worst = f'POST: {r["post"][0]["name"]} -> {r["post"][0]["replace"]}'
        elif r['unknown']:
            worst = f'UNK: {r["unknown"][0]}'
        else:
            worst = 'clean'
        print(f'{j:<5} {len(r["ok"]):>5} {len(r["post"]):>5} {len(r["unknown"]):>5}  {worst}')

    print(f'\nTotal POST hits (need replacement): {post_total}')

    # Per-job details
    for j, r in results.items():
        if r['post'] or r['unknown']:
            print(f'\n--- {j} ---')
            if r['post']:
                print(f'  POST ({len(r["post"])}):')
                for p in r['post']:
                    print(f'    {p["name"]:<30}  ->  {p["replace"] or "(no replace)":<25}  [{p.get("notes") or ""}]')
            if r['unknown']:
                print(f'  UNKNOWN ({len(r["unknown"])}):')
                for u in r['unknown']:
                    print(f'    {u}')
        elif args.show_ok:
            print(f'\n--- {j} clean ({len(r["ok"])} OK) ---')

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(results, indent=2))
        print(f'\nWrote JSON: {args.json_out}')

    sys.exit(0 if post_total == 0 else 1)

if __name__ == '__main__':
    main()
