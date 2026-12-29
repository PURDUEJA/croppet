using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

// Without this, Windows treats the app as written for .NET 4.0 and blurs it on high-resolution screens.
[assembly: TargetFramework(".NETFramework,Version=v4.7.2", FrameworkDisplayName = ".NET Framework 4.7.2")]
// Load Windows' own libraries from System32 only, never from the folder the app was started in.
[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]

namespace Croppet
{
    /// <summary>The Windows calls that .NET has no wrapper for.</summary>
    internal static class Native
    {
        [StructLayout(LayoutKind.Sequential)]
        internal struct RECT { public int Left, Top, Right, Bottom; }

        [StructLayout(LayoutKind.Sequential)]
        private struct POINT { public int X, Y; }

        internal const int WM_HOTKEY = 0x0312;

        [DllImport("user32.dll", SetLastError = true)]
        internal static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);
        [DllImport("user32.dll")]
        internal static extern bool UnregisterHotKey(IntPtr window, int id);
        [DllImport("user32.dll")]
        internal static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        internal static extern bool SetForegroundWindow(IntPtr window);
        [DllImport("user32.dll")]
        internal static extern bool AllowSetForegroundWindow(int process);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        internal static extern uint MapVirtualKey(uint code, uint type);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        internal static extern IntPtr FindWindow(string className, string title);
        [DllImport("user32.dll")]
        internal static extern bool GetWindowRect(IntPtr window, out RECT rect);
        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int key);
        [DllImport("user32.dll")]
        internal static extern bool DestroyIcon(IntPtr icon);
        [DllImport("user32.dll")]
        private static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
        [DllImport("user32.dll")]
        private static extern int GetWindowLong(IntPtr window, int index);
        [DllImport("user32.dll")]
        private static extern int SetWindowLong(IntPtr window, int index, int value);
        [DllImport("user32.dll")]
        private static extern IntPtr GetDC(IntPtr window);
        [DllImport("user32.dll")]
        private static extern int ReleaseDC(IntPtr window, IntPtr dc);
        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateCompatibleDC(IntPtr dc);
        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateCompatibleBitmap(IntPtr dc, int width, int height);
        [DllImport("gdi32.dll")]
        private static extern IntPtr SelectObject(IntPtr dc, IntPtr item);
        [DllImport("gdi32.dll", SetLastError = true)]
        private static extern bool BitBlt(IntPtr to, int x, int y, int width, int height, IntPtr from, int fromX, int fromY, uint operation);
        [DllImport("gdi32.dll")]
        private static extern bool DeleteDC(IntPtr dc);
        [DllImport("gdi32.dll")]
        private static extern bool DeleteObject(IntPtr item);
        [DllImport("user32.dll")]
        private static extern IntPtr MonitorFromPoint(POINT point, uint otherwise);
        [DllImport("shcore.dll")]
        private static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint x, out uint y);
        [DllImport("dwmapi.dll")]
        internal static extern int DwmFlush();
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

        /// <summary>The scale of the screen at a point: 1.5 when it is set to 150%.</summary>
        internal static double ScaleAt(int x, int y)
        {
            const uint nearest = 2;
            uint across, down;
            return GetDpiForMonitor(MonitorFromPoint(new POINT { X = x, Y = y }, nearest), 0, out across, out down) == 0 ? across / 96.0 : 1;
        }

        /// <summary>A picture of part of the desktop, in real pixels, without the mouse pointer.</summary>
        internal static BitmapSource Picture(Int32Rect area)
        {
            IntPtr screen = GetDC(IntPtr.Zero), memory = IntPtr.Zero, bitmap = IntPtr.Zero;
            try
            {
                memory = CreateCompatibleDC(screen);
                bitmap = CreateCompatibleBitmap(screen, area.Width, area.Height);
                if (memory == IntPtr.Zero || bitmap == IntPtr.Zero) throw new InvalidOperationException("Not enough memory to capture the screen.");
                var old = SelectObject(memory, bitmap);
                const uint copy = 0x00CC0020;
                bool copied = BitBlt(memory, 0, 0, area.Width, area.Height, screen, area.X, area.Y, copy);
                int error = Marshal.GetLastWin32Error();
                SelectObject(memory, old);
                if (!copied) throw new Win32Exception(error);
                var source = Imaging.CreateBitmapSourceFromHBitmap(bitmap, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
                // Drops the unused fourth byte of each pixel, which could otherwise be read as see-through.
                var opaque = new CachedBitmap(new FormatConvertedBitmap(source, PixelFormats.Bgr32, null, 0),
                                              BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
                opaque.Freeze();
                return opaque;
            }
            finally
            {
                if (bitmap != IntPtr.Zero) DeleteObject(bitmap);
                if (memory != IntPtr.Zero) DeleteDC(memory);
                ReleaseDC(IntPtr.Zero, screen);
            }
        }

        internal static bool IsMouseDown { get { return GetAsyncKeyState(1) < 0 || GetAsyncKeyState(2) < 0; } }

        /// <summary>Places a window above everything else, in real pixels.</summary>
        internal static void Place(IntPtr window, int x, int y, int width, int height)
        {
            const uint noActivate = 0x0010;
            SetWindowPos(window, new IntPtr(-1), x, y, width, height, noActivate);
        }

        internal static void Move(IntPtr window, int x, int y)
        {
            const uint noSize = 0x0001, noActivate = 0x0010;
            SetWindowPos(window, new IntPtr(-1), x, y, 0, 0, noSize | noActivate);
        }

        /// <summary>Makes a see-through window ignore the mouse and never take the keyboard.</summary>
        internal static void LetClicksThrough(IntPtr window)
        {
            const int extendedStyle = -20, transparent = 0x20, noActivate = 0x08000000;
            SetWindowLong(window, extendedStyle, GetWindowLong(window, extendedStyle) | transparent | noActivate);
        }

        /// <summary>Gives a window a dark title bar to go with a dark page. Older versions of Windows 10 ignore this.</summary>
        internal static void DarkenTitle(IntPtr window, bool dark)
        {
            int on = dark ? 1 : 0;
            DwmSetWindowAttribute(window, 20, ref on, 4);
        }

        /// <summary>Leaves a window out of Alt+Tab, and turns off opening animations and rounded corners.</summary>
        internal static void MakePlain(IntPtr window)
        {
            const int extendedStyle = -20, toolWindow = 0x80;
            SetWindowLong(window, extendedStyle, GetWindowLong(window, extendedStyle) | toolWindow);
            int on = 1;
            DwmSetWindowAttribute(window, 3, ref on, 4);   // No animation.
            DwmSetWindowAttribute(window, 33, ref on, 4);  // Square corners. Windows 10 ignores this.
        }
    }
}
