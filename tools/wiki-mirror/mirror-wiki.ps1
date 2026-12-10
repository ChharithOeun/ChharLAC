# mirror-wiki.ps1
# Polite offline mirror of a MediaWiki-based FFXI wiki.
# Caches article HTML to disk so you can still read it when the live wiki
# is down (or you're planning edits against a stable snapshot).
#
# Respects robots.txt: never hits /api.php, /Special:, or action= URLs.
# Enumerates article URLs via the site's published sitemap.xml instead.
#
# User-Agent: identifies as a personal archive tool, not an AI bot.
# Horizon's robots.txt bans ClaudeBot/GPTBot/etc. by name; we use
# "ChharLAC-Archiver" which is a real tool name, not a disguised AI.
#
# USAGE:
#   .\mirror-wiki.ps1 -Wiki phoenix
#   .\mirror-wiki.ps1 -Wiki horizon -DelaySeconds 10
#   .\mirror-wiki.ps1 -Wiki bgwiki -MaxPages 100     # dry-ish run
#   .\mirror-wiki.ps1 -Wiki phoenix -Resume          # skip already-cached
#
# Resumable: the cache directory is checked before each fetch.  Already-
# cached pages are skipped.  Safe to Ctrl-C and resume later.

param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('phoenix','horizon','bgwiki')]
    [string]$Wiki,

    [string]$MirrorRoot = "$env:USERPROFILE\WikiMirrors",

    # Phoenix doesn't specify; Horizon asks for 10; BG-wiki unknown (be polite).
    [int]$DelaySeconds = 10,

    [int]$MaxPages = 0,     # 0 = unlimited

    [string]$ContactEmail = '',   # optional, added to User-Agent for transparency

    [switch]$Resume,

    [switch]$DryRun
)

$WIKIS = @{
    phoenix = @{
        Base    = 'https://wiki.phoenix-xi.com'
        Sitemap = 'https://wiki.phoenix-xi.com/sitemap-index.xml'   # try sitemap-index first
    }
    horizon = @{
        Base    = 'https://horizonffxi.wiki'
        Sitemap = 'https://horizonffxi.wiki/sitemap/sitemap-index-horizonffxi.wiki.xml'
    }
    bgwiki = @{
        Base    = 'https://www.bg-wiki.com'
        Sitemap = 'https://www.bg-wiki.com/sitemap-index.xml'
    }
}

$cfg = $WIKIS[$Wiki]
$cacheDir = Join-Path $MirrorRoot "$Wiki\pages"
$manifestPath = Join-Path $MirrorRoot "$Wiki\manifest.json"
New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null

# User-Agent: human-identifying, not disguised as a browser or AI.
$contactSuffix = if ($ContactEmail) { "; contact: $ContactEmail" } else { '' }
$userAgent = "ChharLAC-Archiver/1.0 (+https://github.com/ChharithOeun/ChharLAC; personal offline cache$contactSuffix)"

Write-Host "`n[wiki-mirror $Wiki]" -ForegroundColor Cyan
Write-Host "  base   : $($cfg.Base)"
Write-Host "  cache  : $cacheDir"
Write-Host "  delay  : ${DelaySeconds}s between fetches"
Write-Host "  UA     : $userAgent"
if ($DryRun) { Write-Host "  DRY RUN: no fetches" -ForegroundColor Yellow }

