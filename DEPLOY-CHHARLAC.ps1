# DEPLOY-CHHARLAC.ps1
# Installs ChharLAC (our fork of LuAshitacast) alongside the original.
# Safe to run multiple times -- overwrites the chharlac addon folder and
# copies profiles so /lac fwd commands keep working while /chharlac fwd
# commands gain the new branding.
#
# Preserves Thorny's MIT license + copyright notice per the fork terms.
#
# USAGE:
#   .\DEPLOY-CHHARLAC.ps1                 # deploy to default Ashita path
#   .\DEPLOY-CHHARLAC.ps1 -AshitaRoot X   # custom install path
#
# AFTER DEPLOY:
#   1. In Ashita console: /addon load chharlac
#   2. Change job to trigger profile load
#   3. Try: /chharlac fwd rng status  (same command surface as /lac)
#   4. When satisfied, unload the old: /addon unload luashitacast

param(
    [string]$AshitaRoot = 'C:\Games\PhoenixXI',
    [string]$RepoRoot   = (Split-Path -Parent $MyInvocation.MyCommand.Path)
)

$AddonDest  = Join-Path $AshitaRoot 'addons\chharlac'
$ConfigSrc  = Join-Path $AshitaRoot 'config\addons\luashitacast'
$ConfigDest = Join-Path $AshitaRoot 'config\addons\chharlac'
$AddonSrc   = Join-Path $RepoRoot   'addons\chharlac'

Write-Host "`n[ChharLAC deploy]" -ForegroundColor Cyan
Write-Host "  Ashita root : $AshitaRoot"
Write-Host "  Addon dest  : $AddonDest"
Write-Host "  Config dest : $ConfigDest"

if (-not (Test-Path $AddonSrc)) {
    Write-Host "ERROR: addon source not found at $AddonSrc" -ForegroundColor Red
    exit 1
}

# 1. Deploy the engine
if (Test-Path $AddonDest) { Remove-Item -Recurse -Force $AddonDest }
Copy-Item -Recurse -Force $AddonSrc $AddonDest
$count = (Get-ChildItem -Recurse -File $AddonDest | Measure-Object).Count
Write-Host "  [1/3] Engine copied ($count files)" -ForegroundColor Green

# 1b. Deploy the helper addons and the libraries they share
foreach ($name in @('chharcontrol', 'chharmaton', 'chhartarget', 'chharburst', 'libs')) {
    $src = Join-Path $RepoRoot "addons\$name"
    if (-not (Test-Path $src)) { continue }
    $dest = Join-Path $AshitaRoot "addons\$name"
    if (-not (Test-Path $dest)) { New-Item -ItemType Directory -Path $dest | Out-Null }
    Copy-Item -Recurse -Force "$src\*" $dest
}
Write-Host "        Helper addons and libraries copied" -ForegroundColor Green

# 2. Mirror existing luashitacast config into chharlac config dir so
#    profile folders (e.g. Chharizard_3679, Seahawks_12459, _template) work.
if (Test-Path $ConfigSrc) {
    if (-not (Test-Path $ConfigDest)) { New-Item -ItemType Directory -Path $ConfigDest | Out-Null }
    Copy-Item -Recurse -Force "$ConfigSrc\*" $ConfigDest
    Write-Host "  [2/3] Profiles mirrored from luashitacast config" -ForegroundColor Green
} else {
    Write-Host "  [2/3] No existing luashitacast config found -- skipping mirror" -ForegroundColor Yellow
}

# 3. Each job file references the Core via 'config/addons/luashitacast/_template/lac_core.lua'.
#    Rewrite those path refs in the mirrored config to use the chharlac dir.
$profileFiles = Get-ChildItem -Recurse -Filter *.lua -Path $ConfigDest -ErrorAction SilentlyContinue
$rewritten = 0
foreach ($f in $profileFiles) {
    $src = Get-Content -Raw -Path $f.FullName
    $new = $src -replace 'config/addons/luashitacast/', 'config/addons/chharlac/'
    if ($new -ne $src) {
        Set-Content -Path $f.FullName -Value $new -NoNewline
        $rewritten++
    }
}
Write-Host "  [3/3] Rewrote $rewritten profile files to reference chharlac config path" -ForegroundColor Green

Write-Host "`nDone.  To activate:" -ForegroundColor Cyan
Write-Host "  /addon load chharlac"
Write-Host "  (keep luashitacast loaded in parallel for A/B testing; unload when happy)"
Write-Host ""
Write-Host "Commands:" -ForegroundColor Cyan
Write-Host "  /chharlac fwd rng toggle     -- auto-ranged"
Write-Host "  /chharlac fwd train toggle   -- hidden trainer"
Write-Host "  /chharlac fwd autosird toggle"
Write-Host "  (Old /lac fwd ... still works too -- all four prefixes are accepted)"
