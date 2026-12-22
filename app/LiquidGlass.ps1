# Liquid Glass tray icon.
#   no arguments   - shows the icon in the notification area (right click: menu,
#                    double click: switch on/off)
#   -Action on     - switch every Liquid Glass mod on   (needs admin rights)
#   -Action off    - switch them off: plain Windows look (needs admin rights)
#   -Action status - prints on/off
# Normally started at sign-in by the "LiquidGlassWindows" scheduled task, which
# runs it with admin rights, so switching never shows a UAC prompt.
param([ValidateSet('', 'on', 'off', 'status')][string]$Action = '')
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $Root 'scripts\common.ps1')

function Get-Manifest {
    $mods = (Get-Content -LiteralPath (Join-Path $Root 'config\windhawk\mods.json') -Raw -Encoding UTF8 | ConvertFrom-Json).mods
    [pscustomobject]@{ ModIds = @($mods | ForEach-Object { $_.id }) }
}

function Get-LiquidGlassState {
    $wh = Get-WindhawkPaths
    if (-not $wh) { return 'off' }
    $m = Get-Manifest
    foreach ($id in $m.ModIds) {
        $k = Join-Path $wh.ModsKey $id
        if ((Test-Path -LiteralPath $k) -and (Get-ItemProperty -LiteralPath $k).Disabled -eq 0) { return 'on' }
    }
    return 'off'
}

