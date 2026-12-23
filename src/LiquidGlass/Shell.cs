using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Management;
using System.Security;
using System.Security.Principal;
using System.Threading;
using Microsoft.Win32;

namespace LiquidGlass
{
    // Explorer and the processes that draw the menus and flyouts.
    static class Shell
    {
        static readonly string Explorer = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");

        // Opens a program or a file as the signed-in user, without admin rights.
        public static void OpenUnelevated(string path) => Process.Start(new ProcessStartInfo(Explorer, "\"" + path + "\"") { UseShellExecute = false })?.Dispose();

        public static void RestartExplorer()
        {
            Kill("explorer");
            // Windows starts Explorer again by itself; started here only if it did not.
            for (var i = 0; i < 40 && !IsRunning("explorer"); i++) Thread.Sleep(250);
            if (!IsRunning("explorer")) Process.Start(new ProcessStartInfo(Explorer) { UseShellExecute = false })?.Dispose();
        }

        // Closes the Start menu, search and flyout hosts; Windows starts them again when needed.
        public static void StopHosts()
        {
            foreach (var n in new[] { "StartMenuExperienceHost", "ShellExperienceHost", "SearchHost", "ShellHost" }) Kill(n);
        }

        public static bool IsRunning(string name) => Each(name, p => true).Any();

        static void Kill(string name) => Each(name, p => { p.Kill(); return p.WaitForExit(10000); });

        // File names of the DLLs loaded in all processes with this name (needs admin rights).
        public static HashSet<string> LoadedModules(string process) => new HashSet<string>(
            Each(process, p => p.Modules.Cast<ProcessModule>().Select(m => m.ModuleName).ToArray()).SelectMany(x => x), StringComparer.OrdinalIgnoreCase);

        // Waits until Explorer has loaded all these DLLs. Returns the ones still missing.
        public static string[] WaitForModules(IEnumerable<string> dlls, int seconds = 20)
        {
            var until = DateTime.UtcNow.AddSeconds(seconds);
            while (true)
            {
                var loaded = LoadedModules("explorer");
                var missing = dlls.Where(d => !loaded.Contains(d)).ToArray();
                if (missing.Length == 0 || DateTime.UtcNow > until) return missing;
                Thread.Sleep(1000);
            }
        }

        // Runs something for every process with this name; one that ends in the meantime is left out.
        static List<T> Each<T>(string name, Func<Process, T> f)
        {
            var list = new List<T>();
            foreach (var p in Process.GetProcessesByName(name))
                using (p)
                    try { list.Add(f(p)); }
                    catch (Exception e) when (e is Win32Exception || e is InvalidOperationException) { }
            return list;
        }

        // Smart App Control: 0 off, 1 on, 2 evaluation, null when Windows does not have it.
        public static int? SmartAppControl =>
            Registry.GetValue(@"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\CI\Policy", "VerifiedAndReputablePolicyState", null) as int?;
    }

    // ExplorerBlurMica made File Explorer glass in the first versions. With File Explorer
    // Styler it makes the command bar black on current builds, so it is only removed now.
    static class ExplorerBlurMica
    {
        public static bool IsRegistered
        {
            get { using (var k = Registry.ClassesRoot.OpenSubKey(@"CLSID\{887D3A6A-502E-4AF5-9CE6-D515E12AFE89}")) return k != null; }
        }

        public static void Unregister(string installDir)
        {
            var dll = Path.Combine(installDir, @"ExplorerBlurMica\ExplorerBlurMica.dll");
            if (!File.Exists(dll)) return;
            using (var p = Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "regsvr32.exe"), "/s /u \"" + dll + "\"") { UseShellExecute = false }))
            {
                p.WaitForExit();
                if (p.ExitCode != 0) throw new InvalidOperationException("regsvr32 /u ExplorerBlurMica.dll: " + p.ExitCode);
            }
        }
    }

    // The scheduled task that starts the tray icon at sign-in with admin rights,
    // so that switching never shows a UAC prompt.
    static class TrayTask
    {
        const string Name = "LiquidGlassWindows";

        static dynamic Folder()
        {
            dynamic service = Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service", true));
            service.Connect();
            return service.GetFolder("\\");
        }

        public static void Register(string exe)
        {
            string sid;
            using (var id = WindowsIdentity.GetCurrent()) sid = id.User.Value;
            var xml = $@"<Task version=""1.3"" xmlns=""http://schemas.microsoft.com/windows/2004/02/mit/task"">
  <RegistrationInfo><Description>Liquid Glass tray icon: switches the Windhawk mods on and off.</Description></RegistrationInfo>
  <Triggers><LogonTrigger><UserId>{sid}</UserId></LogonTrigger></Triggers>
  <Principals><Principal id=""Author""><UserId>{sid}</UserId><LogonType>InteractiveToken</LogonType><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
  </Settings>
  <Actions Context=""Author""><Exec><Command>{SecurityElement.Escape(exe)}</Command><Arguments>/tray</Arguments></Exec></Actions>
</Task>";
            // 6 = create or update, 3 = interactive token. The user may start the task, only admins may change it.
            Folder().RegisterTask(Name, xml, 6, null, null, 3, $"D:(A;;FA;;;BA)(A;;FA;;;SY)(A;;GRGX;;;{sid})");
        }

        public static void Start() => Folder().GetTask(Name).Run(null);

        // Ready, Running, Disabled..., or null when there is no task.
        public static string Status()
        {
            try
            {
                int s = Folder().GetTask(Name).State;
                return s == 4 ? "Running" : s == 3 ? "Ready" : s == 1 ? "Disabled" : s.ToString();
            }
            catch (FileNotFoundException) { return null; }
        }

        public static void Delete()
        {
            try { Folder().DeleteTask(Name, 0); } catch (FileNotFoundException) { }
        }

        // Processes of the tray icon; earlier versions ran it in PowerShell.
        public static List<int> Processes()
        {
            var ids = new List<int>();
            using (var q = new ManagementObjectSearcher("SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name = 'powershell.exe' OR Name = 'LiquidGlass.exe'"))
            using (var rows = q.Get())
                foreach (ManagementObject o in rows)
                    using (o)
                    {
                        var line = o["CommandLine"] as string ?? "";
                        if (line.Contains("LiquidGlass.ps1") || line.TrimEnd().EndsWith("/tray")) ids.Add((int)(uint)o["ProcessId"]);
                    }
            return ids;
        }

        public static void StopIcon()
        {
            foreach (var id in Processes())
                try { using (var p = Process.GetProcessById(id)) { p.Kill(); p.WaitForExit(10000); } }
                catch (Exception e) when (e is ArgumentException || e is InvalidOperationException || e is Win32Exception) { }
        }
    }
}
