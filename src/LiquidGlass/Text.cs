using System.Globalization;
using Microsoft.Win32;

namespace LiquidGlass
{
    // Russian on a Russian Windows, English otherwise. A language picked in the
    // setup window (or with /lang) is kept for the tray menu.
    static class Text
    {
        public static string Lang = Saved ?? (CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ru" ? "ru" : "en");

        static string Saved
        {
            get
            {
                var s = Registry.GetValue(State.FullKey, "Lang", null) as string;
                return s == "en" || s == "ru" ? s : null;
            }
        }

        public static string L(string en, string ru) => Lang == "ru" ? ru : en;
    }

    // Machine-wide state (HKLM, so only a program with admin rights can change it).
    static class State
    {
        public const string Key = @"SOFTWARE\LiquidGlassWindows";
        public const string FullKey = @"HKEY_LOCAL_MACHINE\" + Key;
        public static string InstallDir => Registry.GetValue(FullKey, "InstallDir", null) as string;
    }
}
