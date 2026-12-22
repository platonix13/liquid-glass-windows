# Runs inside the test machine, with admin rights, in the session of the signed-in user.
$h = 'http://10.0.2.2:8000'
$ProgressPreference = 'SilentlyContinue'
function Say($t) { Invoke-RestMethod "$h/log" -Method Post -Body ([Text.Encoding]::UTF8.GetBytes(($t | Out-String))) | Out-Null }
function Shot($name) { Invoke-RestMethod "$h/shot/$name" | Out-Null }
Add-Type -Namespace T -Name Keys -MemberDefinition '[DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);'
function WinKey([byte]$with = 0) {
    [T.Keys]::keybd_event(0x5B, 0, 0, [UIntPtr]::Zero)
    if ($with) { [T.Keys]::keybd_event($with, 0, 0, [UIntPtr]::Zero); [T.Keys]::keybd_event($with, 0, 2, [UIntPtr]::Zero) }
    [T.Keys]::keybd_event(0x5B, 0, 2, [UIntPtr]::Zero)
}
function MinimizeAll { (New-Object -ComObject Shell.Application).MinimizeAll(); Start-Sleep 2 }
function Look($prefix) {
    MinimizeAll
    Start-Process explorer.exe C:\Windows; Start-Sleep 8; Shot "$prefix-explorer"
    WinKey; Start-Sleep 5; Shot "$prefix-start"; WinKey; Start-Sleep 2
    WinKey 0x41; Start-Sleep 5; Shot "$prefix-quick"; WinKey 0x41; Start-Sleep 2
    WinKey 0x4E; Start-Sleep 5; Shot "$prefix-calendar"; WinKey 0x4E; Start-Sleep 2
}
# First sign-in: bring Windows up to date, then continue here after a restart.
if (-not (Test-Path C:\prepared)) {
    New-Item C:\prepared | Out-Null
    powercfg /change monitor-timeout-ac 0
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
    Invoke-WebRequest "$h/file/repo.zip" -OutFile C:\repo.zip -UseBasicParsing
    Expand-Archive C:\repo.zip C:\repo -Force
    Set-Location C:\repo
    Shot 'before'
    Say (cmd /c "install.cmd -NoPause -Lang en -KeepTaskbar 2>&1")
    Start-Sleep 5
    $wh = 'HKLM:\SOFTWARE\Windhawk\Engine\Mods'
    $fes = "$wh\windows-11-file-explorer-styler"; $tb = "$wh\windows-11-taskbar-styler"
    $dll = "$env:ProgramFiles\LiquidGlassWindows\ExplorerBlurMica\ExplorerBlurMica.dll"
    $script:stamp = 1
    function Variant($name, $fesOn, $effect, $ebm, $handling) {
        Set-ItemProperty $fes Disabled ([int](-not $fesOn)); Set-ItemProperty "$fes\Settings" backgroundTranslucentEffect $effect
        Set-ItemProperty "$tb\Settings" xamlDiagnosticsHandling $handling
        foreach ($k in $fes, $tb) { $script:stamp++; Set-ItemProperty $k SettingsChangeTime $script:stamp }
        if ($ebm) { regsvr32 /s $dll } else { regsvr32 /s /u $dll }
        Start-Sleep 2; Get-Process explorer | Stop-Process -Force; Start-Sleep 15; MinimizeAll
        Start-Process explorer.exe C:\Windows; Start-Sleep 8; Shot "$name-folder"
        Start-Process explorer.exe; Start-Sleep 8; Shot "$name-home"
        Get-Process explorer | ForEach-Object { $_.Modules } | Where-Object ModuleName -match 'styler|BlurMica' | ForEach-Object { Say "$name $($_.ModuleName)" }
    }
    Variant 'A-both' $true 'default' $true 'block'
    Variant 'B-styler' $true '' $false 'block'
    Variant 'C-allow' $false 'default' $true 'allow'
    Variant 'D-before' $false 'default' $true 'block'
} catch { Say "GUEST FAILED: $_ $($_.ScriptStackTrace)" }
Say 'GUEST DONE'
