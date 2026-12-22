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
}
try {
    powercfg /change monitor-timeout-ac 0
    Start-Sleep 45   # let the first sign-in settle
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    Say "BUILD $($cv.CurrentBuild).$($cv.UBR) $($cv.DisplayVersion)"
    Invoke-WebRequest "$h/file/repo.zip" -OutFile C:\repo.zip -UseBasicParsing
    Expand-Archive C:\repo.zip C:\repo -Force
    Set-Location C:\repo
    Shot 'before'
    Say (cmd /c "install.cmd -NoPause -Lang en -KeepTaskbar 2>&1")
    Start-Sleep 5
    Look 'on'
    Say (cmd /c "check.cmd -NoPause 2>&1")
    # The icon must survive a restart of Explorer.
    Get-Process explorer | Stop-Process -Force; Start-Sleep 15
    Look 'restarted'
    $app = "$env:ProgramFiles\LiquidGlassWindows\app\LiquidGlass.ps1"
    Say "off: $(powershell -NoProfile -ExecutionPolicy Bypass -File $app -Action off)"
    Get-Process explorer | Stop-Process -Force; Start-Sleep 15
    Look 'off'
    Say "on: $(powershell -NoProfile -ExecutionPolicy Bypass -File $app -Action on)"
    Say (cmd /c "uninstall.cmd -RemoveMods -NoPause 2>&1")
    Shot 'removed'
} catch { Say "GUEST FAILED: $_ $($_.ScriptStackTrace)" }
Say 'GUEST DONE'