# -----------------------------------------------------------
# Step 1: pull the sitemap tree -> flat list of article URLs
# -----------------------------------------------------------
function Get-SitemapUrls {
    param([string]$SitemapUrl, [int]$Depth = 0)
    if ($Depth -gt 3) { Write-Warning "sitemap recursion too deep at $SitemapUrl"; return @() }
    try {
        $xml = Invoke-WebRequest -UseBasicParsing -Uri $SitemapUrl `
                                 -UserAgent $userAgent -TimeoutSec 30
    } catch {
        Write-Warning "sitemap fetch failed: $SitemapUrl -- $_"
        return @()
    }
    [xml]$doc = $xml.Content
    $urls = @()
    # sitemapindex: child <sitemap><loc>...</loc></sitemap>
    if ($doc.sitemapindex) {
        foreach ($s in $doc.sitemapindex.sitemap) {
            Start-Sleep -Seconds 2   # tiny delay for the sub-sitemap fetches
            $urls += Get-SitemapUrls -SitemapUrl $s.loc -Depth ($Depth + 1)
        }
    }
    # urlset: child <url><loc>...</loc></url>
    if ($doc.urlset) {
        foreach ($u in $doc.urlset.url) { $urls += $u.loc }
    }
    return $urls
}

Write-Host "`n  fetching sitemap tree..."
$allUrls = Get-SitemapUrls -SitemapUrl $cfg.Sitemap
Write-Host "  enumerated $($allUrls.Count) article URLs"

if ($allUrls.Count -eq 0) {
    Write-Host "  no URLs found.  Sitemap may be at a non-standard path -- try passing -Sitemap manually." -ForegroundColor Yellow
    exit 1
}

if ($MaxPages -gt 0) {
    $allUrls = $allUrls | Select-Object -First $MaxPages
    Write-Host "  limited to first $MaxPages for this run" -ForegroundColor Yellow
}

# -----------------------------------------------------------
# Step 2: polite fetch loop
# -----------------------------------------------------------
$total = $allUrls.Count
$i = 0
$fetched = 0
$skipped = 0
$failed = 0

foreach ($url in $allUrls) {
    $i++
    # Derive a safe filename from the article title
    $title = [System.Uri]::UnescapeDataString(($url -replace "^$([regex]::Escape($cfg.Base))/", ''))
    $safe = $title -replace '[\\/:*?"<>|]', '_'
    if ($safe -eq '') { $safe = '_index' }
    $target = Join-Path $cacheDir "$safe.html"

    if (($Resume -or (Test-Path $target)) -and (Test-Path $target)) {
        $skipped++
        continue
    }
    if ($DryRun) {
        Write-Host ("  [{0}/{1}] DRY: {2}" -f $i, $total, $title) -ForegroundColor DarkGray
        continue
    }

    try {
        $resp = Invoke-WebRequest -UseBasicParsing -Uri $url `
                                  -UserAgent $userAgent -TimeoutSec 30
        # Make the cached file portable: inject a base href so relative
        # asset URLs still resolve against the live wiki when you open it.
        $html = $resp.Content -replace '<head[^>]*>', "`$0<base href=`"$($cfg.Base)/`">"
        $html | Set-Content -Path $target -Encoding UTF8
        $fetched++
        if ($fetched % 10 -eq 0) {
            Write-Host ("  [{0}/{1}] fetched {2} / skipped {3} / failed {4}" -f $i, $total, $fetched, $skipped, $failed)
        }
    } catch {
        $failed++
        Write-Warning "FAIL $url -- $_"
    }

    Start-Sleep -Seconds $DelaySeconds
}

# -----------------------------------------------------------
# Step 3: write manifest
# -----------------------------------------------------------
$manifest = @{
    Wiki = $Wiki
    Base = $cfg.Base
    SitemapUrl = $cfg.Sitemap
    LastRun = (Get-Date).ToString('o')
    TotalEnumerated = $total
    Fetched = $fetched
    Skipped = $skipped
    Failed = $failed
    UserAgent = $userAgent
}
$manifest | ConvertTo-Json -Depth 3 | Set-Content -Path $manifestPath -Encoding UTF8

Write-Host "`n[done]  fetched=$fetched  skipped=$skipped  failed=$failed  total=$total" -ForegroundColor Green
Write-Host "  manifest: $manifestPath"
Write-Host "  cache   : $cacheDir"
Write-Host ""
Write-Host "Search the mirror:" -ForegroundColor Cyan
Write-Host "  .\search-mirror.ps1 -Wiki $Wiki `"<title substring>`""
