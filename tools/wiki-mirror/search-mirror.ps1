# search-mirror.ps1
# Search the local wiki mirror by page title (filename substring) and
# optionally open matches in your default browser.
#
# USAGE:
#   .\search-mirror.ps1 "Jaggedy"                     # all wikis
#   .\search-mirror.ps1 "Shining Blade" -Wiki bgwiki  # one wiki
#   .\search-mirror.ps1 "Cure" -Content               # grep inside pages too (slow)
#   .\search-mirror.ps1 "Serket" -Open                # open first match in browser

param(
    [Parameter(Position=0, Mandatory=$true)]
    [string]$Query,

    [ValidateSet('phoenix','horizon','bgwiki','all')]
    [string]$Wiki = 'all',

    [string]$MirrorRoot = "$env:USERPROFILE\WikiMirrors",

    [switch]$Content,     # grep inside the cached HTML too
    [switch]$Open         # open the first match in default browser
)

$wikis = if ($Wiki -eq 'all') { @('phoenix','horizon','bgwiki') } else { @($Wiki) }
$matches = @()

foreach ($w in $wikis) {
    $dir = Join-Path $MirrorRoot "$w\pages"
    if (-not (Test-Path $dir)) { continue }

    # Title match (filename contains query, case-insensitive)
    $titleHits = Get-ChildItem -Path $dir -Filter '*.html' -File |
        Where-Object { $_.BaseName -match [regex]::Escape($Query) }
    foreach ($h in $titleHits) {
        $matches += [pscustomobject]@{
            Wiki  = $w
            Title = $h.BaseName
            Path  = $h.FullName
            Match = 'title'
        }
    }

    # Optional: content grep -- slow but finds anything
    if ($Content) {
        $contentHits = Select-String -Path "$dir\*.html" -Pattern $Query -SimpleMatch -List
        foreach ($h in $contentHits) {
            $existing = $matches | Where-Object { $_.Path -eq $h.Path }
            if (-not $existing) {
                $matches += [pscustomobject]@{
                    Wiki  = $w
                    Title = [IO.Path]::GetFileNameWithoutExtension($h.Path)
                    Path  = $h.Path
                    Match = 'content'
                }
            }
        }
    }
}

if ($matches.Count -eq 0) {
    Write-Host "No matches for '$Query' in $($wikis -join '+')" -ForegroundColor Yellow
    exit
}

Write-Host "`nFound $($matches.Count) match(es):`n" -ForegroundColor Cyan
$matches | Format-Table Wiki, Match, Title -AutoSize

if ($Open) {
    $first = $matches | Select-Object -First 1
    Write-Host "`nOpening: $($first.Title) [$($first.Wiki)]" -ForegroundColor Green
    Start-Process $first.Path
}
