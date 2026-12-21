# Removes Liquid Glass: switches the mods off (or deletes them with -RemoveMods),
# removes the tray icon, its task and the Start menu entry.
# Windhawk itself stays installed; remove it in Settings > Apps if you do not need it.
param([switch]$RemoveMods, [switch]$NoPause)
$ErrorActionPreference = 'Stop'
$Repo = Split-Path -Parent $PSScriptRoot

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($RemoveMods) { $argList += '-RemoveMods' }
    if ($NoPause) { $argList += '-NoPause' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    return
}
. (Join-Path $Repo 'scripts\common.ps1')

try {
    $manifest = Get-Content -LiteralPath (Join-Path $Repo 'config\windhawk\mods.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $wh = Get-WindhawkPaths
    if ($wh) {
        foreach ($mod in $manifest.mods) {
            $key = Join-Path $wh.ModsKey $mod.id
            if (-not (Test-Path -LiteralPath $key)) { continue }
            New-ItemProperty -LiteralPath $key -Name Disabled -PropertyType DWord -Value 1 -Force | Out-Null
            Update-ModStamp $key
            if ($RemoveMods) {
                $lib = (Get-ItemProperty -LiteralPath $key).LibraryFileName
                Start-Sleep -Seconds 2   # let Windhawk unload it first
                Remove-Item -LiteralPath $key -Recurse -Force
                if ($lib) { Remove-Item -LiteralPath (Join-Path $wh.ModsDir $lib) -Force -ErrorAction SilentlyContinue }
                Remove-Item -LiteralPath (Join-Path $wh.SourceDir "$($mod.id).wh.cpp") -Force -ErrorAction SilentlyContinue
                if (Test-Path -LiteralPath $wh.Profile) {
                    $p = Get-Content -LiteralPath $wh.Profile -Raw | ConvertFrom-Json
                    if ($p.mods.PSObject.Properties[$mod.id]) { $p.mods.PSObject.Properties.Remove($mod.id); Write-Utf8NoBom $wh.Profile ($p | ConvertTo-Json -Depth 10 -Compress) }
                }
                Write-Host (L "removed $($mod.id)" "удалён $($mod.id)")
            } else { Write-Host (L "switched off $($mod.id)" "выключен $($mod.id)") }
        }
    }

    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*LiquidGlass.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Unregister-ScheduledTask -TaskName 'LiquidGlassWindows' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Liquid Glass.lnk') -Force -ErrorAction SilentlyContinue
    # Glass File Explorer: unregister, then restart Explorer so the DLL is free to delete.
    if (Set-ExplorerBlurMica $false) { Restart-Explorer; Start-Sleep -Seconds 2; Write-Host (L 'ExplorerBlurMica switched off' 'ExplorerBlurMica выключен') }
    $dir = $null
    if (Test-Path -LiteralPath $script:StateKey) { $dir = (Get-ItemProperty -LiteralPath $script:StateKey).InstallDir; Remove-Item -LiteralPath $script:StateKey -Recurse -Force }
    if ($dir -and (Test-Path -LiteralPath $dir) -and (Resolve-Path $Repo).Path.TrimEnd('\') -ne $dir.TrimEnd('\')) {
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
    Write-Host ''
    Write-Host (L 'Liquid Glass removed.' 'Liquid Glass удалён.') -ForegroundColor Green
} catch {
    Write-Host (L "FAILED: $($_.Exception.Message)" "ОШИБКА: $($_.Exception.Message)") -ForegroundColor Red
    $failed = $true
}
if ($Host.Name -eq 'ConsoleHost' -and -not $NoPause) { Read-Host (L 'Press Enter to close' 'Нажмите Enter, чтобы закрыть') | Out-Null }
if ($failed) { exit 1 }
