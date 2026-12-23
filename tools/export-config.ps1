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

# Windhawk keeps its paths in windhawk.ini next to windhawk.exe.
$dir = 'HKLM:\SOFTWARE\WOW6432Node', 'HKLM:\SOFTWARE' |
    ForEach-Object { (Get-ItemProperty "$_\Microsoft\Windows\CurrentVersion\Uninstall\Windhawk" -ErrorAction SilentlyContinue).InstallLocation } |
    Where-Object { $_ } | Select-Object -First 1
if (-not $dir) { throw 'Windhawk is not installed.' }
$dir = $dir.Trim('"')
$ini = Get-Content -LiteralPath (Join-Path $dir 'windhawk.ini') -Raw
$data = '%ProgramData%\Windhawk'; $reg = 'HKLM\SOFTWARE\Windhawk'
if ($ini -match '(?m)^AppDataPath=(.+?)\s*$') { $data = $Matches[1] }
if ($ini -match '(?m)^RegistryKey=(.+?)\s*$') { $reg = $Matches[1] }
$modsDir = [IO.Path]::Combine($dir, [Environment]::ExpandEnvironmentVariables($data), 'Engine\Mods\64')
$modsKey = ($reg -replace '^HKLM\\', 'HKLM:\') + '\Engine\Mods'

$cfg = Join-Path $RepoRoot 'config'
$setDir = Join-Path $cfg 'windhawk\settings'
New-Item -ItemType Directory -Force -Path $setDir | Out-Null

function Write-Json($obj, $path) {
    $json = ConvertTo-Json -InputObject $obj -Depth 10
    # ConvertTo-Json escapes < > ' & as \u003c etc.; put them back so the files stay readable.
    $json = $json -replace '\\u003c','<' -replace '\\u003e','>' -replace '\\u0027',"'" -replace '\\u0026','&'
    [IO.File]::WriteAllText($path, ($json -replace "`r", '') + "`n", (New-Object Text.UTF8Encoding $false))
}

$old = (Get-Content -LiteralPath (Join-Path $cfg 'windhawk\mods.json') -Raw -Encoding UTF8 | ConvertFrom-Json).mods
$mods = @()
foreach ($id in $ModIds) {
    $key = Join-Path $modsKey $id
    if (-not (Test-Path -LiteralPath $key)) { Write-Warning "$id is not installed, skipped"; continue }
    $m = Get-ItemProperty -LiteralPath $key
    $dll = Join-Path $modsDir $m.LibraryFileName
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
    # Sorted so that controlStyles[2] comes before controlStyles[10] and diffs stay small.
    # A flat list of names and values: the same text Windhawk takes in the Advanced tab of a mod.
    $values = [ordered]@{}
    $sk.GetValueNames() | Sort-Object { [regex]::Replace($_, '\d+', { param($x) $x.Value.PadLeft(4, '0') }) } |
        ForEach-Object { $values[$_] = $sk.GetValue($_) }
    Write-Json $values (Join-Path $setDir "$id.json")
}
Write-Json ([ordered]@{ mods = $mods }) (Join-Path $cfg 'windhawk\mods.json')

"Exported $($mods.Count) mods to $cfg"