function Test-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Starts a program as the signed-in user (not elevated), through Explorer.
function Start-Unelevated([string]$exe) { Start-Process -FilePath "$env:WINDIR\explorer.exe" -ArgumentList "`"$exe`"" }

function Set-LiquidGlass([bool]$on) {
    if (-not (Test-Admin)) { throw (L 'Administrator rights are needed.' 'Нужны права администратора.') }
    $wh = Get-WindhawkPaths
    if (-not $wh) { throw (L 'Windhawk is not installed.' 'Windhawk не установлен.') }
    $m = Get-Manifest
    foreach ($id in $m.ModIds) {
        $k = Join-Path $wh.ModsKey $id
        if (-not (Test-Path -LiteralPath $k)) { continue }
        New-ItemProperty -LiteralPath $k -Name Disabled -PropertyType DWord -Value ([int](-not $on)) -Force | Out-Null
        Update-ModStamp $k
    }
    # Glass File Explorer windows: takes effect in windows opened after Explorer restarts.
    [void](Set-ExplorerBlurMica $on)
    if (-not (Test-Path -LiteralPath $script:StateKey)) { New-Item -Path $script:StateKey -Force | Out-Null }
    New-ItemProperty -LiteralPath $script:StateKey -Name Enabled -PropertyType DWord -Value ([int]$on) -Force | Out-Null
}

switch ($Action) {
    'status' { Get-LiquidGlassState; return }
    'on'     { Set-LiquidGlass $true; 'on'; return }
    'off'    { Set-LiquidGlass $false; 'off'; return }
}

# ---------------------------------------------------------------- tray icon
$created = $false
$mutex = [Threading.Mutex]::new($true, 'Local\LiquidGlassWindowsTray', [ref]$created)
if (-not $created) { return }   # already running

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

# A small glass drop, bright when on, grey when off. Drawn at runtime: no .ico file needed.
function New-DropIcon([bool]$on) {
    $s = 32
    $bmp = New-Object Drawing.Bitmap $s, $s
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $path = New-Object Drawing.Drawing2D.GraphicsPath
    $path.AddBezier(16, 2, 16, 2, 5, 15, 5, 20)
    $path.AddArc(5, 9, 22, 22, 180, -180)
    $path.AddBezier(27, 20, 27, 15, 16, 2, 16, 2)
    $path.CloseFigure()
    if ($on) { $c1 = [Drawing.Color]::FromArgb(255, 250, 250, 255); $c2 = [Drawing.Color]::FromArgb(255, 120, 130, 150) }
    else     { $c1 = [Drawing.Color]::FromArgb(255, 140, 140, 140); $c2 = [Drawing.Color]::FromArgb(255, 70, 70, 70) }
    $br = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.Point 0, 0), (New-Object Drawing.Point 32, 32), $c1, $c2)
    $g.FillPath($br, $path)
    $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(220, 255, 255, 255)), 1.5
    $g.DrawPath($pen, $path)
    $g.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(200, 255, 255, 255))), 10, 17, 5, 7)
    $g.Dispose()
    [Drawing.Icon]::FromHandle($bmp.GetHicon())
}
$iconOn = New-DropIcon $true
$iconOff = New-DropIcon $false

# Dark menu to match the dark shell.
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System.Drawing; using System.Windows.Forms;
public class LgDarkColors : ProfessionalColorTable {
    static readonly Color Bg = Color.FromArgb(32, 32, 32), Hi = Color.FromArgb(58, 58, 58), Line = Color.FromArgb(70, 70, 70);
    public override Color ToolStripDropDownBackground { get { return Bg; } }
    public override Color ImageMarginGradientBegin { get { return Bg; } }
    public override Color ImageMarginGradientMiddle { get { return Bg; } }
    public override Color ImageMarginGradientEnd { get { return Bg; } }
    public override Color MenuBorder { get { return Line; } }
    public override Color MenuItemBorder { get { return Hi; } }
    public override Color MenuItemSelected { get { return Hi; } }
    public override Color SeparatorDark { get { return Line; } }
    public override Color SeparatorLight { get { return Line; } }
}
'@
# This script runs with admin rights and Explorer does not, so Windows would drop
# Explorer's "TaskbarCreated" message and the icon would not come back after Explorer
# restarts. Let that one message through (1 = MSGFLT_ADD).
Add-Type -Namespace LiquidGlass -Name Messages -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern uint RegisterWindowMessage(string name);
[DllImport("user32.dll")] public static extern bool ChangeWindowMessageFilter(uint message, uint flag);
'@
[void][LiquidGlass.Messages]::ChangeWindowMessageFilter([LiquidGlass.Messages]::RegisterWindowMessage('TaskbarCreated'), 1)

$tray = New-Object Windows.Forms.NotifyIcon
$menu = New-Object Windows.Forms.ContextMenuStrip
$menu.Renderer = New-Object Windows.Forms.ToolStripProfessionalRenderer (New-Object LgDarkColors)
$menu.ForeColor = [Drawing.Color]::FromArgb(240, 240, 240)
$menu.ShowImageMargin = $false
$menu.Font = New-Object Drawing.Font('Segoe UI', 9.5)
$header = $menu.Items.Add('Liquid Glass')
$header.Enabled = $false
[void]$menu.Items.Add('-')
$itemOff = $menu.Items.Add((L 'Switch off (plain Windows)' 'Выключить (обычная Windows)'))
$itemOn = $menu.Items.Add((L 'Switch Liquid Glass on' 'Включить Liquid Glass'))
[void]$menu.Items.Add('-')
$itemExplorer = $menu.Items.Add((L 'Restart Explorer' 'Перезапустить Проводник'))
$itemWindhawk = $menu.Items.Add((L 'Open Windhawk' 'Открыть Windhawk'))
[void]$menu.Items.Add('-')
$itemExit = $menu.Items.Add((L 'Remove this icon' 'Убрать значок'))
$tray.ContextMenuStrip = $menu

function Update-Tray {
    $on = (Get-LiquidGlassState) -eq 'on'
    $tray.Icon = $(if ($on) { $iconOn } else { $iconOff })
    $tray.Text = $(if ($on) { L 'Liquid Glass: on' 'Liquid Glass: включено' } else { L 'Liquid Glass: off' 'Liquid Glass: выключено' })
    $header.Text = $tray.Text
    $itemOff.Visible = $on
    $itemOn.Visible = -not $on
}

function Switch-To([bool]$on) {
    try {
        Set-LiquidGlass $on
        Update-Tray
        $msg = $(if ($on) { L 'Liquid Glass is on.' 'Оформление Liquid Glass включено.' } else { L 'Mods are off, Windows looks plain.' 'Моды выключены, Windows в обычном виде.' })
        if (Get-ExplorerBlurMicaDll) { $msg += ' ' + (L 'File Explorer windows change after Explorer restarts.' 'Окна Проводника сменят вид после перезапуска Проводника.') }
        $tray.ShowBalloonTip(2500, 'Liquid Glass', $msg, 'Info')
    } catch {
        $tray.ShowBalloonTip(5000, 'Liquid Glass', ((L 'Failed: ' 'Не получилось: ') + $_.Exception.Message), 'Error')
    }
}

$itemOff.add_Click({ Switch-To $false })
$itemOn.add_Click({ Switch-To $true })
$tray.add_DoubleClick({ Switch-To ((Get-LiquidGlassState) -ne 'on') })
$itemExplorer.add_Click({
    Restart-Explorer
})
$itemWindhawk.add_Click({ $wh = Get-WindhawkPaths; if ($wh) { Start-Unelevated $wh.Exe } })
$itemExit.add_Click({ $tray.Visible = $false; [Windows.Forms.Application]::Exit() })

# Keep the icon right if the mods are switched in Windhawk itself.
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 5000
$timer.add_Tick({ Update-Tray })
$timer.Start()

Update-Tray
$tray.Visible = $true
[Windows.Forms.Application]::Run()
$tray.Dispose()
$mutex.ReleaseMutex()
