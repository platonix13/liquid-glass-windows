# Checks a Liquid Glass installation and writes a text report to the desktop.
# Changes nothing in Windows; it only opens one File Explorer window, because
# ExplorerBlurMica is loaded when such a window opens. The user name and the
# computer name are cut out of the report.
param([switch]$NoPause)
$Repo = Split-Path -Parent $PSScriptRoot

# Admin rights are needed to see what is loaded inside the shell processes.
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($NoPause) { $argList += '-NoPause' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    return
}
. (Join-Path $Repo 'scripts\common.ps1')

$report = New-Object Collections.Generic.List[string]
function Hide-Names([string]$s) {
    # The profile folder can be named differently from the account.
    foreach ($n in @((Split-Path -Leaf $env:USERPROFILE), $env:USERNAME, $env:COMPUTERNAME) | Where-Object { $_ }) {
        $s = $s -replace ('(?<![\w-])' + [regex]::Escape($n) + '(?![\w-])'), '***'
    }
    return $s
}
function Line([string]$status, [string]$text) {
    $t = Hide-Names ('{0,-6} {1}' -f $status, $text)
    $report.Add($t)
    $color = switch ($status) { 'OK' { 'Green' } 'FAIL' { 'Red' } 'WARN' { 'Yellow' } default { 'Gray' } }
    Write-Host $t -ForegroundColor $color
}
function Test-Line([bool]$good, [string]$text, [string]$bad = 'FAIL') { if ($good) { Line 'OK' $text } else { Line $bad $text } }
function Section([string]$name, [scriptblock]$body) {
    $report.Add(''); $report.Add("== $name"); Write-Host "`n== $name" -ForegroundColor Cyan
    try { & $body } catch { Line 'FAIL' "$name`: $($_.Exception.Message)" }
}
function Get-Value([string]$path, [string]$name) { (Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue).$name }

# File names of the modules loaded in every running process with this name.
function Get-LoadedModules([string]$process) {
    @(Get-Process $process -ErrorAction SilentlyContinue | ForEach-Object { $_.Modules } | ForEach-Object { $_.ModuleName })
}

Section 'Windows' {
    $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    Line 'INFO' "build $($cv.CurrentBuild).$($cv.UBR), $($cv.DisplayVersion), $($cv.EditionID), language $((Get-UICulture).Name)"
    $arch = Get-Value 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' 'PROCESSOR_ARCHITECTURE'
    Test-Line ($arch -eq 'AMD64') "processor architecture: $arch (the mods are x64 only)"
    Line 'INFO' "scale: $(Get-Value 'HKCU:\Control Panel\Desktop\WindowMetrics' 'AppliedDPI') dpi (96 = 100%)"
    Get-CimInstance Win32_VideoController | Where-Object CurrentHorizontalResolution |
        ForEach-Object { Line 'INFO' "screen: $($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution)" }
    $signedIn = (Get-CimInstance Win32_ComputerSystem).UserName
    if ($signedIn) { Test-Line ($signedIn -eq "$env:USERDOMAIN\$env:USERNAME") 'running as the signed-in user (otherwise the look goes to another account)' }
    Line 'INFO' "last start of Windows: $((Get-CimInstance Win32_OperatingSystem).LastBootUpTime)"
}

Section 'Things that can block the glass' {
    $sac = Get-Value 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' 'VerifiedAndReputablePolicyState'
    $sacName = switch ($sac) { 0 { 'off' } 1 { 'ON' } 2 { 'evaluation' } default { 'not present' } }
    Test-Line ($sac -ne 1) "Smart App Control: $sacName (when on, it can block unsigned DLLs)" 'WARN'
    $blocked = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-CodeIntegrity/Operational'; Id = 3033, 3077 } -MaxEvents 500 -ErrorAction SilentlyContinue |
        Where-Object { $_.Message -match 'Windhawk|ExplorerBlurMica' })
    Test-Line ($blocked.Count -eq 0) "DLLs blocked by Windows: $($blocked.Count)"
    $blocked | Select-Object -First 5 | ForEach-Object { Line 'INFO' "$($_.TimeCreated) $($_.Message -replace '\s+', ' ')" }

    Add-Type -Namespace LiquidGlassCheck -Name Power -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct Status { public byte AcLine, BatteryFlag, BatteryPercent, SaverOn; public int LifeTime, FullLifeTime; }
[DllImport("kernel32.dll")] public static extern bool GetSystemPowerStatus(out Status s);
'@
    $ps = New-Object LiquidGlassCheck.Power+Status
    [void][LiquidGlassCheck.Power]::GetSystemPowerStatus([ref]$ps)
    Test-Line ($ps.SaverOn -eq 0) "energy saver: $(if ($ps.SaverOn) { 'ON' } else { 'off' }), on mains: $(if ($ps.AcLine -eq 1) { 'yes' } else { 'no' }) (energy saver can switch transparency off)" 'WARN'
    $others = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(TranslucentTB|StartAllBack|Start11|ExplorerPatcher|MicaForEveryone|RoundedTB|YASB|SmartTaskbar)' } |
        ForEach-Object { $_.ProcessName } | Sort-Object -Unique)
    if (Test-Path -LiteralPath "$env:ProgramFiles\ExplorerPatcher") { $others += 'ExplorerPatcher (folder found)' }
    if (Get-AppxPackage *TranslucentTB* -ErrorAction SilentlyContinue) { $others += 'TranslucentTB (installed)' }
    Test-Line ($others.Count -eq 0) "other taskbar and shell tweakers: $(if ($others) { $others -join ', ' } else { 'none' })" 'WARN'
}

