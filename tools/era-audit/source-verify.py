#!/usr/bin/env python3
# source-verify.py
#
# Cross-reference ChharLAC's era_gear.lua catalog and every "UNKNOWN"
# item flagged by era-audit.py against Phoenix's actual item database
# (sql/items.sql) -- the authoritative source of truth.
#
# For each item we check three things:
#   1. Does the item exist in Phoenix items.sql at all?
#   2. If yes, what's its real level requirement (level_min)?
#   3. If no, is it probably a POST (Reforged/Abyssea/Rhapsodies) name?
#
# Output (printed + optional JSON):
#   FOUND     - item exists on Phoenix, prints level + any catalog delta
#   MISSING   - item name not in items.sql; likely POST or typo
#   LVL_MISMATCH - item exists but level in era_gear.lua differs from source
#   UNK_FOUND - previously UNK item that Phoenix confirms exists (add to catalog)
#   UNK_MISS  - previously UNK item that Phoenix doesn't have (confirm POST)
#
# Usage:
#   python source-verify.py T:\Phoenix-source
#   python source-verify.py T:\Phoenix-source --json out.json
#   python source-verify.py T:\Phoenix-source --only PLD RNG PUP     # jobs
#   python source-verify.py T:\Phoenix-source --catalog-only         # skip UNK scan

import os, re, sys, json, argparse
from pathlib import Path
from collections import defaultdict

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
TPL  = REPO / 'profiles' / '_template'

# -----------------------------------------------------------------------------
# Parse Phoenix items.sql
# -----------------------------------------------------------------------------
# Rows look like:
#   INSERT INTO `item_equipment` VALUES (17020,'self_bow','Self Bow',...)
#   INSERT INTO `item_weapon`    VALUES (17050,'boomerang','Boomerang',...,10,...)
# We want: short_name (col 1), display_name (col 2), level (varies by table)
def parse_items_sql(path):
    print(f'  parsing {path}...', end=' ', flush=True)
    items = {}   # name_lower -> {'id':..., 'name':..., 'level':..., 'table':...}
    size = Path(path).stat().st_size
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            if not line.startswith('INSERT INTO'):
                continue
            m = re.match(r"INSERT INTO `(item_\w+)` VALUES (.+);$", line)
            if not m: continue
            table = m.group(1)
            # Split multi-row INSERT into individual value tuples
            vals_text = m.group(2)
            # Rough tokenisation: look for ( ... ) groups; handles strings with commas
            for row in re.finditer(r'\(([^)]+(?:\([^)]*\)[^)]*)*)\)', vals_text):
                fields = [f.strip().strip("'") for f in _split_sql(row.group(1))]
                if len(fields) < 3: continue
                try:
                    item_id = int(fields[0])
                    short = fields[1]
                    display = fields[2]
                except (ValueError, IndexError):
                    continue
                # Level column varies: item_weapon [11], item_equipment [varies]
                level = None
                if table == 'item_weapon' and len(fields) > 10:
                    try: level = int(fields[10])
                    except ValueError: pass
                elif table == 'item_equipment' and len(fields) > 5:
                    # schema: id, name, display, flags, stacksize, ..., level, slots, ...
                    for i in range(4, min(len(fields), 12)):
                        try:
                            v = int(fields[i])
                            if 1 <= v <= 99:
                                level = v
                                break
                        except ValueError: pass
                items[display.lower()] = {
                    'id': item_id, 'name': display, 'level': level, 'table': table,
                }
    print(f'got {len(items)} items')
    return items

def _split_sql(vals):
    # Split comma-separated SQL values, respecting quotes.
    out, cur, in_str = [], '', False
    i = 0
    while i < len(vals):
        c = vals[i]
        if c == "'" and (i == 0 or vals[i-1] != '\\'):
            in_str = not in_str
            cur += c
        elif c == ',' and not in_str:
            out.append(cur)
            cur = ''
        else:
            cur += c
        i += 1
    if cur: out.append(cur)
    return out

# -----------------------------------------------------------------------------
# Load our catalog + UNK items
# -----------------------------------------------------------------------------
def load_catalog():
    txt = (TPL / 'era_gear.lua').read_text(encoding='utf-8', errors='replace')
    cat = {}
    for m in re.finditer(
        r'\["([^"]+)"\]\s*=\s*\{\s*lvl=(\d+)(?:,\s*jobs="([^"]*)")?(?:[^}]*uncertain=(\w+))?[^}]*\}',
        txt):
        name, lvl, jobs, uncertain = m.groups()
        cat[name] = {'lvl': int(lvl), 'jobs': jobs or '', 'uncertain': uncertain == 'true'}
    return cat

