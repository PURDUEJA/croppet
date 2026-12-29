using System;
using System.Collections.Generic;
using System.Drawing.Drawing2D;
using System.IO;
using System.Linq;
using System.Media;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

namespace Croppet
{
    internal static class Program
    {
        /// <summary>Starts without opening the dropdown. Used on startup.</summary>
        public const string Quietly = "--quiet";
        private const string Id = @"Local\io.github.purdueja.croppet";

        [STAThread]
        private static void Main(string[] options)
        {
            using (var running = new Mutex(false, Id))
            using (var open = new EventWaitHandle(false, EventResetMode.AutoReset, Id + ".open"))
            using (var quit = new EventWaitHandle(false, EventResetMode.AutoReset, Id + ".quit"))
            {
                bool isFirst = Claim(running, 0);
                // The installer uses these two before replacing or removing the app.
                if (options.Contains("--quit") || options.Contains("--uninstall"))
                {
                    if (!isFirst)
                    {
                        quit.Set();
                        isFirst = Claim(running, 5000);
                    }
                    if (options.Contains("--uninstall"))
                    {
                        Dropdown.OpenAtLogin = false;
                        Command.ForgetEverything();
                        CopiedGif.Clear();
                        Updates.Clear();
                    }
                }
                else if (isFirst)
                {
                    quit.Reset();
                    new App(open, quit, !options.Contains(Quietly)).Run();
                }
                else if (!options.Contains(Quietly))
                {
                    // Opening the app again shows the dropdown, in case the taskbar hides the icon.
                    const int anyProcess = -1;
                    Native.AllowSetForegroundWindow(anyProcess);
                    open.Set();
                }
                if (isFirst) running.ReleaseMutex();
            }
        }

        private static bool Claim(Mutex running, int milliseconds)
        {
            try
            {
                return running.WaitOne(milliseconds);
            }
            catch (AbandonedMutexException)  // The last run ended without cleaning up; the claim is ours.
            {
                return true;
            }
        }
    }

    internal sealed class App : Application
    {
        private readonly bool openDropdown;
        private readonly ToolState state = new ToolState();
        private readonly List<Overlay> overlays = new List<Overlay>();
        private Forms.NotifyIcon icon;
        private HotKey hotKey;
        private Dropdown dropdown;
        private HowToUse howToUse;
        private bool isCapturing, wasOpen;
        private IntPtr previousWindow;

        public App(WaitHandle open, WaitHandle quit, bool openDropdown)
        {
            this.openDropdown = openDropdown;
            ShutdownMode = ShutdownMode.OnExplicitShutdown;
            // The right-click menu appears at once, instead of with the fade set in Windows.
            Resources[SystemParameters.MenuPopupAnimationKey] = PopupAnimation.None;
            ThreadPool.RegisterWaitForSingleObject(open, (s, e) => Dispatcher.BeginInvoke(new Action(OpenAtIcon)), null, -1, false);
            ThreadPool.RegisterWaitForSingleObject(quit, (s, e) => Dispatcher.BeginInvoke(new Action(Shutdown)), null, -1, true);
        }

        protected override void OnStartup(StartupEventArgs e)
        {
            // Never leave a frozen picture stuck over the screen.
            DispatcherUnhandledException += (s, error) =>
            {
                error.Handled = true;
                CloseOverlays();
                Tell(error.Exception);
            };

            CopiedGif.Clear();
            Updates.Clear();
            hotKey = new HotKey(Capture);
            hotKey.Register();  // The dropdown says so if this failed.

            icon = new Forms.NotifyIcon { Text = "Croppet" };
            // Clicking the icon while the dropdown is open closes it before the click arrives, so note that first.
            icon.MouseDown += (s, click) => wasOpen = dropdown != null
                && (dropdown.IsVisible || DateTime.UtcNow - dropdown.ClosedAt < TimeSpan.FromSeconds(0.3));
            icon.MouseUp += (s, click) =>
            {
                if (wasOpen) CloseDropdown();
                else OpenDropdown(Forms.Cursor.Position);
                wasOpen = false;
            };
            DrawIcon();
            icon.Visible = true;

            SystemEvents.UserPreferenceChanged += ThemeChanged;
            SystemEvents.DisplaySettingsChanged += ScreensChanged;
            if (openDropdown) OpenAtIcon();
        }

