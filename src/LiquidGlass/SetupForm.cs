using System;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Windows.Forms;
using static LiquidGlass.Text;

namespace LiquidGlass
{
    // The setup window: a page with a question, then the progress, then the result.
    sealed class SetupForm : Form
    {
        static readonly Color Back = Color.FromArgb(28, 28, 30), Box = Color.FromArgb(40, 40, 43), Fore = Color.FromArgb(242, 242, 245),
            Dim = Color.FromArgb(170, 170, 178), Accent = Color.FromArgb(214, 218, 228);
        readonly Options o;
        readonly float scale;
        readonly Panel page = new Panel { Dock = DockStyle.Fill };
        bool busy;
        int S(int n) => (int)Math.Round(n * scale);

        public SetupForm(Options options)
        {
            o = options;
            using (var g = Graphics.FromHwnd(IntPtr.Zero)) scale = g.DpiX / 96f;
            AutoScaleMode = AutoScaleMode.None;
            Text = "Liquid Glass";
            Icon = Icon.ExtractAssociatedIcon(Program.ExePath);
            Font = new Font("Segoe UI", 10f);
            BackColor = Back; ForeColor = Fore;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(S(560), S(440));
            Controls.Add(page);
            if (o.Now) Shown += (s, e) => Start();
            else if (o.Command == "uninstall") ShowUninstall();
            else ShowInstall();
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            var dark = 1;
            Native.DwmSetWindowAttribute(Handle, 20, ref dark, 4);   // dark title bar
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            // Stopping halfway would leave Windows between two looks.
            if (busy && e.CloseReason == CloseReason.UserClosing) e.Cancel = true;
            base.OnFormClosing(e);
        }

        // ------------------------------------------------------------ pages
        void Clear()
        {
            AcceptButton = CancelButton = null;
            while (page.Controls.Count > 0) page.Controls[0].Dispose();
        }

        T Add<T>(T c, int x, int y, int w, int h) where T : Control
        {
            c.SetBounds(S(x), S(y), S(w), S(h));
            page.Controls.Add(c);
            return c;
        }
        Label Title(string text) => Add(new Label { Text = text, Font = new Font("Segoe UI Semibold", 17f), UseMnemonic = false }, 28, 22, 504, 40);
        Label Say(string text, int y, int h, bool dim = false) => Add(new Label { Text = text, ForeColor = dim ? Dim : Fore, UseMnemonic = false }, 30, y, 500, h);
        CheckBox Option(string text, int y, bool on) => Add(new CheckBox { Text = text, Checked = on, UseMnemonic = false }, 32, y, 498, 28);

        Button Command(string text, int right, int w, bool main, Action click)
        {
            var b = new Button { Text = text, FlatStyle = FlatStyle.Flat, BackColor = main ? Accent : Box, ForeColor = main ? Color.Black : Fore };
            b.FlatAppearance.BorderSize = main ? 0 : 1;
            b.FlatAppearance.BorderColor = Color.FromArgb(80, 80, 86);
            b.Click += (s, e) => click();
            return Add(b, 560 - right - w, 384, w, 34);
        }
        LinkLabel Link(string text, int x, int y, int w, Action click)
        {
            var l = new LinkLabel { Text = text, LinkColor = Accent, ActiveLinkColor = Fore, LinkBehavior = LinkBehavior.HoverUnderline };
            l.LinkClicked += (s, e) => click();
            return Add(l, x, y, w, 24);
        }
        void LanguageLink(Action redraw) => Link(L("Русский", "English"), 32, 392, 90, () => { Lang(L("ru", "en")); redraw(); });
        void Lang(string lang) { LiquidGlass.Text.Lang = o.Lang = lang; }

        void ShowInstall()
        {
            Clear();
            o.Command = "install";
            var installed = State.InstallDir != null;
            Title(L("Liquid Glass for Windows 11", "Liquid Glass для Windows 11"));
            Say(L("Glass taskbar, Start menu, Quick Settings and File Explorer.", "Стеклянные панель задач, Пуск, быстрые настройки и Проводник."), 66, 24, true);
            Say(L("What happens after you press the button:", "Что произойдёт после нажатия кнопки:"), 106, 24);
            Say(L("•  Windhawk is downloaded from its official GitHub page, if you do not have it\r\n•  five mods from mods.windhawk.net are installed with ready-made settings\r\n•  the dark theme and transparency are switched on\r\n•  a drop icon appears in the tray: it switches the look off and on",
                  "•  с официальной страницы GitHub скачается Windhawk, если его ещё нет\r\n•  с mods.windhawk.net поставятся пять модов с готовыми настройками\r\n•  включатся тёмная тема и прозрачность\r\n•  в трее появится капля: она выключает и включает оформление"), 132, 92);
            var hide = Option(L("Hide the taskbar automatically", "Автоматически скрывать панель задач"), 236, !o.KeepTaskbar);
            Say(L("Windows will ask for administrator rights once. Explorer restarts at the end, so the taskbar disappears for a moment. A reboot is not needed.",
                  "Windows один раз спросит права администратора. В конце перезапустится Проводник, и панель задач ненадолго исчезнет. Перезагрузка не нужна."), 278, 62, true);
            if (installed) Link(L("Remove Liquid Glass", "Удалить Liquid Glass"), 30, 346, 240, ShowUninstall);
            LanguageLink(() => { o.KeepTaskbar = !hide.Checked; ShowInstall(); });
            CancelButton = Command(L("Cancel", "Отмена"), 28, 110, false, Close);
            var go = Command(installed ? L("Install again", "Установить заново") : L("Install", "Установить"), 148, 170, true, () => { o.KeepTaskbar = !hide.Checked; Begin(); });
            AcceptButton = go;
            ActiveControl = go;
        }

