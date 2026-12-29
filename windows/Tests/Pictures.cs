using System;
using System.Globalization;
using System.IO;
using System.Linq;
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
        private const double Width = 1250, Height = 610;

        public static void Draw(string folder)
        {
            // KLIPY's place is taken by our own drawings.
            var samples = new[] { "gifs-dance", "gifs-rain", "gifs-shades", "gifs-roll", "stickers-sun", "stickers-wow" };
            Func<string, string> address = name => "https://" + GifClient.MediaHosts[0] + "/" + name + ".gif";
            var items = samples.Select(name => string.Format(
                "{{\"slug\":\"{0}\",\"title\":\"{0}\",\"type\":\"gif\",\"file\":{{\"md\":{{\"gif\":{{\"url\":\"{1}\"}}}}}}}}", name, address(name)));
            var list = "{\"data\":{\"data\":[" + string.Join(",", items) + "],\"has_next\":false}}";
            Func<string, byte[]> file = name => File.ReadAllBytes(Path.Combine(folder, "samples", name));
            var server = new FakeServer();
            server.Answer = url => GifClient.MediaHosts.Contains(url.Host) ? FakeServer.Reply(file(Path.GetFileName(url.LocalPath))) : FakeServer.Reply(list);

            var state = new ToolState(new GifLibrary(server.Client));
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
            // A new picture lands in the middle, so shrink it by its corner and then drag it into place.
            Action<string, double, double, double> place = (name, wide, x, y) =>
            {
                var clip = GifClip.Open(file(name + ".gif"));
                canvas.Add(clip);
                double fit = Math.Min(1, Math.Min(350 / clip.Size.Width, 215 / clip.Size.Height)), tall = wide * clip.Size.Height / clip.Size.Width;
                double left = 500 - clip.Size.Width * fit / 2, top = 305 - clip.Size.Height * fit / 2;
                pull(null, 0, 4, left + clip.Size.Width * fit, top + clip.Size.Height * fit, left + wide, top + tall);
                pull(null, 0, 4, left + wide / 2, top + tall / 2, x, y);
            };
            pull(null, 0, 4, 150, 90, 850, 520);
            pull(Tool.Highlighter, 1, 8, 208, 148, 516, 148);
            pull(Tool.Box, 0, 4, 580, 182, 766, 288);
            pull(Tool.Arrow, 0, 4, 588, 320, 630, 295);
            pull(Tool.Text, 0, 4, 416, 302, 416, 302);
            canvas.Editor.Text = "Best week yet!";
            canvas.CommitText();
            place("gifs-dance", 212, 290, 414);
            place("stickers-wow", 120, 778, 180);
            canvas.TogglePicker(Picker.Gif);

            var both = new Grid();
            both.Children.Add(new Image { Source = page, Stretch = Stretch.Fill });
            both.Children.Add(canvas);
            Tests.Lay(both, Width, Height);
            Tests.Settle(3);  // The pictures in the menu load in the background.
            Tests.Lay(both, Width, Height);
            Save(both, Width, Height, Path.Combine(folder, "markup-windows.png"));
            canvas.TogglePicker(Picker.Gif);
            canvas.Stop();

            using (var hotKey = new HotKey(command => { }))
            {
                var dropdown = new Dropdown(hotKey, () => { }, () => { }, () => { }, () => { }, true);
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

            var styles = Look.Styles(true);
            var help = new Border { Child = HowToUse.Page(styles), Background = (Brush)styles["Window"] };
            help.Measure(new Size(580, double.PositiveInfinity));
            double full = help.DesiredSize.Height;
            Tests.Lay(help, 580, full);
            Save(help, 580, full, Path.Combine(folder, "how-to-use-windows.png"));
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
            dc.PushTransform(new TranslateTransform(0, 5));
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