        protected override void OnExit(ExitEventArgs e)
        {
            SystemEvents.UserPreferenceChanged -= ThemeChanged;
            SystemEvents.DisplaySettingsChanged -= ScreensChanged;
            CopiedGif.Finish();
            icon.Dispose();
            hotKey.Dispose();
        }

        private void ThemeChanged(object sender, UserPreferenceChangedEventArgs e) { Dispatcher.BeginInvoke(new Action(DrawIcon)); }

        // The frozen pictures no longer match once screens are added, removed or resized.
        private void ScreensChanged(object sender, EventArgs e)
        {
            Dispatcher.BeginInvoke(new Action(() =>
            {
                CloseOverlays();
                DrawIcon();
            }));
        }

        /// <summary>Square corner brackets, white or black to suit the taskbar.</summary>
        private void DrawIcon()
        {
            var old = icon.Icon;
            icon.Icon = TrayIcon(Forms.SystemInformation.SmallIconSize.Width, Look.TaskbarIsDark);
            if (old != null) Native.DestroyIcon(old.Handle);
        }

        /// <summary>The caller destroys the icon's handle when done.</summary>
        public static Drawing.Icon TrayIcon(int size, bool white)
        {
            using (var bitmap = new Drawing.Bitmap(size, size))
            using (var g = Drawing.Graphics.FromImage(bitmap))
            using (var pen = new Drawing.Pen(white ? Drawing.Color.White : Drawing.Color.Black, Math.Max(1.5f, size / 11f)))
            using (var corner = new GraphicsPath())
            {
                float half = size / 2f, edge = -half + pen.Width / 2 + size / 16f, arm = -size * 0.13f, round = size * 0.3f;
                corner.AddLine(edge, arm, edge, edge + round / 2);
                corner.AddArc(edge, edge, round, round, 180, 90);
                corner.AddLine(edge + round / 2, edge, arm, edge);
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TranslateTransform(half, half);
                for (int i = 0; i < 4; i++)
                {
                    g.DrawPath(pen, corner);
                    g.RotateTransform(90);
                }
                return Drawing.Icon.FromHandle(bitmap.GetHicon());
            }
        }

        // MARK: Dropdown

        /// <summary>Opens where the icon usually is: at the clock end of the taskbar.</summary>
        private void OpenAtIcon()
        {
            if (overlays.Count > 0) return;
            CloseDropdown();
            var area = Forms.Screen.PrimaryScreen.WorkingArea;
            OpenDropdown(new Drawing.Point(area.Right - 1, area.Bottom - 1));
        }

        private void OpenDropdown(Drawing.Point click)
        {
            if (overlays.Count > 0) return;
            dropdown = new Dropdown(hotKey, () => Capture(Command.Capture), OpenHowToUse, InstallUpdate, Shutdown, Look.AppsAreDark);
            dropdown.ShowUpdate(Updates.NewVersion);
            dropdown.Open(new Point(click.X, click.Y), FreeArea(Forms.Screen.FromPoint(click)));
            CheckForUpdate(dropdown);
        }

        /// <summary>Made afresh each time, because it names the current shortcuts.</summary>
        private void OpenHowToUse()
        {
            CloseDropdown();
            if (howToUse != null) howToUse.Close();
            howToUse = new HowToUse(Look.AppsAreDark);
            howToUse.Show();
            howToUse.Activate();
        }

        private static async void CheckForUpdate(Dropdown shown)
        {
            await Updates.Check();
            shown.ShowUpdate(Updates.NewVersion);
        }

        private async void InstallUpdate()
        {
            var installing = Updates.Install(Updates.NewVersion, () => isCapturing || overlays.Count > 0);
            dropdown.ShowUpdate(Updates.NewVersion);
            await installing;
            // Still here, so the installer did not get far enough to close this copy.
            dropdown.ShowUpdate(Updates.NewVersion);
        }

        private void CloseDropdown() { if (dropdown != null) dropdown.Dismiss(); }

