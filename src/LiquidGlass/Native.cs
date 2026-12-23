using System;
using System.Runtime.InteropServices;

namespace LiquidGlass
{
    static class Native
    {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        public static extern bool MoveFileEx(string from, string to, int flags);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern uint RegisterWindowMessage(string name);
        [DllImport("user32.dll")]
        public static extern bool ChangeWindowMessageFilter(uint message, uint flag);
        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        public static extern int SetWindowTheme(IntPtr window, string app, string ids);

        [StructLayout(LayoutKind.Sequential)]
        struct PowerStatus { public byte AcLine, BatteryFlag, BatteryPercent, SaverOn; public int LifeTime, FullLifeTime; }
        [DllImport("kernel32.dll")]
        static extern bool GetSystemPowerStatus(out PowerStatus s);

        // Energy saver switches the transparency effects of Windows off.
        public static bool EnergySaverOn => GetSystemPowerStatus(out var s) && s.SaverOn == 1;
    }
}
