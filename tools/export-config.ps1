# Saves the current look of this PC into the repository's config folder:
#   config\windhawk\mods.json            - which Windhawk mods, versions, checksums
#   config\windhawk\settings\<id>.json   - every setting of each mod
# Run it after you change something in Windhawk, then commit the config folder.
# Reading HKLM needs no admin rights.
param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
    [string[]]$ModIds = @('windows-11-taskbar-styler','taskbar-dock-animation','windows-11-start-menu-styler','windows-11-notification-center-styler','windows-11-file-explorer-styler')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $RepoRoot 'scripts\common.ps1')
$wh = Get-WindhawkPaths
if (-not $wh) { throw 'Windhawk is not installed.' }
$modsKey = $wh.ModsKey
$cfg = Join-Path $RepoRoot 'config'
$setDir = Join-Path $cfg 'windhawk\settings'
New-Item -ItemType Directory -Force -Path $setDir | Out-Null

function Write-Json($obj, $path) {
    $json = ConvertTo-Json -InputObject $obj -Depth 10
    # ConvertTo-Json escapes < > ' & as \u003c etc.; put them back so the files stay readable.
    $json = $json -replace '\\u003c','<' -replace '\\u003e','>' -replace '\\u0027',"'" -replace '\\u0026','&'
    Write-Utf8NoBom $path ($json + "`n")
}

$old = (Get-Content -LiteralPath (Join-Path $cfg 'windhawk\mods.json') -Raw -Encoding UTF8 | ConvertFrom-Json).mods
$mods = @()
foreach ($id in $ModIds) {
    $key = Join-Path $modsKey $id
    if (-not (Test-Path -LiteralPath $key)) { Write-Warning "$id is not installed, skipped"; continue }
    $m = Get-ItemProperty -LiteralPath $key
    $dll = Join-Path $wh.ModsDir $m.LibraryFileName
    $entry = [ordered]@{
        id           = $id
        version      = $m.Version
        include      = $m.Include
        exclude      = $m.Exclude
        architecture = $m.Architecture
        sha256       = (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash
    }
    # The oldest Windows build for the mod is set by hand: keep it.
    $min = ($old | Where-Object { $_.id -eq $id }).minBuild
    if ($min) { $entry.minBuild = $min }
    $mods += $entry
    $sk = Get-Item -LiteralPath (Join-Path $key 'Settings')
    $rows = foreach ($n in $sk.GetValueNames()) {
        [ordered]@{ name = $n; kind = $sk.GetValueKind($n).ToString(); value = $sk.GetValue($n) }
    }
    # Sort so that controlStyles[2] comes before controlStyles[10] and diffs stay small.
    $rows = $rows | Sort-Object { [regex]::Replace($_.name, '\d+', { param($x) $x.Value.PadLeft(4, '0') }) }
    Write-Json @($rows) (Join-Path $setDir "$id.json")
}
Write-Json ([ordered]@{ mods = $mods }) (Join-Path $cfg 'windhawk\mods.json')

"Exported $($mods.Count) mods to $cfg"
