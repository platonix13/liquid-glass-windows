using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Principal;
using System.Windows.Forms;

namespace LiquidGlass
{
    // LiquidGlassSetup.exe                 the setup window (install / remove)
    //   /install [/keep-taskbar]           install
    //   /uninstall [/remove-mods]          remove; without /now the window asks first
    //   /check                             write a report to the desktop
    //   /start                             bring the tray icon back (no UAC prompt)
    //   /tray                              the tray icon itself, started by the scheduled task
    //   /on, /off, /status                 switch the look; status prints on or off
    // For all of them: /lang en|ru, /silent (no window, the exit code tells the result).
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            var o = new Options(args);
            if (o.Lang != null) Text.Lang = o.Lang;
            try
            {
                switch (o.Command)
                {
                    case "tray": Tray.Run(); return 0;
                    case "start": TrayTask.Start(); return 0;
                    case "status": Console.WriteLine(Mods.IsOn() ? "on" : "off"); return 0;
                    case "on":
                    case "off":
                        if (!IsAdmin) return Elevate(args, wait: true);
                        Mods.Switch(o.Command == "on");
                        return 0;
                    case "check":
                        if (!IsAdmin) return Elevate(args, wait: true);
                        var report = Check.Run();
                        if (!o.Silent) Shell.OpenUnelevated(report);
                        return 0;
                }
                if (o.Silent)
                {
                    if (!IsAdmin) return Elevate(args, wait: true);
                    return Job.Run(o, new Reporter()) ? 0 : 1;
                }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new SetupForm(o));
                return 0;
            }
            catch (Exception e)
            {
                if (o.Silent) Console.Error.WriteLine(e.Message);
                else MessageBox.Show(e.Message, "Liquid Glass", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }

        public static string ExePath => Application.ExecutablePath;

        public static bool IsAdmin
        {
            get { using (var id = WindowsIdentity.GetCurrent()) return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator); }
        }

        // Starts this program again with admin rights. Returns 1 when the prompt was declined.
        public static int Elevate(string[] args, bool wait)
        {
            try
            {
                using (var p = Process.Start(new ProcessStartInfo(ExePath, string.Join(" ", args)) { Verb = "runas", UseShellExecute = true }))
                {
                    if (!wait || p == null) return 0;
                    p.WaitForExit();
                    return p.ExitCode;
                }
            }
            catch (Win32Exception e) when (e.NativeErrorCode == 1223) { return 1; }   // ERROR_CANCELLED
        }
    }

    sealed class Options
    {
        public string Command = "", Lang;
        public bool Silent, Now, KeepTaskbar, RemoveMods;

        public Options(string[] args)
        {
            for (var i = 0; i < args.Length; i++)
            {
                var a = args[i].TrimStart('/', '-').ToLowerInvariant();
                switch (a)
                {
                    case "silent": Silent = true; break;
                    case "now": Now = true; break;
                    case "keep-taskbar": KeepTaskbar = true; break;
                    case "remove-mods": RemoveMods = true; break;
                    case "lang":
                        Lang = i + 1 < args.Length ? args[++i].ToLowerInvariant() : null;
                        if (Lang != "en" && Lang != "ru") throw new ArgumentException("/lang en | /lang ru");
                        break;
                    case "install": case "uninstall": case "check": case "start": case "tray": case "on": case "off": case "status":
                        Command = a; break;
                    default: throw new ArgumentException("Unknown option: " + args[i]);
                }
            }
            if (Silent && Command == "") Command = "install";
        }

        public string[] ToArgs() => new[]
        {
            "/" + Command, "/now", Lang == null ? null : "/lang " + Lang,
            KeepTaskbar ? "/keep-taskbar" : null, RemoveMods ? "/remove-mods" : null
        }.Where(x => x != null).ToArray();
    }

    // Runs an installation or a removal and writes its log.
    static class Job
    {
        public static string LogFile => Path.Combine(Path.GetTempPath(), "LiquidGlassWindows-install.log");

        public static bool Run(Options o, Reporter r)
        {
            r.Open(LogFile);
            try
            {
                if (o.Command == "uninstall") Uninstaller.Run(o, r); else Installer.Run(o, r);
                r.Write("FINISHED");
                return true;
            }
            catch (Exception e)
            {
                r.Error = e.Message;
                r.Write("FAILED: " + e);
                return false;
            }
            finally { r.Close(); }
        }
    }

    // Tells the window, the log file and the standard output what is going on.
    class Reporter
    {
        StreamWriter log;
        public string Error;
        public int Warnings;

        public void Open(string file)
        {
            try { log = new StreamWriter(file, false, new System.Text.UTF8Encoding(true)) { AutoFlush = true }; }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
        }
        public void Close() { log?.Dispose(); log = null; }
        public void Write(string line)
        {
            log?.WriteLine(DateTime.Now.ToString("HH:mm:ss ") + line);
            Console.WriteLine(line);
        }

        public virtual void Step(string text) => Write("==> " + text);
        public virtual void Ok(string text) => Write("    " + text);
        public virtual void Warn(string text) { Warnings++; Write("  ! " + text); }
        public virtual void Progress(int percent) { }
    }
}
