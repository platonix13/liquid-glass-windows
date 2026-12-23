using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using Microsoft.Win32;
using static LiquidGlass.Text;

namespace LiquidGlass
{
    // Where the installed Windhawk keeps its files; read from windhawk.ini next to windhawk.exe.
    sealed class Windhawk
    {
        public string InstallDir, Exe, ModsDir, SourceDir, Profile, Compiler, ModsKey;

        public static Windhawk Find()
        {
            string dir = null;
            foreach (var root in new[] { @"SOFTWARE\WOW6432Node", "SOFTWARE" })
                dir = dir ?? (Registry.GetValue($@"HKEY_LOCAL_MACHINE\{root}\Microsoft\Windows\CurrentVersion\Uninstall\Windhawk", "InstallLocation", null) as string)?.Trim('"');
            if (string.IsNullOrEmpty(dir) || !File.Exists(Path.Combine(dir, "windhawk.exe")) || !File.Exists(Path.Combine(dir, "windhawk.ini"))) return null;

            var ini = File.ReadAllText(Path.Combine(dir, "windhawk.ini"), Encoding.Default);
            string Read(string name, string otherwise)
            {
                var m = Regex.Match(ini, "(?m)^" + name + @"=(.+?)\s*$");
                return m.Success ? m.Groups[1].Value : otherwise;
            }
            var data = Path.Combine(dir, Environment.ExpandEnvironmentVariables(Read("AppDataPath", @"%ProgramData%\Windhawk")));
            return new Windhawk
            {
                InstallDir = dir,
                Exe = Path.Combine(dir, "windhawk.exe"),
                ModsDir = Path.Combine(data, @"Engine\Mods\64"),
                SourceDir = Path.Combine(data, "ModsSource"),
                Profile = Path.Combine(data, "userprofile.json"),
                Compiler = Path.Combine(dir, Read("CompilerPath", "Compiler")),
                ModsKey = Regex.Replace(Read("RegistryKey", @"HKLM\SOFTWARE\Windhawk"), @"^HKLM\\", "") + @"\Engine\Mods"
            };
        }

        public RegistryKey OpenMod(string id, bool writable) => Registry.LocalMachine.OpenSubKey(ModsKey + "\\" + id, writable);

        // Tells the running Windhawk engines that the configuration of a mod changed.
        public static void Stamp(RegistryKey mod) =>
            mod.SetValue("SettingsChangeTime", (int)DateTimeOffset.UtcNow.ToUnixTimeSeconds(), RegistryValueKind.DWord);

        public static void SetDisabled(RegistryKey mod, bool disabled) => mod.SetValue("Disabled", disabled ? 1 : 0, RegistryValueKind.DWord);

        // Changes the "mods" part of the list that the Windhawk window shows.
        public void EditProfile(Action<Dictionary<string, object>> edit, bool create)
        {
            if (!File.Exists(Profile)) return;
            if (!(Json.Parse(File.ReadAllText(Profile)) is Dictionary<string, object> p)) return;
            if (!p.TryGetValue("mods", out var mods) || !(mods is Dictionary<string, object>))
            {
                if (!create) return;
                p["mods"] = new Dictionary<string, object>();
            }
            edit((Dictionary<string, object>)p["mods"]);
            File.WriteAllText(Profile, Json.Write(p));   // UTF-8 without a BOM
        }

        // Restarts the service, but never waits for it longer than half a minute.
        public static void RestartService()
        {
            try
            {
                using (var s = new ServiceController("Windhawk"))
                {
                    if (s.Status != ServiceControllerStatus.Stopped) { s.Stop(); s.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(15)); }
                    s.Start(); s.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(15));
                }
            }
            catch (Exception e) when (IsServiceError(e)) { }
        }

        public static string ServiceStatus()
        {
            try { using (var s = new ServiceController("Windhawk")) return s.Status.ToString(); }
            catch (Exception e) when (IsServiceError(e)) { return "missing"; }
        }

        static bool IsServiceError(Exception e) => e is InvalidOperationException || e is System.ServiceProcess.TimeoutException;
    }

    sealed class Mod
    {
        public string Id, Version, Include, Exclude, Architecture, Sha256;
        public int MinBuild;

        // On 21H2 (build 22000) the taskbar mods can hide the app buttons, and File Explorer gets no glass.
        public bool Supported => Environment.OSVersion.Version.Build >= MinBuild;
        public Dictionary<string, object> Settings => (Dictionary<string, object>)Json.Resource("settings/" + Id + ".json");
    }

    static class Mods
    {
        public static readonly Mod[] All = ((IEnumerable)((Dictionary<string, object>)Json.Resource("mods.json"))["mods"])
            .Cast<Dictionary<string, object>>().Select(m => new Mod
            {
                Id = (string)m["id"], Version = (string)m["version"], Include = (string)m["include"], Exclude = (string)m["exclude"],
                Architecture = (string)m["architecture"], Sha256 = (string)m["sha256"], MinBuild = m.TryGetValue("minBuild", out var b) ? (int)b : 0
            }).ToArray();

        public static bool IsOn()
        {
            var wh = Windhawk.Find();
            if (wh == null) return false;
            foreach (var mod in All.Where(m => m.Supported))
                using (var k = wh.OpenMod(mod.Id, false))
                    if (k?.GetValue("Disabled") is int d && d == 0) return true;
            return false;
        }

        public static void Switch(bool on)
        {
            var wh = Windhawk.Find() ?? throw new InvalidOperationException(L("Windhawk is not installed.", "Windhawk не установлен."));
            foreach (var mod in All.Where(m => m.Supported))
                using (var k = wh.OpenMod(mod.Id, true))
                {
                    if (k == null) continue;
                    Windhawk.SetDisabled(k, !on);
                    Windhawk.Stamp(k);
                }
        }
    }

    static class Json
    {
        static JavaScriptSerializer Serializer => new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        public static object Parse(string text) => Serializer.DeserializeObject(text);
        public static string Write(object o) => Serializer.Serialize(o);

        // The files of the config folder are built into the program.
        public static object Resource(string name)
        {
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name) ?? throw new FileNotFoundException(name))
            using (var r = new StreamReader(s)) return Parse(r.ReadToEnd());
        }
    }

    static class Files
    {
        public static string Sha256(string path)
        {
            using (var h = SHA256.Create()) using (var f = File.OpenRead(path)) return BitConverter.ToString(h.ComputeHash(f)).Replace("-", "");
        }
        public static bool Matches(string path, string sha256) => File.Exists(path) && Sha256(path).Equals(sha256, StringComparison.OrdinalIgnoreCase);

        // Deletes a file or a folder. A DLL can stay in use for a few seconds, so it tries again.
        public static bool Delete(string path)
        {
            for (var i = 0; i < 5; i++)
            {
                try
                {
                    if (Directory.Exists(path)) Directory.Delete(path, true);
                    else if (File.Exists(path)) File.Delete(path);
                    return true;
                }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { System.Threading.Thread.Sleep(2000); }
            }
            return false;
        }

        // A running program cannot be deleted but can be moved: put it away until the next restart of Windows.
        public static bool MoveAway(string exe)
        {
            var away = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Temp", "LiquidGlass-" + Guid.NewGuid().ToString("N") + ".tmp");
            try { File.Move(exe, away); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { return false; }
            Native.MoveFileEx(away, null, 4);   // MOVEFILE_DELAY_UNTIL_REBOOT
            return true;
        }
    }
}
