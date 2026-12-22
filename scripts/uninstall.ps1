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

# Deletes a file or a folder. A DLL can stay in use for a few seconds, so it tries
# again, and then says what is left instead of stopping the whole removal.
function Remove-Files([string]$path) {
    for ($i = 0; $i -lt 5 -and (Test-Path -LiteralPath $path); $i++) {
        if ($i) { Start-Sleep -Seconds 2 }
        Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $path) { Write-Host (L "still in use, delete it after a restart: $path" "ещё занято, удалите после перезагрузки: $path") -ForegroundColor Yellow }
}

try {
    $manifest = Get-Content -LiteralPath (Join-Path $Repo 'config\windhawk\mods.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $wh = Get-WindhawkPaths
    $installed = @()
    if ($wh) {
        foreach ($mod in $manifest.mods) {
            $key = Join-Path $wh.ModsKey $mod.id
            if (-not (Test-Path -LiteralPath $key)) { continue }
            New-ItemProperty -LiteralPath $key -Name Disabled -PropertyType DWord -Value 1 -Force | Out-Null
            Update-ModStamp $key
            $installed += $mod.id
            Write-Host (L "switched off $($mod.id)" "выключен $($mod.id)")
        }
    }

    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*LiquidGlass.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Unregister-ScheduledTask -TaskName 'LiquidGlassWindows' -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Liquid Glass.lnk') -Force -ErrorAction SilentlyContinue

    # Unregister the File Explorer glass, let Windhawk unload the mods, then restart
    # the shell: after that no DLL is in use and all of them can be deleted.
    if (Set-ExplorerBlurMica $false) { Write-Host (L 'ExplorerBlurMica switched off' 'ExplorerBlurMica выключен') }
    Start-Sleep -Seconds 2
    Restart-Explorer
    Stop-ShellHosts
    Start-Sleep -Seconds 2

    if ($RemoveMods) {
        foreach ($id in $installed) {
            $key = Join-Path $wh.ModsKey $id
            $lib = (Get-ItemProperty -LiteralPath $key).LibraryFileName
            Remove-Item -LiteralPath $key -Recurse -Force
            if ($lib) { Remove-Files (Join-Path $wh.ModsDir $lib) }
            Remove-Files (Join-Path $wh.SourceDir "$id.wh.cpp")
            Write-Host (L "removed $id" "удалён $id")
        }
        # The list of mods in the Windhawk window (a fresh profile has no "mods" yet).
        if ($installed -and (Test-Path -LiteralPath $wh.Profile)) {
            $p = Get-Content -LiteralPath $wh.Profile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($p -and $p.PSObject.Properties['mods'] -and $p.mods) {
                foreach ($id in $installed) { $p.mods.PSObject.Properties.Remove($id) }
                Write-Utf8NoBom $wh.Profile ($p | ConvertTo-Json -Depth 10 -Compress)
            }
        }
    }

    $dir = (Get-ItemProperty -LiteralPath $script:StateKey -ErrorAction SilentlyContinue).InstallDir
    if ($dir -and (Resolve-Path $Repo).Path.TrimEnd('\') -ne $dir.TrimEnd('\')) { Remove-Files $dir }
    # Last, so that a second run still knows the folder if something above failed.
    if (Test-Path -LiteralPath $script:StateKey) { Remove-Item -LiteralPath $script:StateKey -Recurse -Force }
    Write-Host ''
    Write-Host (L 'Liquid Glass removed.' 'Liquid Glass удалён.') -ForegroundColor Green
} catch {
    Write-Host (L "FAILED: $($_.Exception.Message)" "ОШИБКА: $($_.Exception.Message)") -ForegroundColor Red
    $failed = $true
}
if ($Host.Name -eq 'ConsoleHost' -and -not $NoPause) { Read-Host (L 'Press Enter to close' 'Нажмите Enter, чтобы закрыть') | Out-Null }
if ($failed) { exit 1 }
