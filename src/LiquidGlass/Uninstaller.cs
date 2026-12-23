using System.Collections.Generic;
using System.IO;
using System.Threading;
using Microsoft.Win32;
using static LiquidGlass.Text;

namespace LiquidGlass
{
    // Switches the mods off (or deletes them with /remove-mods) and removes the tray icon,
    // its task, the Start menu entry and the program. Windhawk itself stays installed.
    static class Uninstaller
    {
        public static void Run(Options o, Reporter r)
        {
            var dir = State.InstallDir;
            var wh = Windhawk.Find();
            var installed = new List<string>();
            r.Step(L("Switching the mods off", "Выключаю моды"));
            if (wh != null)
                foreach (var mod in Mods.All)
                    using (var k = wh.OpenMod(mod.Id, true))
                    {
                        if (k == null) continue;
                        Windhawk.SetDisabled(k, true);
                        Windhawk.Stamp(k);
                        installed.Add(mod.Id);
                        r.Ok(mod.Id);
                    }

            r.Step(L("Removing the tray icon", "Убираю значок из трея"));
            TrayTask.StopIcon();
            TrayTask.Delete();
            Files.Delete(Installer.Shortcut);
            if (dir != null) ExplorerBlurMica.Unregister(dir);

            // Let Windhawk unload the mods, then restart the shell: after that no DLL is in use.
            r.Step(L("Restarting Explorer", "Перезапуск Проводника"));
            Thread.Sleep(2000);
            Shell.RestartExplorer();
            Shell.StopHosts();
            Thread.Sleep(2000);

            if (o.RemoveMods && installed.Count > 0)
            {
                r.Step(L("Deleting the mods", "Удаляю моды"));
                foreach (var id in installed)
                {
                    string dll;
                    using (var k = wh.OpenMod(id, false)) dll = k.GetValue("LibraryFileName") as string;
                    Registry.LocalMachine.DeleteSubKeyTree(wh.ModsKey + "\\" + id, false);
                    if (!string.IsNullOrEmpty(dll)) Delete(r, Path.Combine(wh.ModsDir, dll));
                    Delete(r, Path.Combine(wh.SourceDir, id + ".wh.cpp"));
                    r.Ok(id);
                }
                wh.EditProfile(list => installed.ForEach(id => list.Remove(id)), create: false);
            }

            if (dir != null)
            {
                // When started from Settings > Apps, this very program is in the folder.
                var exe = Path.Combine(dir, Installer.ExeName);
                if (Program.ExePath.Equals(exe, System.StringComparison.OrdinalIgnoreCase)) Files.MoveAway(exe);
                Delete(r, dir);
            }
            Registry.LocalMachine.DeleteSubKeyTree(Installer.UninstallKey, false);
            // Last, so that a second run still knows the folder if something above failed.
            Registry.LocalMachine.DeleteSubKeyTree(State.Key, false);
        }

        static void Delete(Reporter r, string path) { if (!Files.Delete(path)) r.Warn(Installer.StillInUse(path)); }
    }
}
