# Liquid Glass for Windows 11 - installer.
# Installs Windhawk (when missing), the five Windhawk mods with their settings,
# the dark look, and the tray icon that switches the mods on and off.
# Safe to run again: it only brings things back to the state stored in the
# config folder.
#
#   install.cmd                  - normal way (asks for admin rights)
#   install.ps1 -KeepTaskbar     - do not switch on taskbar auto-hide
#   install.ps1 -Lang en|ru      - language of messages and of the tray menu
#                                  (default: the language of Windows)
param(
    [switch]$KeepTaskbar,
    [switch]$NoPause,
    [ValidateSet('', 'en', 'ru')][string]$Lang = '',
    [string]$InstallDir = (Join-Path $env:ProgramFiles 'LiquidGlassWindows')
)
$ErrorActionPreference = 'Stop'
$Repo = Split-Path -Parent $PSScriptRoot

# --- admin rights ----------------------------------------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($KeepTaskbar) { $argList += '-KeepTaskbar' }
    if ($NoPause) { $argList += '-NoPause' }
    if ($Lang) { $argList += @('-Lang', $Lang) }
    if ($PSBoundParameters.ContainsKey('InstallDir')) { $argList += @('-InstallDir', "`"$InstallDir`"") }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    return
}

. (Join-Path $Repo 'scripts\common.ps1')
# Without -Lang the installer follows the language of Windows (and forgets an old choice).
if ($Lang) { $script:UiLang = $Lang }
elseif ((Get-UICulture).TwoLetterISOLanguageName -eq 'ru') { $script:UiLang = 'ru' } else { $script:UiLang = 'en' }
Set-QuickEdit $false
Set-Title (L 'installing, please wait...' 'идёт установка, подождите...')
$log = Join-Path $env:TEMP 'LiquidGlassWindows-install.log'
Start-Transcript -LiteralPath $log -Force | Out-Null
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'
$dl = Join-Path $env:TEMP 'LiquidGlassWindows-download'
New-Item -ItemType Directory -Force -Path $dl | Out-Null

function Step([string]$text) { Write-Host ''; Write-Host "==> $text" -ForegroundColor Cyan }
function Ok([string]$text) { Write-Host "    $text" -ForegroundColor Green }

# Downloads a file. A server can fail for a moment: three attempts before giving up.
function Get-File([string]$url, [string]$out) {
    for ($i = 1; ; $i++) {
        try { Invoke-WebRequest -Uri $url -OutFile $out -UseBasicParsing; return }
        catch {
            if ($i -ge 3) { throw (L "Could not download $url. $($_.Exception.Message)" "Не удалось скачать $url. $($_.Exception.Message)") }
            Warn (L 'the download failed, trying again...' 'не удалось скачать, пробую ещё раз...')
            Start-Sleep -Seconds (5 * $i)
        }
    }
}

# Downloads a file and refuses it unless its SHA-256 matches.
function Get-Verified([string]$url, [string]$sha256, [string]$name) {
    $out = Join-Path $dl $name
    if (-not ((Test-Path -LiteralPath $out) -and (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash -eq $sha256)) {
        Get-File $url $out
    }
    $got = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash
    if ($sha256 -and $got -ne $sha256) { Remove-Item -LiteralPath $out -Force; throw (L "Checksum mismatch for $url" "Контрольная сумма не совпала: $url") }
    return $out
}

function Start-Unelevated([string]$exe) { Start-Process -FilePath "$env:WINDIR\explorer.exe" -ArgumentList "`"$exe`"" }

function Warn([string]$text) { Write-Host "    $text" -ForegroundColor Yellow }

$apps = Get-Content -LiteralPath (Join-Path $Repo 'config\apps.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$manifest = Get-Content -LiteralPath (Join-Path $Repo 'config\windhawk\mods.json') -Raw -Encoding UTF8 | ConvertFrom-Json

try {
    # With another account's password in the admin prompt, the theme, the taskbar
    # settings and the tray icon would go to that account.
    $signedIn = (Get-CimInstance Win32_ComputerSystem).UserName
    if ($signedIn -and $signedIn -ne "$env:USERDOMAIN\$env:USERNAME") {
        Warn (L 'Running under another account: the theme and the tray icon will be set up for it, not for the signed-in user.' 'Установка идёт от другой учётной записи: тема и значок в трее настроятся для неё, а не для вошедшего пользователя.')
    }

    # --- Windhawk ------------------------------------------------------------
    Step 'Windhawk'
    $wh = Get-WindhawkPaths
    if (-not $wh) {
        $setup = Get-Verified $apps.windhawk.url $apps.windhawk.sha256 'windhawk_setup.exe'
        Write-Host (L "    installing Windhawk $($apps.windhawk.version)..." "    установка Windhawk $($apps.windhawk.version)...")
        $p = Start-Process -FilePath $setup -ArgumentList '/S', '/STANDARD' -Wait -PassThru
        for ($i = 0; $i -lt 60 -and -not ($wh = Get-WindhawkPaths); $i++) { Start-Sleep -Seconds 1 }
        if (-not $wh) { throw (L "Windhawk setup finished with code $($p.ExitCode) but Windhawk was not found." "Установщик Windhawk завершился с кодом $($p.ExitCode), но Windhawk не найден.") }
        Ok (L 'installed' 'установлен')
    } else { Ok (L "already installed: $($wh.InstallDir)" "уже установлен: $($wh.InstallDir)") }
    $svc = Get-Service Windhawk -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') { Start-Service Windhawk }

    # --- Windhawk mods -------------------------------------------------------
    Step (L 'Windhawk mods' 'Моды Windhawk')
    New-Item -ItemType Directory -Force -Path $wh.ModsDir, $wh.SourceDir | Out-Null
    if (-not (Test-Path -LiteralPath $wh.ModsKey)) { New-Item -Path $wh.ModsKey -Force | Out-Null }
    # Runtime libraries the precompiled mods link against; Windhawk copies them
    # from its compiler folder when it installs a mod itself.
    $bin = Join-Path $wh.Compiler 'x86_64-w64-mingw32\bin'
    foreach ($pair in @(@('libc++.dll', 'libc++.whl'), @('libunwind.dll', 'libunwind.whl'), @('windhawk-mod-shim.dll', 'windhawk-mod-shim.dll'))) {
        $dst = Join-Path $wh.ModsDir $pair[1]
        $src = Join-Path $bin $pair[0]
        if (-not (Test-Path -LiteralPath $dst) -and (Test-Path -LiteralPath $src)) { Copy-Item -LiteralPath $src -Destination $dst }
    }
    $profileObj = $null
    if (Test-Path -LiteralPath $wh.Profile) { $profileObj = Get-Content -LiteralPath $wh.Profile -Raw -Encoding UTF8 | ConvertFrom-Json }

    $explorerLibs = @()
    foreach ($mod in $manifest.mods) {
        $id = $mod.id; $key = Join-Path $wh.ModsKey $id
        if (-not (Test-ModSupported $mod)) {
            if (Test-Path -LiteralPath $key) { New-ItemProperty -LiteralPath $key -Name Disabled -PropertyType DWord -Value 1 -Force | Out-Null; Update-ModStamp $key }
            Warn (L "${id}: skipped, needs Windows 11 22H2 or newer" "${id}: пропущен, нужна Windows 11 22H2 или новее")
            continue
        }
        $base = "https://mods.windhawk.net/mods/$id/$($mod.version)"
        # Library: reuse the installed file when it is exactly this version.
        $lib = $null
        if (Test-Path -LiteralPath $key) {
            $cur = (Get-ItemProperty -LiteralPath $key).LibraryFileName
            if ($cur) {
                $curPath = Join-Path $wh.ModsDir $cur
                if ((Test-Path -LiteralPath $curPath) -and (Get-FileHash -LiteralPath $curPath -Algorithm SHA256).Hash -eq $mod.sha256) { $lib = $cur }
            }
        }
        if (-not $lib) {
            $file = Get-Verified "$base`_64.dll" $mod.sha256 "$id-$($mod.version).dll"
            $lib = '{0}_{1}_{2}.dll' -f $id, $mod.version, (Get-Random -Minimum 100000 -Maximum 999999)
            Copy-Item -LiteralPath $file -Destination (Join-Path $wh.ModsDir $lib)
        }
        if ($mod.include -eq 'explorer.exe') { $explorerLibs += $lib }
        $srcFile = Join-Path $wh.SourceDir "$id.wh.cpp"
        $srcText = $null
        if (Test-Path -LiteralPath $srcFile) { $srcText = [IO.File]::ReadAllText($srcFile) }
        if (-not $srcText -or $srcText -notmatch ('(?m)^// @version\s+' + [regex]::Escape($mod.version) + '\s*$')) {
            $tmp = Join-Path $dl "$id.wh.cpp"
            Get-File "$base.wh.cpp" $tmp
            $t = [IO.File]::ReadAllText($tmp)
            if ($t -notmatch ('(?m)^// @id\s+' + [regex]::Escape($id) + '\s*$')) { throw (L "Unexpected source for $id" "Неожиданный исходник мода $id") }
            Copy-Item -LiteralPath $tmp -Destination $srcFile -Force
        }

        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
        New-ItemProperty -LiteralPath $key -Name Disabled -PropertyType DWord -Value 1 -Force | Out-Null
        $meta = [ordered]@{ LibraryFileName = $lib; Include = $mod.include; Exclude = $mod.exclude; Architecture = $mod.architecture; Version = $mod.version }
        foreach ($e in $meta.GetEnumerator()) { New-ItemProperty -LiteralPath $key -Name $e.Key -PropertyType String -Value ([string]$e.Value) -Force | Out-Null }

        # Settings: replace everything with the stored copy.
        $sk = Join-Path $key 'Settings'
        if (Test-Path -LiteralPath $sk) { Remove-Item -LiteralPath $sk -Recurse -Force }
        New-Item -Path $sk -Force | Out-Null
        $rows = @((Get-Content -LiteralPath (Join-Path $Repo "config\windhawk\settings\$id.json") -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ })
        foreach ($r in $rows) {
            $kind = $r.kind; $val = $r.value
            if ($kind -eq 'DWord') { $val = [int64]$val; if ($val -gt [int]::MaxValue) { $val = [int]($val - 4294967296) } else { $val = [int]$val } }
            elseif ($kind -eq 'QWord') { $val = [int64]$val }
            else { $kind = 'String'; $val = [string]$val }
            New-ItemProperty -LiteralPath $sk -Name $r.name -PropertyType $kind -Value $val -Force | Out-Null
        }
        Update-ModStamp $key
        New-ItemProperty -LiteralPath $key -Name Disabled -PropertyType DWord -Value 0 -Force | Out-Null

        if ($profileObj) {
            if (-not $profileObj.PSObject.Properties['mods']) { $profileObj | Add-Member -NotePropertyName mods -NotePropertyValue ([pscustomobject]@{}) }
            $entry = $profileObj.mods.PSObject.Properties[$id]
            if ($entry) { $entry.Value | Add-Member -NotePropertyName version -NotePropertyValue $mod.version -Force }
            else { $profileObj.mods | Add-Member -NotePropertyName $id -NotePropertyValue ([pscustomobject]@{ version = $mod.version }) }
        }
        Ok (L "$id $($mod.version): $($rows.Count) settings" "$id $($mod.version): настроек $($rows.Count)")
    }
    if ($profileObj) { Write-Utf8NoBom $wh.Profile ($profileObj | ConvertTo-Json -Depth 10 -Compress) }

    # --- ExplorerBlurMica from earlier versions --------------------------------
    # File Explorer Styler replaces it: with both, the command bar turns black on
    # current builds. Unregistered here, deleted once Explorer has restarted.
    $oldEbm = Join-Path $InstallDir 'ExplorerBlurMica'
    $oldDll = Join-Path $oldEbm 'ExplorerBlurMica.dll'
    if (Test-Path -LiteralPath $oldDll) { [void](Set-ExplorerBlurMica $false $oldDll) }

    # --- Windows look --------------------------------------------------------
    Step (L 'Windows settings' 'Настройки Windows')
    $pers = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    New-ItemProperty -Path $pers -Name AppsUseLightTheme -PropertyType DWord -Value 0 -Force | Out-Null
    New-ItemProperty -Path $pers -Name SystemUsesLightTheme -PropertyType DWord -Value 0 -Force | Out-Null
    New-ItemProperty -Path $pers -Name EnableTransparency -PropertyType DWord -Value 1 -Force | Out-Null
    New-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name TaskbarAl -PropertyType DWord -Value 1 -Force | Out-Null
    Ok (L 'dark theme, transparency, centred taskbar' 'тёмная тема, прозрачность, панель задач по центру')
    if (-not $KeepTaskbar) {
        $sr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StuckRects3'
        if (Test-Path -LiteralPath $sr) {
            $b = (Get-ItemProperty -LiteralPath $sr).Settings
            if (($b[8] -band 1) -eq 0) { $b[8] = $b[8] -bor 1; Set-ItemProperty -LiteralPath $sr -Name Settings -Value $b }
            Ok (L 'taskbar auto-hide on' 'автоскрытие панели задач включено')
        }
    }

    # --- tray icon -----------------------------------------------------------
    Step (L 'Tray icon' 'Значок в трее')
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*LiquidGlass.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    if ((Resolve-Path $Repo).Path.TrimEnd('\') -ne $InstallDir.TrimEnd('\')) {
        foreach ($d in 'app', 'scripts', 'config') {
            $t = Join-Path $InstallDir $d
            if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Recurse -Force }
            New-Item -ItemType Directory -Force -Path $t | Out-Null
            Copy-Item -Path (Join-Path $Repo "$d\*") -Destination $t -Recurse -Force
        }
    }
    Get-ChildItem -LiteralPath $InstallDir -Recurse -File | Unblock-File
    $vbs = Join-Path $InstallDir 'app\start-hidden.vbs'
    $user = "$env:USERDOMAIN\$env:USERNAME"
    $action = New-ScheduledTaskAction -Execute "$env:WINDIR\System32\wscript.exe" -Argument "`"$vbs`""
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $princ = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName 'LiquidGlassWindows' -Action $action -Trigger $trigger -Principal $princ -Settings $set `
        -Description 'Liquid Glass tray icon: switches the Windhawk mods on and off.' -Force | Out-Null
    # Start menu entry that brings the icon back without a UAC prompt.
    $lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Liquid Glass.lnk'
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = "$env:WINDIR\System32\schtasks.exe"
    $sc.Arguments = '/run /tn LiquidGlassWindows'
    $sc.WindowStyle = 7
    $sc.IconLocation = "$env:WINDIR\System32\imageres.dll,186"
    $sc.Save()
    if (-not (Test-Path -LiteralPath $script:StateKey)) { New-Item -Path $script:StateKey -Force | Out-Null }
    New-ItemProperty -LiteralPath $script:StateKey -Name Enabled -PropertyType DWord -Value 1 -Force | Out-Null
    if ($Lang) { New-ItemProperty -LiteralPath $script:StateKey -Name Lang -PropertyType String -Value $Lang -Force | Out-Null }
    else { Remove-ItemProperty -LiteralPath $script:StateKey -Name Lang -ErrorAction SilentlyContinue }
    New-ItemProperty -LiteralPath $script:StateKey -Name InstallDir -PropertyType String -Value $InstallDir -Force | Out-Null
    Ok (L "installed to $InstallDir" "установлено в $InstallDir")

    # --- restart the shell ---------------------------------------------------
    # Menus and flyouts that are already open in memory keep the old look, so
    # Explorer and the shell hosts start again with every style loaded (no reboot needed).
    Step (L 'Restarting Explorer and the shell menus' 'Перезапуск Проводника и меню оболочки')
    Write-Host (L '    the taskbar disappears for a moment; usually takes less than a minute' '    панель задач ненадолго исчезнет; обычно это меньше минуты')
    Restart-Explorer
    Stop-ShellHosts
    # A freshly installed Windhawk may not be ready yet: make sure the mods really
    # got into Explorer, and restart the service and the shell once if they did not.
    $missing = Wait-ExplorerModules $explorerLibs
    if ($missing) {
        Warn (L 'the mods are not loaded yet, restarting Windhawk...' 'моды ещё не загрузились, перезапуск Windhawk...')
        Restart-WindhawkService
        Restart-Explorer
        Stop-ShellHosts
        $missing = Wait-ExplorerModules $explorerLibs
    }
    if ($missing) { Warn (L "Explorer did not load: $($missing -join ', '). Run check.cmd to see why." "Проводник не загрузил: $($missing -join ', '). Запустите check.cmd, он покажет причину.") }
    elseif ($explorerLibs) { Ok (L 'the Explorer mods are loaded' 'моды Проводника загружены') }
    if (Test-Path -LiteralPath $oldEbm) { Remove-Files $oldEbm }
    if (Test-ExplorerBlurMica) { Warn (L 'Another copy of ExplorerBlurMica is registered: remove it, or File Explorer can get a black command bar.' 'Зарегистрирована другая копия ExplorerBlurMica: удалите её, иначе панель команд Проводника может стать чёрной.') }
    if (Test-EnergySaver) { Warn (L 'Energy saver is on: Windows switches transparency off until you turn it off.' 'Включена экономия энергии: пока она работает, Windows отключает прозрачность.') }
    if ((Get-SmartAppControlState) -eq 1) { Warn (L 'Smart App Control is on and may block the mods.' 'Включён Smart App Control («Интеллектуальное управление приложениями»): он может блокировать моды.') }
    Start-ScheduledTask -TaskName 'LiquidGlassWindows'
    Ok (L 'tray icon started' 'значок в трее запущен')

    Write-Host ''
    Set-Title (L 'DONE, you can close this window' 'ГОТОВО, окно можно закрыть')
    Write-Host (L ' INSTALLATION FINISHED ' ' УСТАНОВКА ЗАВЕРШЕНА ') -ForegroundColor Black -BackgroundColor Green
    Write-Host ''
    Write-Host (L 'You can close this window. The drop icon is in the hidden tray icons: right click it to switch Liquid Glass off or on.' 'Это окно можно закрыть. Значок-капля в скрытых значках трея: правый клик по нему выключает и включает Liquid Glass.') -ForegroundColor Green
} catch {
    Write-Host ''
    Set-Title (L 'FAILED' 'ОШИБКА')
    Write-Host (L "FAILED: $($_.Exception.Message)" "ОШИБКА: $($_.Exception.Message)") -ForegroundColor Red
    Write-Host (L "Log: $log" "Журнал: $log")
    $failed = $true
} finally {
    Stop-Transcript | Out-Null
}
if ($Host.Name -eq 'ConsoleHost' -and -not $NoPause) { Set-QuickEdit $true; Write-Host ''; Read-Host (L 'Press Enter to close' 'Нажмите Enter, чтобы закрыть') | Out-Null }
if ($failed) { exit 1 }
