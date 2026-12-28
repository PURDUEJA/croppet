using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Shapes;
using Microsoft.Win32;

namespace Croppet
{
    /// <summary>Styles, light and dark colours, and icons.</summary>
    internal static class Look
    {
        public static readonly Brush Accent = Brush(0x007AFF);

        public const string Viewfinder = "M3 8V5.5A2.5 2.5 0 0 1 5.5 3H8M16 3h2.5A2.5 2.5 0 0 1 21 5.5V8M21 16v2.5a2.5 2.5 0 0 1-2.5 2.5H16M8 21H5.5A2.5 2.5 0 0 1 3 18.5V16";

        /// <summary>The styles with colours for the app theme chosen in Windows settings.</summary>
        public static ResourceDictionary Styles(bool dark)
        {
            ResourceDictionary styles;
            using (var file = Assembly.GetExecutingAssembly().GetManifestResourceStream("Styles.xaml"))
                styles = (ResourceDictionary)XamlReader.Load(file);
            uint ink = dark ? 0xFFFFFFu : 0;
            styles["Accent"] = Accent;
            styles["Window"] = Brush(dark ? 0x1E1E1Eu : 0xF3F3F3u);
            styles["Text"] = Brush(ink, 0.87);
            styles["Faint"] = Brush(ink, dark ? 0.55 : 0.6);
            styles["Hover"] = Brush(ink, 0.07);
            styles["Key"] = Brush(ink, 0.08);
            styles["Edge"] = Brush(ink, 0.15);
            styles["Rim"] = Brush(dark ? 0x404040u : 0xD0D0D0u);
            styles["Track"] = Brush(ink, dark ? 0.1 : 0.2);
            styles["Knob"] = Brush(dark ? 0xDFDFDFu : 0xFFFFFFu);
            styles["Problem"] = Brush(dark ? 0xFF6B6Bu : 0xC4001Au);
            return styles;
        }

        public static bool AppsAreDark { get { return !IsLight("AppsUseLightTheme"); } }
        public static bool TaskbarIsDark { get { return !IsLight("SystemUsesLightTheme"); } }

        private static bool IsLight(string setting)
        {
            using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
            {
                var value = key == null ? null : key.GetValue(setting) as int?;
                // Before Windows 10 1903 the taskbar was always dark and had no setting.
                return value.HasValue ? value.Value != 0 : setting == "AppsUseLightTheme";
            }
        }

        public static Brush Brush(uint rgb, double opacity = 1)
        {
            return Annotation.Frozen(new SolidColorBrush(Color(rgb)) { Opacity = opacity });
        }

        public static Color Color(uint rgb)
        {
            return System.Windows.Media.Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
        }

        /// <summary>Makes a border look like the toolbar.</summary>
        public static Border Bar(Border bar)
        {
            bar.Background = Brush(0x212121);
            bar.BorderBrush = Brush(0x424242);
            bar.BorderThickness = new Thickness(1);
            bar.CornerRadius = new CornerRadius(12);
            bar.Cursor = System.Windows.Input.Cursors.Arrow;
            // A click between buttons must not reach the screenshot underneath.
            bar.MouseLeftButtonDown += (s, e) => e.Handled = true;
            return bar;
        }

        /// <summary>A line icon drawn on a 24 by 24 grid.</summary>
        public static FrameworkElement Icon(string path, double size, double thickness)
        {
            var geometry = Geometry.Parse(path).Clone();
            geometry.Transform = new ScaleTransform(size / 24, size / 24);
            return new Path
            {
                Data = geometry, Stroke = Brushes.White, StrokeThickness = thickness, Width = size, Height = size,
                StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round,
            };
        }
    }
}
