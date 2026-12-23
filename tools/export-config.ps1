# Saves the current look of this PC into the repository's config folder:
#   config\windhawk\mods.json            - which Windhawk mods, versions, checksums
#   config\windhawk\settings\<id>.json   - every setting of each mod
# and manual\LiquidGlass.reg, the same settings for people who install the mods in Windhawk themselves.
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
$text = @'
Windows Registry Editor Version 5.00

; Liquid Glass for Windows 11: settings for five Windhawk mods and the dark theme.
; https://github.com/platonix13/liquid-glass-windows
; Install the mods in Windhawk first, then open this file. It has no programs or
; commands in it, only settings.

; Dark theme, transparency, centred taskbar
[HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize]
"AppsUseLightTheme"=dword:00000000
"SystemUsesLightTheme"=dword:00000000
"EnableTransparency"=dword:00000001

[HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced]
"TaskbarAl"=dword:00000001

'@ -replace "`r", ''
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

    # The line with "-" removes the default settings of the mod first.
    $root = "HKEY_LOCAL_MACHINE\SOFTWARE\Windhawk\Engine\Mods\$id"
    $text += "`n; $id`n[-$root\Settings]`n`n[$root\Settings]`n"
    foreach ($n in $values.Keys) {
        $v = $values[$n]
        $v = if ($v -is [int]) { 'dword:{0:x8}' -f $v } else { '"' + $v.Replace('\', '\\').Replace('"', '\"') + '"' }
        $text += "`"$n`"=$v`n"
    }
    # Tells the running Windhawk to read the settings again.
    $text += "`n[$root]`n`"SettingsChangeTime`"=dword:00000001`n"
}
Write-Json ([ordered]@{ mods = $mods }) (Join-Path $cfg 'windhawk\mods.json')
[IO.File]::WriteAllText((Join-Path $RepoRoot 'manual\LiquidGlass.reg'), $text.Replace("`n", "`r`n"), [Text.Encoding]::ASCII)

"Exported $($mods.Count) mods to $cfg"