        /// <summary>The part of a screen not covered by the taskbar, even when the taskbar is set to hide itself.</summary>
        private static Rect FreeArea(Forms.Screen screen)
        {
            var area = screen.WorkingArea;
            Native.RECT bar;
            if (area == screen.Bounds && Native.GetWindowRect(Native.FindWindow("Shell_TrayWnd", null), out bar))
            {
                var covered = Drawing.Rectangle.Intersect(area, Drawing.Rectangle.FromLTRB(bar.Left, bar.Top, bar.Right, bar.Bottom));
                if (covered.Width == area.Width && covered.Height < area.Height / 2)
                {
                    area.Height -= covered.Height;
                    if (covered.Top == area.Top) area.Y += covered.Height;
                }
            }
            return new Rect(area.X, area.Y, area.Width, area.Height);
        }

        // MARK: Capture

        /// <summary>The command says what happens to the picture: marked up, or copied at once.</summary>
        private void Capture(Command command)
        {
            if (isCapturing || overlays.Count > 0) return;
            isCapturing = true;
            try
            {
                CloseDropdown();
                CopiedNote.Dismiss();
                previousWindow = Native.GetForegroundWindow();
                // Wait for the dropdown to leave the screen, so it is not in the picture.
                Dispatcher.Invoke(new Action(() => { }), DispatcherPriority.ApplicationIdle);
                Native.DwmFlush();
                Native.DwmFlush();
                if (command == Command.CopyScreen) CopyScreen();
                else Show(Pictures(), command == Command.CopyArea);
            }
            catch (Exception error)
            {
                CloseOverlays();
                Tell(error);
            }
            finally
            {
                isCapturing = false;
            }
        }

        /// <summary>Copies the whole of the screen the pointer is on.</summary>
        private static void CopyScreen()
        {
            var screen = Forms.Screen.FromPoint(Forms.Cursor.Position);
            var area = screen.Bounds;
            var picture = Native.Picture(new Int32Rect(area.X, area.Y, area.Width, area.Height));
            try
            {
                Clipboard.SetDataObject(MarkupCanvas.ClipboardData(MarkupCanvas.AtScale(picture, Native.ScaleAt(area.X, area.Y))), true);
                CopiedNote.Show(FreeArea(screen));
            }
            catch (ExternalException)  // Another app is holding the clipboard.
            {
                SystemSounds.Beep.Play();
            }
        }

        public static List<KeyValuePair<Drawing.Rectangle, BitmapSource>> Pictures()
        {
            return Forms.Screen.AllScreens.Select(s => new KeyValuePair<Drawing.Rectangle, BitmapSource>(
                s.Bounds, Native.Picture(new Int32Rect(s.Bounds.X, s.Bounds.Y, s.Bounds.Width, s.Bounds.Height)))).ToList();
        }

        private void Show(List<KeyValuePair<Drawing.Rectangle, BitmapSource>> pictures, bool copyingAtOnce)
        {
            state.Tool = null;
            foreach (var picture in pictures)
            {
                var overlay = new Overlay(picture.Key, picture.Value, state);
                var canvas = overlay.Canvas;
                overlays.Add(overlay);
                canvas.CopiesAtOnce = copyingAtOnce;
                canvas.OnClose = CloseOverlays;
                canvas.OnCopy = () => CopiedNote.Show(FreeArea(Forms.Screen.FromRectangle(overlay.Area)));
                canvas.OnSave = Save;
                canvas.MayStartSelection = () =>
                {
                    var others = overlays.Select(o => o.Canvas).Where(c => c != canvas).ToList();
                    if (others.Any(c => c.Annotations.Count > 0 || c.Editor != null)) return false;
                    others.ForEach(c => c.Select(null));
                    return true;
                };
                overlay.Closed += (s, e) => CloseOverlays();  // Alt+F4 closes every screen's picture.
            }
            foreach (var overlay in overlays) overlay.Show();
            var pointer = Forms.Cursor.Position;
            (overlays.FirstOrDefault(o => o.Area.Contains(pointer)) ?? overlays[0]).TakeKeyboard();
        }