Section 'Windows settings' {
    $pers = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    Test-Line ((Get-Value $pers 'EnableTransparency') -eq 1) 'transparency effects on'
    Test-Line ((Get-Value $pers 'SystemUsesLightTheme') -eq 0) 'dark Windows theme'
    Test-Line ((Get-Value $pers 'AppsUseLightTheme') -eq 0) 'dark app theme'
    $al = Get-Value 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAl'
    Test-Line ($al -ne 0) 'taskbar centred'
    $b = Get-Value 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3' 'Settings'
    if ($b) { Line 'INFO' "taskbar auto-hide: $(if ($b[8] -band 1) { 'on' } else { 'off' })" }
}

Section 'Windhawk and mods' {
    $wh = Get-WindhawkPaths
    if (-not $wh) { Line 'FAIL' 'Windhawk is not installed'; return }
    Line 'OK' "Windhawk $((Get-Item -LiteralPath $wh.Exe).VersionInfo.ProductVersion): $($wh.InstallDir)"
    $svc = Get-Service Windhawk -ErrorAction SilentlyContinue
    Test-Line ($svc -and $svc.Status -eq 'Running') "Windhawk service: $(if ($svc) { $svc.Status } else { 'missing' })"
    $manifest = Get-Content -LiteralPath (Join-Path $Repo 'config\windhawk\mods.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($mod in $manifest.mods) {
        $key = Join-Path $wh.ModsKey $mod.id
        if (-not (Test-Path -LiteralPath $key)) { Line 'FAIL' "$($mod.id): not installed"; continue }
        $k = Get-ItemProperty -LiteralPath $key
        $lib = Join-Path $wh.ModsDir ([string]$k.LibraryFileName)
        $same = $k.LibraryFileName -and (Test-Path -LiteralPath $lib) -and (Get-FileHash -LiteralPath $lib -Algorithm SHA256).Hash -eq $mod.sha256
        Test-Line ($k.Disabled -eq 0) "$($mod.id) $($k.Version): switched on"
        Test-Line ([bool]$same) "$($mod.id): DLL file is in place and matches"
        foreach ($exe in $mod.include -split '\|') {
            $name = $exe -replace '\.exe$', ''
            # Not every build has every process (SearchApp, ShellHost), and some start only when opened.
            if (-not (Get-Process $name -ErrorAction SilentlyContinue)) { Line 'INFO' "$($mod.id): $name is not running"; continue }
            Test-Line ((Get-LoadedModules $name) -contains $k.LibraryFileName) "$($mod.id): loaded in $name"
        }
    }
}

Section 'Glass File Explorer' {
    $dll = Get-ExplorerBlurMicaDll
    if (-not $dll) { Line 'FAIL' 'ExplorerBlurMica is not installed'; return }
    $apps = Get-Content -LiteralPath (Join-Path $Repo 'config\apps.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Test-Line ((Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash -eq $apps.explorerBlurMica.dllSha256) 'ExplorerBlurMica.dll is in place and matches'
    Test-Line (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $dll) 'config.ini')) 'config.ini is next to it'
    $clsid = '{887D3A6A-502E-4AF5-9CE6-D515E12AFE89}'
    $server = Get-Value "HKLM:\SOFTWARE\Classes\CLSID\$clsid\InprocServer32" '(default)'
    Test-Line ($server -eq $dll) "registered in Windows: $(if ($server) { $server } else { 'no' })"
    Test-Line (Test-Path -LiteralPath "HKLM:\SOFTWARE\Classes\Drive\shellex\FolderExtensions\$clsid") 'registered as a folder extension'
    Start-Process "$env:WINDIR\explorer.exe" -ArgumentList $env:WINDIR
    Start-Sleep -Seconds 5
    Test-Line ((Get-LoadedModules 'explorer') -contains 'ExplorerBlurMica.dll') 'loaded in explorer'
}

Section 'Tray icon' {
    $task = Get-ScheduledTask -TaskName 'LiquidGlassWindows' -ErrorAction SilentlyContinue
    Test-Line ([bool]$task) "scheduled task: $(if ($task) { $task.State } else { 'missing' })"
    $icon = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*LiquidGlass.ps1*' })
    Test-Line ($icon.Count -gt 0) 'icon process is running'
}

Section 'End of the installer log' {
    $log = Join-Path $env:TEMP 'LiquidGlassWindows-install.log'
    if (-not (Test-Path -LiteralPath $log)) { Line 'INFO' 'no log'; return }
    Get-Content -LiteralPath $log -Tail 50 | ForEach-Object { $report.Add((Hide-Names $_)) }
}

$out = Join-Path ([Environment]::GetFolderPath('Desktop')) 'LiquidGlass-check.txt'
[IO.File]::WriteAllLines($out, $report, (New-Object Text.UTF8Encoding $true))
$bad = @($report | Where-Object { $_ -match '^(FAIL|WARN) ' }).Count
Write-Host ''
Write-Host (L "Problems found: $bad. Report: $out" "Найдено проблем: $bad. Отчёт: $out") -ForegroundColor Cyan
if ($Host.Name -eq 'ConsoleHost' -and -not $NoPause) { Start-Process notepad.exe "`"$out`""; Read-Host (L 'Press Enter to close' 'Нажмите Enter, чтобы закрыть') | Out-Null }