        void ShowUninstall()
        {
            Clear();
            o.Command = "uninstall";
            Title(L("Remove Liquid Glass?", "Удалить Liquid Glass?"));
            Say(L("The mods will be switched off, and the tray icon and the program will be removed. Windows gets its usual taskbar, Start menu and File Explorer back.",
                  "Моды выключатся, значок в трее и программа удалятся. Панель задач, Пуск и Проводник станут обычными."), 72, 50);
            var mods = Option(L("Also delete the five mods from Windhawk", "Удалить и сами моды из Windhawk"), 134, o.RemoveMods);
            Say(L("Windhawk stays installed: remove it in Settings > Apps if you do not need it. The dark theme and the taskbar settings stay too.",
                  "Windhawk останется: если он не нужен, удалите его в «Параметры → Приложения». Тёмная тема и настройки панели задач тоже останутся."), 178, 62, true);
            LanguageLink(() => { o.RemoveMods = mods.Checked; ShowUninstall(); });
            CancelButton = Command(L("Cancel", "Отмена"), 28, 110, false, Close);
            var go = Command(L("Remove", "Удалить"), 148, 130, true, () => { o.RemoveMods = mods.Checked; Begin(); });
            AcceptButton = go;
            ActiveControl = go;
        }

        // Continues in this window, or in a new one with admin rights.
        void Begin()
        {
            if (Program.IsAdmin) { Start(); return; }
            Enabled = false;
            var declined = Program.Elevate(o.ToArgs(), wait: false) != 0;
            Enabled = true;
            if (!declined) { Close(); return; }
            Activate();
            MessageBox.Show(this, L("Without administrator rights nothing was changed.", "Без прав администратора ничего не изменено."), "Liquid Glass", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }

        void Start()
        {
            Clear();
            var remove = o.Command == "uninstall";
            var title = Title(remove ? L("Removing...", "Удаляю...") : L("Installing...", "Устанавливаю..."));
            var step = Say("", 66, 24, true);
            var bar = Add(new ProgressBar { Style = ProgressBarStyle.Marquee, MarqueeAnimationSpeed = 25 }, 30, 98, 500, 8);
            var log = Add(new TextBox { Multiline = true, ReadOnly = true, WordWrap = true, ScrollBars = ScrollBars.Vertical, BorderStyle = BorderStyle.None, BackColor = Box, ForeColor = Fore, Font = new Font("Segoe UI", 9.5f), TabStop = false }, 30, 124, 500, 240);
            Native.SetWindowTheme(log.Handle, "DarkMode_Explorer", null);   // dark scroll bar

            var r = new WindowReporter(this, step, bar, log);
            busy = true;
            new Thread(() =>
            {
                var ok = Job.Run(o, r);
                BeginInvoke(new Action(() => Finish(ok, r, title, step, bar)));
            }) { IsBackground = true }.Start();
        }

        void Finish(bool ok, WindowReporter r, Label title, Label step, ProgressBar bar)
        {
            busy = false;
            bar.Dispose();
            var remove = o.Command == "uninstall";
            title.Text = !ok ? L("It did not work", "Не получилось") : remove ? L("Liquid Glass is removed", "Liquid Glass удалён") : L("Done", "Готово");
            step.Height = S(48);
            step.ForeColor = Fore;
            step.Text = !ok ? r.Error
                : remove ? L("You can close this window.", "Окно можно закрыть.")
                : L("The drop is among the hidden tray icons, next to the clock. Right click it to switch the look off and on.", "Капля лежит в скрытых значках трея рядом с часами. Правый клик по ней выключает и включает оформление.");
            if (!ok) Link(L("Open the log", "Открыть журнал"), 30, 392, 200, () => { if (File.Exists(Job.LogFile)) Shell.OpenUnelevated(Job.LogFile); });
            var close = Command(L("Close", "Закрыть"), 28, 130, true, Close);
            AcceptButton = CancelButton = close;
            ActiveControl = close;
            Activate();
        }

        sealed class WindowReporter : Reporter
        {
            readonly Form form; readonly Label step; readonly ProgressBar bar; readonly TextBox log;
            int last = -1;
            public WindowReporter(Form form, Label step, ProgressBar bar, TextBox log) { this.form = form; this.step = step; this.bar = bar; this.log = log; }
            void Show(Action a) => form.BeginInvoke(a);

            public override void Step(string text) { base.Step(text); Show(() => { step.Text = text; log.AppendText((log.TextLength > 0 ? "\r\n" : "") + text + "\r\n"); }); }
            public override void Ok(string text) { base.Ok(text); Show(() => log.AppendText("     " + text + "\r\n")); }
            public override void Warn(string text) { base.Warn(text); Show(() => log.AppendText("  ⚠ " + text + "\r\n")); }
            public override void Progress(int percent)
            {
                if (percent == last) return;
                last = percent;
                Show(() =>
                {
                    bar.Style = percent < 0 ? ProgressBarStyle.Marquee : ProgressBarStyle.Continuous;
                    if (percent >= 0) bar.Value = Math.Min(percent, 100);
                });
            }
        }
    }
}
