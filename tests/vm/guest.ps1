# Runs inside the test machine, with admin rights, in the session of the signed-in user.
$h = 'http://10.0.2.2:8000'
$ProgressPreference = 'SilentlyContinue'
# One release runs at 150% scale, to see the setup window there too.
$scale = 1; if ([Environment]::OSVersion.Version.Build -eq 26200) { $scale = 1.5 }
function Say($t) { Invoke-RestMethod "$h/log" -Method Post -Body ([Text.Encoding]::UTF8.GetBytes(($t | Out-String))) | Out-Null }
function Shot($name) { Invoke-RestMethod "$h/shot/$name" | Out-Null }
Add-Type -Namespace T -Name Keys -MemberDefinition '[DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e); [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);'
function Click($x, $y) { [void][T.Keys]::SetCursorPos($x, $y); foreach ($f in 2, 4) { [T.Keys]::mouse_event($f, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 100 } }
function WinKey([byte]$with = 0) {
    [T.Keys]::keybd_event(0x5B, 0, 0, [UIntPtr]::Zero)
    if ($with) { [T.Keys]::keybd_event($with, 0, 0, [UIntPtr]::Zero); [T.Keys]::keybd_event($with, 0, 2, [UIntPtr]::Zero) }
    [T.Keys]::keybd_event(0x5B, 0, 2, [UIntPtr]::Zero)
}
function MinimizeAll { (New-Object -ComObject Shell.Application).MinimizeAll(); Start-Sleep 2 }
function Look($prefix) {
    MinimizeAll
    Start-Process explorer.exe C:\Windows; Start-Sleep 8; Shot "$prefix-explorer"
    Start-Process explorer.exe; Start-Sleep 6; Shot "$prefix-explorer-home"
    WinKey; Start-Sleep 5; Shot "$prefix-start"; WinKey; Start-Sleep 2
    WinKey 0x41; Start-Sleep 5; Shot "$prefix-quick"; WinKey 0x41; Start-Sleep 2
    WinKey 0x4E; Start-Sleep 5; Shot "$prefix-calendar"
    Click (1600 - 42 * $scale) (900 - 147 * $scale); Start-Sleep 3; Shot "$prefix-calendar-open"   # the arrow that unfolds the month (1600x900)
    WinKey 0x4E; Start-Sleep 2
}
# First sign-in: bring Windows up to date, then continue here after a restart.
if (-not (Test-Path C:\prepared)) {
    New-Item C:\prepared | Out-Null
    Say 'signed in'
    powercfg /change monitor-timeout-ac 0
    if ($scale -ne 1) {
        New-ItemProperty 'HKCU:\Control Panel\Desktop' -Name LogPixels -Value (96 * $scale) -PropertyType DWord -Force | Out-Null
        New-ItemProperty 'HKCU:\Control Panel\Desktop' -Name Win8DpiScaling -Value 1 -PropertyType DWord -Force | Out-Null
    }
    New-Item HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU -Force | New-ItemProperty -Name NoAutoUpdate -Value 1 -PropertyType DWord | Out-Null
    # Without a graphics card Windows draws acrylic as a solid colour; this makes it draw the real thing.
    New-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\Dwm -Name ForceEffectMode -Value 2 -PropertyType DWord -Force | Out-Null
    $a = New-ScheduledTaskAction -Execute powershell.exe -Argument '-NoProfile -ExecutionPolicy Bypass -File C:\guest.ps1'
    Register-ScheduledTask -TaskName guest -Action $a -Trigger (New-ScheduledTaskTrigger -AtLogOn -User tester) -RunLevel Highest -User tester | Out-Null
    try {
        Invoke-WebRequest "$h/file/update.msu" -OutFile C:\update.msu -UseBasicParsing
        dism /online /add-package /packagepath:C:\update.msu /quiet /norestart
        Say "update installed: $LASTEXITCODE (3010 = restart needed)"
        Remove-Item C:\update.msu
    } catch { Say "no update: $_" }
    shutdown /r /t 3
    return
}
try {
    Start-Sleep 45   # let the first sign-in settle
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    Say "BUILD $($cv.CurrentBuild).$($cv.UBR) $($cv.DisplayVersion)"
    $setup = 'C:\Users\Public\LiquidGlassSetup.exe'
    Invoke-WebRequest "$h/file/LiquidGlassSetup.exe" -OutFile $setup -UseBasicParsing
    $log = "$env:TEMP\LiquidGlassWindows-install.log"
    $app = "$env:ProgramFiles\LiquidGlassWindows\LiquidGlass.exe"
    # Presses the main button of the setup window like a person does, waits for the end and closes it.
    function Use-Window($exe, $options, $name) {
        Remove-Item $log -ErrorAction SilentlyContinue
        # A flyout that is still open would take the key press.
        [T.Keys]::keybd_event(0x1B, 0, 0, [UIntPtr]::Zero); [T.Keys]::keybd_event(0x1B, 0, 2, [UIntPtr]::Zero); Start-Sleep 2
        $p = Start-Process $exe -ArgumentList $options -PassThru
        Start-Sleep 5; Shot "$name-window"
        (New-Object -ComObject WScript.Shell).AppActivate($p.Id) | Out-Null; Start-Sleep 1
        [T.Keys]::keybd_event(0x0D, 0, 0, [UIntPtr]::Zero); [T.Keys]::keybd_event(0x0D, 0, 2, [UIntPtr]::Zero)
        for ($i = 0; $i -lt 300 -and -not ((Get-Content $log -ErrorAction SilentlyContinue) -match 'FINISHED|FAILED'); $i++) {
            if ($i -eq 5) { Shot "$name-progress" }
            Start-Sleep 1
        }
        Start-Sleep 4; Shot "$name-done"
        Say (Get-Content $log)
        if (-not ((Get-Content $log -ErrorAction SilentlyContinue) -match 'FINISHED')) { throw "the $name window did not finish" }
        $p.CloseMainWindow() | Out-Null
        if (-not $p.WaitForExit(10000)) { Say "$name window did not close" }
    }
    Shot 'before'
    Use-Window $setup '/lang en /keep-taskbar' 'setup'
    Start-Sleep 5
    Look 'on'
    Start-Process $app '/check /silent' -Wait
    Say (Get-Content "$([Environment]::GetFolderPath('Desktop'))\LiquidGlass-check.txt")
    # The Start menu entry brings the icon back, started without admin rights.
    Get-Process LiquidGlass | Stop-Process -Force; Start-Sleep 2
    explorer.exe "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Liquid Glass.lnk"; Start-Sleep 6
    Say "icon from the Start menu: $(@(Get-Process LiquidGlass -ErrorAction SilentlyContinue).Count) process"
    # The icon must survive a restart of Explorer: show it next to the clock to see that.
    Get-ChildItem 'HKCU:\Control Panel\NotifyIconSettings' -ErrorAction SilentlyContinue |
        Where-Object { (Get-ItemProperty $_.PSPath).ExecutablePath -like '*LiquidGlass.exe' } |
        ForEach-Object { New-ItemProperty $_.PSPath -Name IsPromoted -Value 1 -PropertyType DWord -Force | Out-Null; Say 'icon promoted' }
    Get-Process explorer | Stop-Process -Force; Start-Sleep 15
    Look 'restarted'
    Start-Process $app '/off' -Wait; Say "off: $(& $app /status | Out-String)"
    Get-Process explorer | Stop-Process -Force; Start-Sleep 15
    Look 'off'
    Start-Process $app '/on' -Wait; Say "on: $(& $app /status | Out-String)"
    Use-Window $app '/uninstall /remove-mods' 'remove'
    if (Test-Path (Split-Path $app)) { throw 'the program folder is still there' }
    Shot 'removed'
} catch { Say "GUEST FAILED: $_ $($_.ScriptStackTrace)" }
Say 'GUEST DONE'