        private void CloseOverlays()
        {
            if (overlays.Count == 0) return;
            var closing = overlays.ToList();
            overlays.Clear();
            // Hand the keyboard back to the app that had it.
            if (Windows.Cast<Window>().Any(w => w.IsActive)) Native.SetForegroundWindow(previousWindow);
            foreach (var overlay in closing) overlay.CloseOnce();
            // Pictures of the screen should not linger in memory.
            Dispatcher.BeginInvoke(new Action(() =>
            {
                GC.Collect();
                GC.WaitForPendingFinalizers();
                GC.Collect();
            }), DispatcherPriority.ApplicationIdle);
        }

        private void Save(Output picture)
        {
            var active = overlays.FirstOrDefault(o => o.IsActive) ?? overlays[0];
            var dialog = new SaveFileDialog
            {
                Filter = picture.Type.ToUpperInvariant() + "|*." + picture.Type, DefaultExt = "." + picture.Type, AddExtension = true,
                FileName = "Screenshot " + DateTime.Now.ToString("yyyy-MM-dd 'at' HH.mm.ss", System.Globalization.CultureInfo.InvariantCulture) + "." + picture.Type,
            };
            // Belongs to an invisible window, so it opens in front once the pictures are hidden.
            var owner = new Window
            {
                WindowStyle = WindowStyle.None, AllowsTransparency = true, Opacity = 0, ShowInTaskbar = false, Topmost = true,
                Width = 1, Height = 1, WindowStartupLocation = WindowStartupLocation.CenterScreen, Title = "Croppet",
            };
            try
            {
                owner.Show();
                owner.Activate();
                foreach (var overlay in overlays) overlay.Hide();
                if (dialog.ShowDialog(owner) == true)
                {
                    File.WriteAllBytes(dialog.FileName, picture.Data);
                    CloseOverlays();
                    owner.Close();
                    return;
                }
            }
            catch (Exception error)
            {
                MessageBox.Show(owner, error.Message, "Croppet", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
            // Cancelled or failed: go back to the markup rather than lose it.
            foreach (var overlay in overlays) overlay.Show();
            if (overlays.Contains(active)) active.TakeKeyboard();
            owner.Close();
        }

        private static void Tell(Exception error)
        {
            MessageBox.Show(error.Message, "Croppet", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    /// <summary>Covers one screen with its frozen picture and the canvas on top.</summary>
    internal sealed class Overlay : Window
    {
        public readonly Drawing.Rectangle Area;
        public readonly MarkupCanvas Canvas;
        private bool isClosing;

        public Overlay(Drawing.Rectangle area, BitmapSource picture, ToolState state)
        {
            Area = area;
            Canvas = new MarkupCanvas(picture, state);
            Title = "Croppet";
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false;
            ShowActivated = false;
            Topmost = true;
            Background = Brushes.Black;
            WindowStartupLocation = WindowStartupLocation.Manual;

            var image = new Image { Source = picture, Stretch = Stretch.Fill };
            RenderOptions.SetBitmapScalingMode(image, BitmapScalingMode.NearestNeighbor);
            var layers = new Grid();
            layers.Children.Add(image);
            layers.Children.Add(Canvas);
            Content = layers;

            SourceInitialized += (s, e) =>
            {
                Native.MakePlain(new WindowInteropHelper(this).Handle);
                Fill();
            };
            Closing += (s, e) =>
            {
                isClosing = true;
                Canvas.Stop();
            };
        }

        // Moving to a screen with another scale makes WPF resize the window, so set the size again afterwards.
        protected override void OnDpiChanged(DpiScale before, DpiScale after)
        {
            base.OnDpiChanged(before, after);
            Dispatcher.BeginInvoke(new Action(Fill), DispatcherPriority.Send);
        }

        private void Fill()
        {
            if (!isClosing) Native.Place(new WindowInteropHelper(this).Handle, Area.X, Area.Y, Area.Width, Area.Height);
        }

        public void TakeKeyboard()
        {
            Activate();
            Native.SetForegroundWindow(new WindowInteropHelper(this).Handle);
            Canvas.TakeKeyboard();
        }

        protected override void OnActivated(EventArgs e)
        {
            base.OnActivated(e);
            Canvas.TakeKeyboard();
        }

        public void CloseOnce() { if (!isClosing) Close(); }
    }
}
