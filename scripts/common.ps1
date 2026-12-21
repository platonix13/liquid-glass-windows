# Shared helpers, dot-sourced by the installer, the exporter and the tray toggle.
# PowerShell 5.1 compatible, ASCII only.

$script:UninstallRoots = @(
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
)

function Get-AppInstallDir([string]$name) {
    foreach ($r in $script:UninstallRoots) {
        $k = Join-Path $r $name
        if (Test-Path -LiteralPath $k) {
            $p = (Get-ItemProperty -LiteralPath $k).InstallLocation
            if ($p) { return $p.Trim('"') }
        }
    }
    return $null
}

# Windhawk paths come from windhawk.ini next to windhawk.exe.
function Get-WindhawkPaths {
    $dir = Get-AppInstallDir 'Windhawk'
    if (-not $dir -or -not (Test-Path -LiteralPath (Join-Path $dir 'windhawk.exe'))) { return $null }
    $ini = Get-Content -LiteralPath (Join-Path $dir 'windhawk.ini') -Raw
    $data = '%ProgramData%\Windhawk'; $reg = 'HKLM\SOFTWARE\Windhawk'; $compiler = 'Compiler'
    if ($ini -match '(?m)^AppDataPath=(.+?)\s*$') { $data = $Matches[1] }
    if ($ini -match '(?m)^RegistryKey=(.+?)\s*$') { $reg = $Matches[1] }
    if ($ini -match '(?m)^CompilerPath=(.+?)\s*$') { $compiler = $Matches[1] }
    $data = [Environment]::ExpandEnvironmentVariables($data)
    if (-not [IO.Path]::IsPathRooted($data)) { $data = Join-Path $dir $data }
    if (-not [IO.Path]::IsPathRooted($compiler)) { $compiler = Join-Path $dir $compiler }
    [pscustomobject]@{
        InstallDir = $dir
        Exe        = Join-Path $dir 'windhawk.exe'
        DataDir    = $data
        ModsDir    = Join-Path $data 'Engine\Mods\64'
        SourceDir  = Join-Path $data 'ModsSource'
        Profile    = Join-Path $data 'userprofile.json'
        Compiler   = $compiler
        ModsKey    = ($reg -replace '^HKLM\\', 'HKLM:\') + '\Engine\Mods'
    }
}

# Tells running Windhawk engines that a mod's configuration changed.
function Update-ModStamp([string]$modKey) {
    New-ItemProperty -LiteralPath $modKey -Name SettingsChangeTime -PropertyType DWord -Force `
        -Value ([int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) | Out-Null
}

function Write-Utf8NoBom([string]$path, [string]$text) {
    [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding $false))
}

# Machine-wide state of the toggle (HKLM, so only elevated code can change it).
$script:StateKey = 'HKLM:\SOFTWARE\LiquidGlassWindows'

# Language of messages and menus: Russian on a Russian Windows, English
# otherwise. "install.cmd -Lang en|ru" overrides it and the choice is kept.
$script:UiLang = 'en'
if ((Get-UICulture).TwoLetterISOLanguageName -eq 'ru') { $script:UiLang = 'ru' }
$saved = (Get-ItemProperty -LiteralPath $script:StateKey -ErrorAction SilentlyContinue).Lang
if ($saved -in @('en', 'ru')) { $script:UiLang = $saved }
Remove-Variable saved

function L([string]$en, [string]$ru) { if ($script:UiLang -eq 'ru') { $ru } else { $en } }

# ExplorerBlurMica (glass File Explorer windows) lives in <InstallDir>\ExplorerBlurMica.
function Get-ExplorerBlurMicaDll {
    $dir = (Get-ItemProperty -LiteralPath $script:StateKey -ErrorAction SilentlyContinue).InstallDir
    if (-not $dir) { return $null }
    $dll = Join-Path $dir 'ExplorerBlurMica\ExplorerBlurMica.dll'
    if (Test-Path -LiteralPath $dll) { $dll } else { $null }
}

# Registers (on) or unregisters (off) ExplorerBlurMica. Explorer picks the change up
# when it starts again. Returns $false when it is not installed.
function Set-ExplorerBlurMica([bool]$on, [string]$dll = (Get-ExplorerBlurMicaDll)) {
    if (-not $dll) { return $false }
    $a = @('/s', "`"$dll`""); if (-not $on) { $a = @('/u') + $a }
    $p = Start-Process -FilePath "$env:WINDIR\System32\regsvr32.exe" -ArgumentList $a -Wait -PassThru -WindowStyle Hidden
    if ($p.ExitCode -ne 0) { throw "regsvr32 $($a -join ' ') -> $($p.ExitCode)" }
    return $true
}

# Restarts Explorer (Windows starts it again by itself; started here only if it did not).
function Restart-Explorer {
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
    for ($i = 0; $i -lt 20 -and -not (Get-Process explorer -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 250 }
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process "$env:WINDIR\explorer.exe" }
}
