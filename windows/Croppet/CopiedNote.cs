using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Croppet
{
    /// <summary>Says "Copied" for a moment in the corner by the clock. It is silent, and clicks go straight through it.</summary>
    internal sealed class CopiedNote : Window
    {
        private static CopiedNote current;
        private readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1.6) };
        private Rect free;

        /// <summary>The free area is the part of the screen without the taskbar, in real pixels.</summary>
        public static void Show(Rect free)
        {
            Dismiss();
            current = new CopiedNote { free = free };
            current.Open();
        }

        /// <summary>Takes it away at once, so that it is never in a picture.</summary>
        public static void Dismiss()
        {
            if (current == null) return;
            current.timer.Stop();
            current.Close();
            current = null;
        }

        public CopiedNote()
        {
            Title = "Copied";
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            ShowActivated = false;
            Focusable = false;
            Topmost = true;
            Opacity = 0;
            UseLayoutRounding = true;
            SizeToContent = SizeToContent.WidthAndHeight;
            FontFamily = new FontFamily("Segoe UI");
            FontSize = 12;

            var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(12, 6, 12, 7) };
            var tick = Look.Icon("M5 13l4 4L19 7", 13, 1.6);
            tick.VerticalAlignment = VerticalAlignment.Center;
            row.Children.Add(tick);
            row.Children.Add(new TextBlock { Text = "Copied", Foreground = Brushes.White, Margin = new Thickness(6, 0, 0, 0) });
            var pill = Look.Bar(new Border { Child = row });
            pill.CornerRadius = new CornerRadius(15);
            Content = pill;

            SizeChanged += (s, e) => MoveIntoPlace();
            timer.Tick += (s, e) =>
            {
                timer.Stop();
                Fade(0, () => { if (current == this) Dismiss(); });
            };
        }

        private void Open()
        {
            // Start on the right screen, so Windows gives the window that screen's scale before it is measured.
            var window = new WindowInteropHelper(this).EnsureHandle();
            Native.MakePlain(window);
            Native.LetClicksThrough(window);
            Native.Move(window, (int)free.X, (int)free.Y);
            Show();
            MoveIntoPlace();
            Fade(1, null);
            timer.Start();
        }

        private void MoveIntoPlace()
        {
            Native.RECT r;
            var window = new WindowInteropHelper(this).Handle;
            if (window == IntPtr.Zero || !Native.GetWindowRect(window, out r)) return;
            var p = Place(free, new Size(r.Right - r.Left, r.Bottom - r.Top), 12 * VisualTreeHelper.GetDpi(this).DpiScaleX);
            Native.Move(window, (int)p.X, (int)p.Y);
        }

        public static Point Place(Rect free, Size size, double gap)
        {
            return new Point(Math.Round(free.Right - gap - size.Width), Math.Round(free.Bottom - gap - size.Height));
        }

        private void Fade(double to, Action done)
        {
            var change = new DoubleAnimation(to, TimeSpan.FromSeconds(0.2));
            if (done != null) change.Completed += (s, e) => done();
            BeginAnimation(OpacityProperty, change);
        }
    }
}
