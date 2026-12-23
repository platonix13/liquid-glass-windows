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

# ExplorerBlurMica made File Explorer glass in earlier versions; now it is only removed.
# It lives in <InstallDir>\ExplorerBlurMica.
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

# A click in a console window starts text selection (QuickEdit), and that pauses the
# script until Esc or Enter. Switches it off or on; does nothing without a console.
function Set-QuickEdit([bool]$on) {
    try {
        if (-not ('LiquidGlass.Con' -as [type])) {
            Add-Type -Namespace LiquidGlass -Name Con -MemberDefinition @'
[DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int n);
[DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr h, out uint m);
[DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr h, uint m);
public static uint Mode() { uint m; return GetConsoleMode(GetStdHandle(-10), out m) ? m : 0; }
public static void QuickEdit(bool on) { uint m = Mode(); if (m != 0) SetConsoleMode(GetStdHandle(-10), (on ? m | 0x40 : m & ~0x40u) | 0x80); }
'@
        }
        [LiquidGlass.Con]::QuickEdit($on)
    } catch { }
}

# The title of the window says whether the script still works or is done.
function Set-Title([string]$text) { try { $Host.UI.RawUI.WindowTitle = "Liquid Glass: $text" } catch { } }

# Restarts the Windhawk service, but never waits for it longer than half a minute.
function Restart-WindhawkService {
    $svc = Get-Service Windhawk -ErrorAction SilentlyContinue
    if (-not $svc) { return }
    try {
        if ($svc.Status -ne 'Stopped') { $svc.Stop(); $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(15)) }
        $svc.Start(); $svc.WaitForStatus('Running', [TimeSpan]::FromSeconds(15))
    } catch { }
}

# Can this mod work on this Windows? On 21H2 (build 22000) the taskbar mods can hide the
# app buttons, and File Explorer does not get any glass.
function Test-ModSupported($mod) { -not $mod.minBuild -or [Environment]::OSVersion.Version.Build -ge $mod.minBuild }

# Is any copy of ExplorerBlurMica registered in Windows?
function Test-ExplorerBlurMica { Test-Path -LiteralPath 'Registry::HKEY_CLASSES_ROOT\CLSID\{887D3A6A-502E-4AF5-9CE6-D515E12AFE89}' }

# Deletes a file or a folder. A DLL can stay in use for a few seconds, so it tries
# again, and then says what is left instead of stopping.
function Remove-Files([string]$path) {
    for ($i = 0; $i -lt 5 -and (Test-Path -LiteralPath $path); $i++) {
        if ($i) { Start-Sleep -Seconds 2 }
        Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $path) { Write-Host (L "still in use, delete it after a restart: $path" "ещё занято, удалите после перезагрузки: $path") -ForegroundColor Yellow }
}

# Restarts Explorer (Windows starts it again by itself; started here only if it did not).
function Restart-Explorer {
    $old = @(Get-Process explorer -ErrorAction SilentlyContinue)
    $old | Stop-Process -Force -ErrorAction SilentlyContinue
    # Wait for the old ones to go, or they would be taken for the new Explorer below.
    if ($old) { $old | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue }
    for ($i = 0; $i -lt 40 -and -not (Get-Process explorer -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 250 }
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process "$env:WINDIR\explorer.exe" }
}

# Closes the Start menu, search and flyout hosts; Windows starts them again when needed.
function Stop-ShellHosts {
    foreach ($n in 'StartMenuExperienceHost', 'ShellExperienceHost', 'SearchHost', 'ShellHost') {
        Get-Process $n -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
}

# File names of the modules loaded in the processes with this name (needs admin rights).
function Get-LoadedModules([string]$process) {
    @(Get-Process $process -ErrorAction SilentlyContinue | ForEach-Object { try { $_.Modules } catch { } } | ForEach-Object { $_.ModuleName })
}

# Waits until Explorer has loaded all these DLLs. Returns the ones still missing.
function Wait-ExplorerModules([string[]]$dlls, [int]$seconds = 20) {
    $until = (Get-Date).AddSeconds($seconds)
    do {
        $loaded = Get-LoadedModules 'explorer'
        $missing = @($dlls | Where-Object { $loaded -notcontains $_ })
        if (-not $missing) { return }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $until)
    return $missing
}

# Smart App Control: 0 off, 1 on, 2 evaluation, nothing when Windows does not have it.
function Get-SmartAppControlState {
    (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -ErrorAction SilentlyContinue).VerifiedAndReputablePolicyState
}

# Energy saver switches the transparency effects of Windows off.
function Test-EnergySaver {
    if (-not ('LiquidGlass.Power' -as [type])) {
        Add-Type -Namespace LiquidGlass -Name Power -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct Status { public byte AcLine, BatteryFlag, BatteryPercent, SaverOn; public int LifeTime, FullLifeTime; }
[DllImport("kernel32.dll")] static extern bool GetSystemPowerStatus(out Status s);
public static bool SaverOn() { Status s; return GetSystemPowerStatus(out s) && s.SaverOn == 1; }
'@
    }
    return [LiquidGlass.Power]::SaverOn()
}
