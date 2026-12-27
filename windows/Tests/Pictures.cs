using System;
using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Croppet
{
    /// <summary>Draws the README and website pictures from the real app, over an invented page.</summary>
    internal static class Pictures
    {
        private const double Width = 960, Height = 600;

        public static void Draw(string folder)
        {
            var state = new ToolState();
            var page = Tests.Paint((int)Width * 2, (int)Height * 2, dc =>
            {
                dc.PushTransform(new ScaleTransform(2, 2));
                Page(dc);
            });
            var canvas = new MarkupCanvas(page, state);
            Tests.Lay(canvas, Width, Height);
            Action<Tool?, int, double, double, double, double, double> pull = (tool, color, width, x0, y0, x1, y1) =>
            {
                state.Tool = tool;
                state.Color = ToolState.Colors[color].Value;
                state.Width = width;
                canvas.Press(new Point(x0, y0));
                canvas.DragTo(new Point(x1, y1));
                canvas.Release();
            };
            pull(null, 0, 4, 150, 90, 850, 520);
            pull(Tool.Highlighter, 1, 8, 208, 143, 516, 143);
            pull(Tool.Box, 0, 4, 580, 177, 766, 283);
            pull(Tool.Arrow, 0, 4, 508, 334, 572, 290);
            pull(Tool.Text, 0, 4, 350, 318, 350, 318);
            canvas.Editor.Text = "Best week yet!";
            canvas.CommitText();
            canvas.TogglePicker(Picker.Color);

            var both = new Grid();
            both.Children.Add(new Image { Source = page, Stretch = Stretch.Fill });
            both.Children.Add(canvas);
            Tests.Lay(both, Width, Height);
            Save(both, Width, Height, Path.Combine(folder, "markup-windows.png"));

            using (var hotKey = new HotKey(() => { }))
            {
                hotKey.Register(new Shortcut(ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Shift, Key.F24));
                var dropdown = new Dropdown(hotKey, () => { }, () => { }, true);
                var root = (Grid)dropdown.Content;
                dropdown.Content = null;
                var panel = (Border)root.Children[1];
                root.Children.Clear();
                panel.Resources = dropdown.Resources;
                System.Windows.Documents.TextElement.SetFontFamily(panel, dropdown.FontFamily);
                System.Windows.Documents.TextElement.SetFontSize(panel, dropdown.FontSize);
                panel.SetResourceReference(System.Windows.Documents.TextElement.ForegroundProperty, "Text");
                panel.UseLayoutRounding = true;
                var host = new Grid();
                host.Children.Add(panel);
                host.Measure(new Size(280, double.PositiveInfinity));
                double height = host.DesiredSize.Height;
                Tests.Lay(host, 280, height);
                Save(host, 280, height, Path.Combine(folder, "dropdown-windows.png"));
            }
        }

        private static void Save(Visual visual, double width, double height, string file)
        {
            var target = new RenderTargetBitmap((int)Math.Round(width * 2), (int)Math.Round(height * 2), 192, 192, PixelFormats.Pbgra32);
            target.Render(visual);
            File.WriteAllBytes(file, MarkupCanvas.Png(target));
        }

        private static void Page(DrawingContext dc)
        {
            Action<string, double, double, double, FontWeight, double> text = (words, x, y, size, weight, opacity) =>
                dc.DrawText(new FormattedText(words, CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
                    new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, weight, FontStretches.Normal), size,
                    Look.Brush(0x262626, opacity), 2), new Point(x, y));
            dc.DrawRectangle(Look.Brush(0xFCFAF2), null, new Rect(0, 0, Width, Height));
            text("Lemonade stand report", 200, 122, 30, FontWeights.Bold, 1);
            var cards = new[] { "Cups sold", "248", "Lemons used", "96", "Takings", "$372" };
            for (int i = 0; i < 3; i++)
            {
                double x = 200 + i * 193.33;
                dc.DrawRoundedRectangle(Brushes.White, null, new Rect(x, 183, 173.33, 93), 12, 12);
                text(cards[i * 2], x + 16, 198, 14, FontWeights.Normal, 0.65);
                text(cards[i * 2 + 1], x + 16, 219, 32, FontWeights.SemiBold, 1);
            }
            var bars = new[] { 60, 95, 80, 120, 150, 135, 175 };
            for (int i = 0; i < bars.Length; i++)
                dc.DrawRoundedRectangle(Look.Brush(0xFACC4D), null, new Rect(200 + i * 82.86, 475 - bars[i], 62.86, bars[i]), 6, 6);
        }
    }
}
