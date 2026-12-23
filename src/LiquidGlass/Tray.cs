using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Threading;
using System.Windows.Forms;
using static LiquidGlass.Text;

namespace LiquidGlass
{
    // The drop in the notification area. Right click: menu, double click: switch on or off.
    static class Tray
    {
        public static void Run()
        {
            using (new Mutex(true, @"Local\LiquidGlassWindowsTray", out var first))
            {
                if (!first) return;   // already running
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                // This program runs with admin rights and Explorer does not, so Windows would drop
                // Explorer's "TaskbarCreated" message and the icon would not come back after Explorer
                // restarts. Let that one message through (1 = MSGFLT_ADD).
                Native.ChangeWindowMessageFilter(Native.RegisterWindowMessage("TaskbarCreated"), 1);

                var tray = new NotifyIcon();
                Icon on = Drop(true), off = Drop(false);
                var menu = new ContextMenuStrip
                {
                    Renderer = new ToolStripProfessionalRenderer(new DarkColors()),
                    ForeColor = Color.FromArgb(240, 240, 240),
                    ShowImageMargin = false,
                    Font = new Font("Segoe UI", 9.5f)
                };
                ToolStripItem Add(string text, Action click)
                {
                    var item = menu.Items.Add(text);
                    item.Click += (s, e) => { try { click(); } catch (Exception x) { Balloon(L("Failed: ", "Не получилось: ") + x.Message, ToolTipIcon.Error); } };
                    return item;
                }
                void Balloon(string text, ToolTipIcon icon) => tray.ShowBalloonTip(4000, "Liquid Glass", text, icon);

                ToolStripItem switchOff = null, switchOn = null;
                var header = menu.Items.Add("Liquid Glass");
                header.Enabled = false;
                menu.Items.Add("-");
                switchOff = Add(L("Switch off (plain Windows)", "Выключить (обычная Windows)"), () => SwitchTo(false));
                switchOn = Add(L("Switch Liquid Glass on", "Включить Liquid Glass"), () => SwitchTo(true));
                menu.Items.Add("-");
                Add(L("Restart Explorer", "Перезапустить Проводник"), Shell.RestartExplorer);
                Add(L("Open Windhawk", "Открыть Windhawk"), () => { var wh = Windhawk.Find(); if (wh != null) Shell.OpenUnelevated(wh.Exe); });
                Add(L("Save a report", "Сохранить отчёт"), () => ThreadPool.QueueUserWorkItem(_ =>
                {
                    try { Shell.OpenUnelevated(Check.Run()); }
                    catch (Exception x) { menu.BeginInvoke(new Action(() => Balloon(x.Message, ToolTipIcon.Error))); }
                }));
                menu.Items.Add("-");
                Add(L("Remove this icon", "Убрать значок"), () => { tray.Visible = false; Application.Exit(); });
                _ = menu.Handle;   // lets the report thread call back
                tray.ContextMenuStrip = menu;

                void Refresh()
                {
                    var isOn = Mods.IsOn();
                    tray.Icon = isOn ? on : off;
                    tray.Text = header.Text = isOn ? L("Liquid Glass: on", "Liquid Glass: включено") : L("Liquid Glass: off", "Liquid Glass: выключено");
                    switchOff.Visible = isOn;
                    switchOn.Visible = !isOn;
                }
                void SwitchTo(bool to)
                {
                    Mods.Switch(to);
                    Refresh();
                    Balloon((to ? L("Liquid Glass is on.", "Оформление Liquid Glass включено.") : L("Mods are off, Windows looks plain.", "Моды выключены, Windows в обычном виде."))
                        + " " + L("File Explorer windows change after Explorer restarts.", "Окна Проводника сменят вид после перезапуска Проводника."), ToolTipIcon.Info);
                }
                tray.MouseDoubleClick += (s, e) =>
                {
                    if (e.Button != MouseButtons.Left) return;
                    try { SwitchTo(!Mods.IsOn()); } catch (Exception x) { Balloon(x.Message, ToolTipIcon.Error); }
                };

                // Keep the icon right if the mods are switched in Windhawk itself.
                var timer = new System.Windows.Forms.Timer { Interval = 5000 };
                timer.Tick += (s, e) => Refresh();
                timer.Start();
                Refresh();
                tray.Visible = true;
                Application.Run();
                tray.Dispose();
            }
        }

        // A small glass drop, bright when on, grey when off.
        static Icon Drop(bool on)
        {
            using (var bmp = new Bitmap(32, 32))
            using (var g = Graphics.FromImage(bmp))
            using (var path = new GraphicsPath())
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                path.AddBezier(16, 2, 16, 2, 5, 15, 5, 20);
                path.AddArc(5, 9, 22, 22, 180, -180);
                path.AddBezier(27, 20, 27, 15, 16, 2, 16, 2);
                path.CloseFigure();
                Color a = on ? Color.FromArgb(250, 250, 255) : Color.FromArgb(140, 140, 140), b = on ? Color.FromArgb(120, 130, 150) : Color.FromArgb(70, 70, 70);
                using (var fill = new LinearGradientBrush(new Point(0, 0), new Point(32, 32), a, b)) g.FillPath(fill, path);
                using (var pen = new Pen(Color.FromArgb(220, 255, 255, 255), 1.5f)) g.DrawPath(pen, path);
                using (var shine = new SolidBrush(Color.FromArgb(200, 255, 255, 255))) g.FillEllipse(shine, 10, 17, 5, 7);
                return Icon.FromHandle(bmp.GetHicon());
            }
        }

        sealed class DarkColors : ProfessionalColorTable
        {
            static readonly Color Back = Color.FromArgb(32, 32, 32), Hover = Color.FromArgb(58, 58, 58), Line = Color.FromArgb(70, 70, 70);
            public override Color ToolStripDropDownBackground => Back;
            public override Color ImageMarginGradientBegin => Back;
            public override Color ImageMarginGradientMiddle => Back;
            public override Color ImageMarginGradientEnd => Back;
            public override Color MenuBorder => Line;
            public override Color MenuItemBorder => Hover;
            public override Color MenuItemSelected => Hover;
            public override Color SeparatorDark => Line;
            public override Color SeparatorLight => Line;
        }
    }
}
