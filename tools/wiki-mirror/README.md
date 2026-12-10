# ChharLAC Wiki Mirror

Polite offline mirror for the three FFXI private-server wikis.
When a wiki is down (or you're researching changes against a stable
snapshot before editing), the cached HTML stays reachable locally.

## Supported wikis

| Wiki | URL | Approx size | Notes |
|---|---|---|---|
| **Phoenix** | `wiki.phoenix-xi.com` | small (~1k pages) | Full mirror recommended |
| **Horizon** | `horizonffxi.wiki` | medium (~5k pages) | Full mirror possible; ~14 hours at 10s delay |
| **BG-wiki** | `bg-wiki.com` | huge (~100k pages) | Era-75 filter recommended |

## Install

Nothing to install — scripts use PowerShell's built-in `Invoke-WebRequest`.
Cache lives in `%USERPROFILE%\WikiMirrors\<wiki>\pages\` by default.

## Usage

Full Phoenix mirror (default 10s delay, ~3 hours for 1000 pages):

```powershell
.\mirror-wiki.ps1 -Wiki phoenix
```

Resume an interrupted run:

```powershell
.\mirror-wiki.ps1 -Wiki phoenix -Resume
```

Dry-run (see what would be fetched, no network):

```powershell
.\mirror-wiki.ps1 -Wiki phoenix -DryRun
```

Horizon with contact email in the UA (admins can reach you if needed):

```powershell
.\mirror-wiki.ps1 -Wiki horizon -ContactEmail you@example.com
```

Search the mirror once populated:

```powershell
.\search-mirror.ps1 "Jaggedy"                    # all wikis, title match
.\search-mirror.ps1 "Cure" -Wiki bgwiki -Content # content grep
.\search-mirror.ps1 "Serket Ring" -Open          # open first match
```

## Ethics / rate limiting

- **Respects robots.txt.**  Never hits `/api.php`, `/Special:`, or
  action/diff/oldid URLs.  Fetches only the article URLs the wiki's
  own published sitemap advertises.
- **Human-identifying User-Agent**: `ChharLAC-Archiver/1.0 ...`.
  Not disguised as a browser or AI bot.  Horizon's robots.txt
  explicitly bans ClaudeBot/GPTBot/etc. by name; this tool is not
  any of those and identifies itself honestly.
- **10-second default delay** between page fetches, matching Horizon's
  `Crawl-delay: 10`.  Phoenix doesn't specify; 10s is still polite.
- **Full mirrors take hours to days.**  Horizon ~14 hours.  BG-wiki
  only reasonable with a category filter.  Leave the window open
  overnight.
- **If the wiki admin asks you to stop**, stop.  Personal archival is
  defensible; mass redistribution isn't.  Don't publish the mirror.

## When mirrors don't work

If a wiki's sitemap isn't at the default path, the script will print
`no URLs found`.  Check the wiki's `robots.txt` -- the `Sitemap:` line
at the top gives the real path:

```powershell
curl https://<wiki>/robots.txt
```

Then edit the `$WIKIS` map at the top of `mirror-wiki.ps1` or extend
the script to accept a `-SitemapUrl` override.

## What's NOT in this tool

- **No MediaWiki editing.**  To contribute edits back to a wiki,
  use the wiki's web interface + a real account.  Batch-edit tooling
  that posts to `/api.php` would both violate the "no api.php" rule
  in robots.txt and require storing wiki credentials -- out of scope.
- **No AI summarization / rewriting of mirrored content.**  Cached
  pages are read-only references, not training data.

## File layout

```
%USERPROFILE%\WikiMirrors\
├── phoenix\
│   ├── pages\
│   │   ├── Main_Page.html
│   │   ├── Jaggedy-Eared_Jack.html
│   │   └── ...
│   └── manifest.json
├── horizon\
│   └── ...
└── bgwiki\
    └── ...
```

Each cached file has a `<base href="...">` injected so relative asset
URLs (images, CSS) still resolve against the live wiki when you
double-click the HTML.  If the live wiki is down, images won't load
but the text is there.
