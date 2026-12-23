using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Reflection;
using System.ServiceProcess;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32;
using static LiquidGlass.Text;

namespace LiquidGlass
{
    // Installs Windhawk (when missing), the mods with their settings, the dark look and the
    // tray icon. Safe to run again: it only brings things back to the state in the config folder.
    static class Installer
    {
        public static readonly string DefaultDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "LiquidGlassWindows");
        public const string ExeName = "LiquidGlass.exe";
        public const string UninstallKey = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\LiquidGlassWindows";
        public static readonly string Shortcut = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms), "Liquid Glass.lnk");
        public static string Version => FileVersionInfo.GetVersionInfo(Program.ExePath).ProductVersion;

        public static void Run(Options o, Reporter r)
        {
            r.Write($"Liquid Glass {Version}, Windows {Environment.OSVersion.Version}");
            if (Environment.OSVersion.Version.Build < 22000)
                throw new NotSupportedException(L("Liquid Glass needs Windows 11.", "Для Liquid Glass нужна Windows 11."));
            WarnAboutOtherAccount(r);

            var dir = State.InstallDir ?? DefaultDir;
            // Downloads go to a folder that only admins can write to.
            var downloads = Path.Combine(dir, "download");
            Directory.CreateDirectory(downloads);
            string[] explorerDlls;
            try
            {
                var wh = InstallWindhawk(r, downloads);
                explorerDlls = InstallMods(r, wh, downloads);
            }
            finally { Files.Delete(downloads); }

            ExplorerBlurMica.Unregister(dir);
            SetWindowsLook(o, r);
            InstallProgram(o, r, dir);
            RestartShell(r, explorerDlls);

            if (!Files.Delete(Path.Combine(dir, "ExplorerBlurMica"))) r.Warn(StillInUse(Path.Combine(dir, "ExplorerBlurMica")));
            if (ExplorerBlurMica.IsRegistered)
                r.Warn(L("Another copy of ExplorerBlurMica is registered: remove it, or File Explorer can get a black command bar.", "Зарегистрирована другая копия ExplorerBlurMica: удалите её, иначе панель команд Проводника может стать чёрной."));
            if (Native.EnergySaverOn)
                r.Warn(L("Energy saver is on: Windows switches transparency off until you turn it off.", "Включена экономия энергии: пока она работает, Windows отключает прозрачность."));
            if (Shell.SmartAppControl == 1)
                r.Warn(L("Smart App Control is on and may block the mods.", "Включён Smart App Control («Интеллектуальное управление приложениями»): он может блокировать моды."));
            TrayTask.Start();
            r.Ok(L("tray icon started", "значок в трее запущен"));
        }

        public static string StillInUse(string path) => L("still in use, delete it after a restart: ", "ещё занято, удалите после перезагрузки: ") + path;

        // With another account's password in the admin prompt, the theme, the taskbar
        // settings and the tray icon go to that account.
        static void WarnAboutOtherAccount(Reporter r)
        {
            if (SignedInUser() is string user && !user.Equals(CurrentUser, StringComparison.OrdinalIgnoreCase))
                r.Warn(L("Running under another account: the theme and the tray icon will be set up for it, not for the signed-in user.", "Установка идёт от другой учётной записи: тема и значок в трее настроятся для неё, а не для вошедшего пользователя."));
        }
        public static string CurrentUser => Environment.UserDomainName + "\\" + Environment.UserName;
        public static string SignedInUser()
        {
            using (var q = new ManagementObjectSearcher("SELECT UserName FROM Win32_ComputerSystem"))
            using (var rows = q.Get())
                return rows.Cast<ManagementObject>().Select(x => x["UserName"] as string).FirstOrDefault(x => !string.IsNullOrEmpty(x));
        }

        // Downloads a file and refuses it unless its SHA-256 matches. A server can fail
        // for a moment: three attempts before giving up.
        static string Download(Reporter r, string url, string file, string sha256)
        {
            for (var i = 1; ; i++)
            {
                try
                {
                    var q = (HttpWebRequest)WebRequest.Create(url);
                    q.UserAgent = "LiquidGlassWindows";
                    q.Timeout = 30000; q.ReadWriteTimeout = 60000;
                    using (var a = q.GetResponse())
                    using (var from = a.GetResponseStream())
                    using (var to = File.Create(file))
                    {
                        var buffer = new byte[1 << 16];
                        long done = 0;
                        for (int n; (n = from.Read(buffer, 0, buffer.Length)) > 0;)
                        {
                            to.Write(buffer, 0, n);
                            done += n;
                            if (a.ContentLength > 0) r.Progress((int)(done * 100 / a.ContentLength));
                        }
                        if (a.ContentLength > 0 && done != a.ContentLength) throw new IOException("incomplete download");
                    }
                    break;
                }
                catch (Exception e) when (e is WebException || e is IOException)
                {
                    if (i == 3) throw new IOException(L($"Could not download {url}. {e.Message}", $"Не удалось скачать {url}. {e.Message}"), e);
                    r.Ok(L("the download failed, trying again...", "не удалось скачать, пробую ещё раз..."));
                    Thread.Sleep(5000 * i);
                }
                finally { r.Progress(-1); }
            }
            if (sha256 != null && !Files.Matches(file, sha256))
                throw new InvalidDataException(L("Checksum mismatch for ", "Контрольная сумма не совпала: ") + url);
            return file;
        }

        static Windhawk InstallWindhawk(Reporter r, string downloads)
        {
            r.Step("Windhawk");
            var wh = Windhawk.Find();
            if (wh != null) r.Ok(L("already installed: ", "уже установлен: ") + wh.InstallDir);
            else
            {
                var app = (Dictionary<string, object>)((Dictionary<string, object>)Json.Resource("apps.json"))["windhawk"];
                r.Ok(L($"downloading Windhawk {app["version"]}...", $"скачиваю Windhawk {app["version"]}..."));
                var setup = Download(r, (string)app["url"], Path.Combine(downloads, "windhawk_setup.exe"), (string)app["sha256"]);
                r.Ok(L("installing...", "устанавливаю..."));
                int code;
                using (var p = Process.Start(new ProcessStartInfo(setup, "/S /STANDARD") { UseShellExecute = false })) { p.WaitForExit(); code = p.ExitCode; }
                for (var i = 0; i < 60 && (wh = Windhawk.Find()) == null; i++) Thread.Sleep(1000);
                if (wh == null) throw new InvalidOperationException(L($"Windhawk setup finished with code {code} but Windhawk was not found.", $"Установщик Windhawk завершился с кодом {code}, но Windhawk не найден."));
                r.Ok(L("installed", "установлен"));
            }
            if (Windhawk.ServiceStatus() == "Stopped")
                using (var s = new ServiceController("Windhawk")) s.Start();
            return wh;
        }

        // Returns the DLLs that Explorer has to load.
        static string[] InstallMods(Reporter r, Windhawk wh, string downloads)
        {
            r.Step(L("Windhawk mods", "Моды Windhawk"));
            Directory.CreateDirectory(wh.ModsDir);
            Directory.CreateDirectory(wh.SourceDir);
            // Runtime libraries the ready-made mods need; Windhawk copies them from its
            // compiler folder when it installs a mod itself.
            var bin = Path.Combine(wh.Compiler, @"x86_64-w64-mingw32\bin");
            foreach (var (from, to) in new[] { ("libc++.dll", "libc++.whl"), ("libunwind.dll", "libunwind.whl"), ("windhawk-mod-shim.dll", "windhawk-mod-shim.dll") })
                if (!File.Exists(Path.Combine(wh.ModsDir, to)) && File.Exists(Path.Combine(bin, from)))
                    File.Copy(Path.Combine(bin, from), Path.Combine(wh.ModsDir, to));

            var explorerDlls = new List<string>();
            var installed = new List<Mod>();
            foreach (var mod in Mods.All)
            {
                if (!mod.Supported)
                {
                    using (var k = wh.OpenMod(mod.Id, true))
                        if (k != null) { Windhawk.SetDisabled(k, true); Windhawk.Stamp(k); }
                    r.Warn(L($"{mod.Id}: skipped, needs Windows 11 22H2 or newer", $"{mod.Id}: пропущен, нужна Windows 11 22H2 или новее"));
                    continue;
                }
                var dll = InstallMod(r, wh, mod, downloads);
                if (mod.Include == "explorer.exe") explorerDlls.Add(dll);
                installed.Add(mod);
                r.Ok($"{mod.Id} {mod.Version}");
            }
            wh.EditProfile(list =>
            {
                foreach (var mod in installed)
                {
                    if (!(list.TryGetValue(mod.Id, out var e) && e is Dictionary<string, object> entry)) list[mod.Id] = entry = new Dictionary<string, object>();
                    entry["version"] = mod.Version;
                }
            }, create: true);
            return explorerDlls.ToArray();
        }

        static string InstallMod(Reporter r, Windhawk wh, Mod mod, string downloads)
        {
            var url = $"https://mods.windhawk.net/mods/{mod.Id}/{mod.Version}";
            using (var k = Registry.LocalMachine.CreateSubKey(wh.ModsKey + "\\" + mod.Id))
            {
                // Reuse the installed file when it is exactly this version.
                var dll = k.GetValue("LibraryFileName") as string;
                if (string.IsNullOrEmpty(dll) || !Files.Matches(Path.Combine(wh.ModsDir, dll), mod.Sha256))
                {
                    var file = Download(r, url + "_64.dll", Path.Combine(downloads, mod.Id + ".dll"), mod.Sha256);
                    dll = $"{mod.Id}_{mod.Version}_{new Random().Next(100000, 999999)}.dll";
                    File.Copy(file, Path.Combine(wh.ModsDir, dll));
                }
                var source = Path.Combine(wh.SourceDir, mod.Id + ".wh.cpp");
                if (!File.Exists(source) || !HasLine(source, "version", mod.Version))
                {
                    var file = Download(r, url + ".wh.cpp", Path.Combine(downloads, mod.Id + ".wh.cpp"), null);
                    if (!HasLine(file, "id", mod.Id)) throw new InvalidDataException(L("Unexpected source of the mod ", "Неожиданный исходник мода ") + mod.Id);
                    File.Copy(file, source, true);
                }

                Windhawk.SetDisabled(k, true);
                k.SetValue("LibraryFileName", dll);
                k.SetValue("Include", mod.Include);
                k.SetValue("Exclude", mod.Exclude);
                k.SetValue("Architecture", mod.Architecture);
                k.SetValue("Version", mod.Version);
                k.DeleteSubKeyTree("Settings", false);
                using (var s = k.CreateSubKey("Settings"))
                    foreach (var x in mod.Settings)
                        if (x.Value is int n) s.SetValue(x.Key, n, RegistryValueKind.DWord);
                        else s.SetValue(x.Key, (string)x.Value, RegistryValueKind.String);
                Windhawk.Stamp(k);
                Windhawk.SetDisabled(k, false);
                return dll;
            }
        }

        // Does the header of a mod's source have the line "// @name value"?
        static bool HasLine(string file, string name, string value) =>
            Regex.IsMatch(File.ReadAllText(file), $@"(?m)^// @{name}\s+{Regex.Escape(value)}\s*$");

        static void SetWindowsLook(Options o, Reporter r)
        {
            r.Step(L("Windows settings", "Настройки Windows"));
            const string cv = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\";
            Registry.SetValue(cv + @"Themes\Personalize", "AppsUseLightTheme", 0);
            Registry.SetValue(cv + @"Themes\Personalize", "SystemUsesLightTheme", 0);
            Registry.SetValue(cv + @"Themes\Personalize", "EnableTransparency", 1);
            Registry.SetValue(cv + @"Explorer\Advanced", "TaskbarAl", 1);
            r.Ok(L("dark theme, transparency, centred taskbar", "тёмная тема, прозрачность, панель задач по центру"));
            if (o.KeepTaskbar || !(Registry.GetValue(cv + @"Explorer\StuckRects3", "Settings", null) is byte[] b) || b.Length < 9) return;
            b[8] |= 1;
            Registry.SetValue(cv + @"Explorer\StuckRects3", "Settings", b, RegistryValueKind.Binary);
            r.Ok(L("taskbar auto-hide on", "автоскрытие панели задач включено"));
        }

        static void InstallProgram(Options o, Reporter r, string dir)
        {
            r.Step(L("Tray icon", "Значок в трее"));
            TrayTask.StopIcon();
            // Script folders of the versions before 2.0.
            foreach (var old in new[] { "app", "scripts", "config" }) Files.Delete(Path.Combine(dir, old));
            var exe = Path.Combine(dir, ExeName);
            if (!Path.GetFullPath(Program.ExePath).Equals(Path.GetFullPath(exe), StringComparison.OrdinalIgnoreCase))
            {
                if (File.Exists(exe) && !Files.Delete(exe)) Files.MoveAway(exe);
                // Written as bytes: a file copy would keep the "downloaded from the internet" mark.
                File.WriteAllBytes(exe, File.ReadAllBytes(Program.ExePath));
            }
            TrayTask.Register(exe);

            // Start menu entry that brings the icon back without a UAC prompt.
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true));
            var link = shell.CreateShortcut(Shortcut);
            link.TargetPath = exe;
            link.Arguments = "/start";
            link.WindowStyle = 1;
            link.IconLocation = exe + ",0";
            link.Save();

            using (var k = Registry.LocalMachine.CreateSubKey(State.Key))
            {
                if (o.Lang != null) k.SetValue("Lang", o.Lang);
                k.SetValue("InstallDir", dir);
                k.DeleteValue("Enabled", false);
            }
            // The entry in Settings > Apps.
            using (var k = Registry.LocalMachine.CreateSubKey(UninstallKey))
            {
                k.SetValue("DisplayName", "Liquid Glass");
                k.SetValue("DisplayVersion", Version);
                k.SetValue("DisplayIcon", exe);
                k.SetValue("Publisher", Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyCompanyAttribute>().Company);
                k.SetValue("URLInfoAbout", "https://github.com/platonix13/liquid-glass-windows");
                k.SetValue("InstallLocation", dir);
                k.SetValue("UninstallString", $"\"{exe}\" /uninstall");
                k.SetValue("QuietUninstallString", $"\"{exe}\" /uninstall /silent");
                k.SetValue("EstimatedSize", (int)(new FileInfo(exe).Length / 1024), RegistryValueKind.DWord);
                k.SetValue("NoModify", 1, RegistryValueKind.DWord);
                k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            }
            r.Ok(L("installed to ", "установлено в ") + dir);
        }

        // Menus and flyouts that are already in memory keep the old look, so Explorer and
        // the shell hosts start again with every style loaded (no reboot needed).
        static void RestartShell(Reporter r, string[] dlls)
        {
            r.Step(L("Restarting Explorer", "Перезапуск Проводника"));
            r.Ok(L("the taskbar disappears for a moment", "панель задач ненадолго исчезнет"));
            Shell.RestartExplorer();
            Shell.StopHosts();
            var missing = Shell.WaitForModules(dlls);
            if (missing.Length > 0)
            {
                // A freshly installed Windhawk may not have been ready yet.
                r.Ok(L("the mods are not loaded yet, restarting Windhawk...", "моды ещё не загрузились, перезапускаю Windhawk..."));
                Windhawk.RestartService();
                Shell.RestartExplorer();
                Shell.StopHosts();
                missing = Shell.WaitForModules(dlls);
            }
            if (missing.Length > 0) r.Warn(L("Explorer did not load: ", "Проводник не загрузил: ") + string.Join(", ", missing));
            else if (dlls.Length > 0) r.Ok(L("the Explorer mods are loaded", "моды Проводника загружены"));
        }
    }
}