def load_unk():
    """Run era-audit silently, capture UNK items per job."""
    import subprocess
    try:
        out = subprocess.check_output(
            [sys.executable, str(HERE / 'era-audit.py'), '--json', '/tmp/.era-audit.json'],
            stderr=subprocess.DEVNULL, timeout=30)
    except Exception:
        return {}
    try:
        data = json.loads(Path('/tmp/.era-audit.json').read_text())
    except Exception:
        return {}
    return {job: r['unknown'] for job, r in data.items() if r.get('unknown')}

# -----------------------------------------------------------------------------
# Verify
# -----------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('phoenix_root', help='Path to Phoenix-source clone (e.g. T:\\Phoenix-source)')
    ap.add_argument('--json', dest='json_out')
    ap.add_argument('--only', nargs='*', help='Limit UNK scan to these jobs')
    ap.add_argument('--catalog-only', action='store_true', help='Only verify catalog, skip UNK scan')
    args = ap.parse_args()

    sql_path = Path(args.phoenix_root) / 'sql' / 'items.sql'
    if not sql_path.exists():
        print(f'ERROR: items.sql not found at {sql_path}', file=sys.stderr)
        sys.exit(1)

    print(f'=== Phoenix source: {args.phoenix_root} ===')
    items = parse_items_sql(sql_path)
    catalog = load_catalog()
    print(f'  our catalog: {len(catalog)} items')

    results = {'found': [], 'missing': [], 'lvl_mismatch': [], 'unk_found': [], 'unk_miss': []}

    # Phase 1: verify catalog
    print(f'\n=== Phase 1: verify era_gear.lua against Phoenix ({len(catalog)} items) ===')
    for name, info in sorted(catalog.items()):
        phx = items.get(name.lower())
        if not phx:
            results['missing'].append({'name': name, 'catalog_lvl': info['lvl']})
            continue
        entry = {'name': name, 'phoenix_id': phx['id'], 'phoenix_lvl': phx['level'], 'catalog_lvl': info['lvl']}
        if phx['level'] and phx['level'] != info['lvl']:
            results['lvl_mismatch'].append(entry)
        else:
            results['found'].append(entry)

    # Phase 2: UNK scan
    if not args.catalog_only:
        print(f'\n=== Phase 2: resolve UNK items from era-audit ===')
        unk = load_unk()
        jobs_to_scan = args.only if args.only else sorted(unk.keys())
        for job in jobs_to_scan:
            for u in unk.get(job, []):
                phx = items.get(u.lower())
                if phx:
                    results['unk_found'].append({'job': job, 'name': u, 'phoenix_id': phx['id'], 'phoenix_lvl': phx['level']})
                else:
                    results['unk_miss'].append({'job': job, 'name': u})

    # Report
    print(f'\n=== RESULTS ===')
    print(f'  catalog verified ERA  : {len(results["found"])}')
    print(f'  catalog MISSING on phx: {len(results["missing"])}  (likely POST or typo)')
    print(f'  catalog LVL MISMATCH  : {len(results["lvl_mismatch"])}')
    print(f'  UNK items found on phx: {len(results["unk_found"])}  (add to catalog)')
    print(f'  UNK items not on phx  : {len(results["unk_miss"])}  (likely POST / not gear)')

    if results['missing']:
        print(f'\n--- MISSING from Phoenix (currently in era_gear.lua but not in items.sql) ---')
        for m in results['missing'][:20]:
            print(f'  {m["name"]:<32}  catalog says lvl {m["catalog_lvl"]}')
        if len(results['missing']) > 20:
            print(f'  ... and {len(results["missing"]) - 20} more')

    if results['lvl_mismatch']:
        print(f'\n--- LEVEL MISMATCH (catalog vs Phoenix items.sql) ---')
        for m in results['lvl_mismatch']:
            print(f'  {m["name"]:<32}  catalog={m["catalog_lvl"]}  phoenix={m["phoenix_lvl"]}  (id={m["phoenix_id"]})')

    if results['unk_found']:
        print(f'\n--- UNK items that EXIST on Phoenix (add to catalog!) ---')
        by_job = defaultdict(list)
        for u in results['unk_found']: by_job[u['job']].append(u)
        for job, items_list in sorted(by_job.items()):
            print(f'  {job}:')
            for u in items_list:
                print(f'    {u["name"]:<32}  lvl {u["phoenix_lvl"] or "?"}  (id={u["phoenix_id"]})')

    if results['unk_miss']:
        print(f'\n--- UNK items NOT on Phoenix (POST, comment, or WS name) ---')
        by_job = defaultdict(list)
        for u in results['unk_miss']: by_job[u['job']].append(u)
        for job, items_list in sorted(by_job.items()):
            print(f'  {job}:  {", ".join(u["name"] for u in items_list)}')

    if args.json_out:
        Path(args.json_out).write_text(json.dumps(results, indent=2))
        print(f'\nWrote JSON: {args.json_out}')

if __name__ == '__main__':
    main()
