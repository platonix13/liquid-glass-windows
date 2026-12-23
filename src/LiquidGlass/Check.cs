using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Diagnostics.Eventing.Reader;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace LiquidGlass
{
    // Writes a text report about the installation to the desktop. Changes nothing; it only opens
    // one File Explorer window, because the glass is drawn there. The names of the user and of
    // the computer are cut out of the report.
    static class Check
    {
        public static string Run()
        {
            var report = new List<string>();
            var names = new[] { Path.GetFileName(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)), Environment.UserName, Environment.MachineName }.Where(n => !string.IsNullOrEmpty(n)).ToArray();
            string Hide(string s) => names.Aggregate(s, (t, n) => Regex.Replace(t, @"(?<![\w-])" + Regex.Escape(n) + @"(?![\w-])", "***", RegexOptions.IgnoreCase));
            void Line(string status, string text) { var t = Hide($"{status,-6} {text}"); report.Add(t); Console.WriteLine(t); }
            void Test(bool good, string text, string bad = "FAIL") => Line(good ? "OK" : bad, text);
            void Info(string text) => Line("INFO", text);
            void Section(string name, Action body)
            {
                report.Add(""); report.Add("== " + name); Console.WriteLine("\n== " + name);
                try { body(); } catch (Exception e) { Line("FAIL", name + ": " + e.Message); }
            }
            const string cv = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\";
            var build = Environment.OSVersion.Version.Build;

            Section("Windows", () =>
            {
                const string nt = @"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion";
                Info($"build {build}.{Registry.GetValue(nt, "UBR", "?")}, {Registry.GetValue(nt, "DisplayVersion", "?")}, {Registry.GetValue(nt, "EditionID", "?")}, language {System.Globalization.CultureInfo.CurrentUICulture.Name}");
                var arch = Registry.GetValue(@"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Environment", "PROCESSOR_ARCHITECTURE", null) as string;
                Test(arch == "AMD64", $"processor architecture: {arch} (the mods are x64 only)");
                Info($"scale: {Registry.GetValue(@"HKEY_CURRENT_USER\Control Panel\Desktop\WindowMetrics", "AppliedDPI", "?")} dpi (96 = 100%)");
                foreach (var s in Screen.AllScreens) Info($"screen: {s.Bounds.Width}x{s.Bounds.Height}");
                if (Installer.SignedInUser() is string user) Test(user.Equals(Installer.CurrentUser, StringComparison.OrdinalIgnoreCase), "running as the signed-in user (otherwise the look goes to another account)");
            });

            Section("Things that can block the glass", () =>
            {
                var sac = Shell.SmartAppControl;
                Test(sac != 1, $"Smart App Control: {(sac == 0 ? "off" : sac == 1 ? "ON" : sac == 2 ? "evaluation" : "not present")} (when on, it can block unsigned DLLs)", "WARN");
                var blocked = BlockedDlls();
                Test(blocked.Count == 0, $"DLLs blocked by Windows in the shell: {blocked.Count}");
                foreach (var b in blocked.Take(5)) Info(b);
                Test(!Native.EnergySaverOn, "energy saver is off (it switches transparency off)", "WARN");
                var others = Tweakers();
                Test(others.Count == 0, "other taskbar and shell tweakers: " + (others.Count == 0 ? "none" : string.Join(", ", others)), "WARN");
            });

            Section("Windows settings", () =>
            {
                Test(Registry.GetValue(cv + @"Themes\Personalize", "EnableTransparency", null) is int t && t == 1, "transparency effects on");
                Test(Registry.GetValue(cv + @"Themes\Personalize", "SystemUsesLightTheme", null) is int s && s == 0, "dark Windows theme");
                Test(Registry.GetValue(cv + @"Themes\Personalize", "AppsUseLightTheme", null) is int a && a == 0, "dark app theme");
                Test(!(Registry.GetValue(cv + @"Explorer\Advanced", "TaskbarAl", null) is int al && al == 0), "taskbar centred");
                if (Registry.GetValue(cv + @"Explorer\StuckRects3", "Settings", null) is byte[] b && b.Length > 8) Info("taskbar auto-hide: " + ((b[8] & 1) == 1 ? "on" : "off"));
            });

            Section("Windhawk and mods", () =>
            {
                var wh = Windhawk.Find();
                if (wh == null) { Line("FAIL", "Windhawk is not installed"); return; }
                Line("OK", $"Windhawk {FileVersionInfo.GetVersionInfo(wh.Exe).ProductVersion}: {wh.InstallDir}");
                Test(Windhawk.ServiceStatus() == "Running", "Windhawk service: " + Windhawk.ServiceStatus());
                foreach (var mod in Mods.All)
                {
                    if (!mod.Supported) { Info(mod.Id + ": not used, needs Windows 11 22H2 or newer"); continue; }
                    using (var k = wh.OpenMod(mod.Id, false))
                    {
                        if (k == null) { Line("FAIL", mod.Id + ": not installed"); continue; }
                        var dll = k.GetValue("LibraryFileName") as string ?? "";
                        Test(k.GetValue("Disabled") is int d && d == 0, $"{mod.Id} {k.GetValue("Version")}: switched on");
                        Test(dll != "" && Files.Matches(Path.Combine(wh.ModsDir, dll), mod.Sha256), mod.Id + ": DLL file is in place and matches");
                        foreach (var name in mod.Include.Split('|').Select(Path.GetFileNameWithoutExtension))
                            // Not every build has every process (SearchApp, ShellHost), and some start only when opened.
                            if (!Shell.IsRunning(name)) Info($"{mod.Id}: {name} is not running");
                            else Test(Shell.LoadedModules(name).Contains(dll), $"{mod.Id}: loaded in {name}");
                    }
                }
            });

            Section("Glass File Explorer", () =>
            {
                Test(!ExplorerBlurMica.IsRegistered, "no ExplorerBlurMica (it makes the command bar black on current builds)", "WARN");
                if (build < 22621) { Info("File Explorer stays plain before Windows 11 22H2"); return; }
                Shell.OpenUnelevated(Environment.GetFolderPath(Environment.SpecialFolder.Windows));
                Thread.Sleep(5000);
                Test(Shell.LoadedModules("explorer").Any(m => m.StartsWith("windows-11-file-explorer-styler", StringComparison.OrdinalIgnoreCase)), "loaded in explorer");
            });

            Section("Tray icon", () =>
            {
                var task = TrayTask.Status();
                Test(task != null, "scheduled task: " + (task ?? "missing"));
                Test(TrayTask.Processes().Count > 0, "icon process is running");
            });

            Section("End of the installer log", () =>
            {
                if (!File.Exists(Job.LogFile)) { Info("no log"); return; }
                var lines = File.ReadAllLines(Job.LogFile);
                report.AddRange(lines.Skip(lines.Length - 50).Select(Hide));
            });

            var file = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "LiquidGlass-check.txt");
            File.WriteAllLines(file, report, new UTF8Encoding(true));
            return file;
        }

        // Only the shell matters: protected system services always refuse foreign DLLs.
        static List<string> BlockedDlls()
        {
            var found = new List<string>();
            var q = new EventLogQuery("Microsoft-Windows-CodeIntegrity/Operational", PathType.LogName, "*[System[(EventID=3033 or EventID=3077)]]") { ReverseDirection = true };
            try
            {
                using (var log = new EventLogReader(q))
                    for (var i = 0; i < 500; i++)
                        using (var e = log.ReadEvent())
                        {
                            if (e == null) break;
                            var text = e.FormatDescription() ?? "";
                            if (Regex.IsMatch(text, "Windhawk|ExplorerBlurMica", RegexOptions.IgnoreCase) && Regex.IsMatch(text, @"\\(explorer|StartMenuExperienceHost|SearchHost|ShellExperienceHost|ShellHost|regsvr32)\.exe", RegexOptions.IgnoreCase))
                                found.Add(e.TimeCreated + " " + Regex.Replace(text, @"\s+", " "));
                        }
            }
            catch (EventLogException) { }   // no such log on this Windows
            return found;
        }

        static List<string> Tweakers()
        {
            var found = Process.GetProcesses().Select(p => { using (p) return p.ProcessName; })
                .Where(n => Regex.IsMatch(n, "^(TranslucentTB|StartAllBack|Start11|ExplorerPatcher|MicaForEveryone|RoundedTB|YASB|SmartTaskbar)", RegexOptions.IgnoreCase)).Distinct().ToList();
            if (Directory.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "ExplorerPatcher"))) found.Add("ExplorerPatcher (folder found)");
            using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages"))
                if (k != null && k.GetSubKeyNames().Any(n => n.IndexOf("TranslucentTB", StringComparison.OrdinalIgnoreCase) >= 0)) found.Add("TranslucentTB (installed)");
            return found;
        }
    }
}
