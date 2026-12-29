using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Croppet
{
    /// <summary>Drives the real canvas over a plain white 400 by 300 "screen" at 200%. Each public method is one test.</summary>
    internal sealed partial class Tests
    {
        private readonly ToolState state = new ToolState();
        private readonly MarkupCanvas canvas;

        [STAThread]
        private static int Main(string[] options)
        {
            Command.Settings = @"Software\Croppet-Tests";
            // Lets work started in the background carry on in the test, as it does in the app.
            SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(Dispatcher.CurrentDispatcher));
            if (options.Length > 0 && options[0].Length > 0)
            {
                Pictures.Draw(options[0]);
                return 0;
            }
            int failures = 0;
            foreach (var test in typeof(Tests).GetMethods(BindingFlags.Public | BindingFlags.Instance | BindingFlags.DeclaredOnly))
            {
                Command.ForgetEverything();
                try
                {
                    test.Invoke(new Tests(), null);
                    Console.WriteLine("ok      " + test.Name);
                }
                catch (TargetInvocationException e)
                {
                    failures++;
                    Console.WriteLine("FAILED  " + test.Name + ": " + e.InnerException);
                }
            }
            Command.ForgetEverything();
            return failures;
        }

        public Tests()
        {
            // A blue strip along the top, to catch an upside-down or offset crop.
            canvas = Screen(400, 300, Paint(800, 600, dc =>
            {
                dc.DrawRectangle(Brushes.White, null, new Rect(0, 0, 800, 600));
                dc.DrawRectangle(Brushes.Blue, null, new Rect(0, 0, 800, 40));
            }));
        }

        private MarkupCanvas Screen(double width, double height, BitmapSource image)
        {
            var screen = new MarkupCanvas(image, state);
            Lay(screen, width, height);
            return screen;
        }

        internal static void Lay(UIElement item, double width, double height)
        {
            item.Measure(new Size(width, height));
            item.Arrange(new Rect(0, 0, width, height));
            item.UpdateLayout();
        }

        private MarkupCanvas Blank(double width, double height, double scale = 1)
        {
            int w = (int)Math.Round(width * scale), h = (int)Math.Round(height * scale);
            return Screen(width, height, BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgr32, null, new byte[w * h * 4], w * 4));
        }

        internal static BitmapSource Paint(int width, int height, Action<DrawingContext> draw)
        {
            var visual = new DrawingVisual();
            using (var dc = visual.RenderOpen()) draw(dc);
            var target = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
            target.Render(visual);
            return target;
        }

        private static void Drag(MarkupCanvas on, double x0, double y0, double x1, double y1)
        {
            on.Press(new Point(x0, y0));
            on.DragTo(new Point(x1, y1));
            on.Release();
        }

        private void Drag(double x0, double y0, double x1, double y1) { Drag(canvas, x0, y0, x1, y1); }

        private void Lasso(params double[] points)
        {
            canvas.RightPress(new Point(points[0], points[1]));
            for (int i = 2; i < points.Length; i += 2) canvas.RightDragTo(new Point(points[i], points[i + 1]));
            canvas.Release();
        }

        private static int AlphaAt(BitmapSource image, int x, int y)
        {
            var pixel = new byte[4];
            new FormatConvertedBitmap(image, PixelFormats.Bgra32, null, 0).CopyPixels(new Int32Rect(x, y, 1, 1), pixel, 4, 0);
            return pixel[3];
        }

        private static Color At(BitmapSource image, int x, int y)
        {
            var pixel = new byte[4];
            new FormatConvertedBitmap(image, PixelFormats.Bgr32, null, 0).CopyPixels(new Int32Rect(x, y, 1, 1), pixel, 4, 0);
            return Color.FromRgb(pixel[2], pixel[1], pixel[0]);
        }

        private static bool IsRed(BitmapSource image, int x, int y)
        {
            var c = At(image, x, y);
            return c.R > 200 && c.G < 128 && c.B < 128;
        }

        private static int RedPixels(BitmapSource image, int x0, int y0, int x1, int y1)
        {
            return Enumerable.Range(x0, x1 - x0).Sum(x => Enumerable.Range(y0, y1 - y0).Count(y => IsRed(image, x, y)));
        }

        private static void Check(bool ok, string what = "") { if (!ok) throw new Exception("Check failed. " + what); }

        private static void Equal(object actual, object expected)
        {
            if (!Equals(actual, expected)) throw new Exception("Expected " + expected + " but got " + actual);
        }

        // MARK: The same checks as the Mac app

        public void SelectMoveAndResize()
        {
            Drag(100, 50, 200, 150);
            Equal(canvas.Selection, new Rect(100, 50, 100, 100));
            Drag(150, 120, 170, 130);
            Equal(canvas.Selection, new Rect(120, 60, 100, 100));
            Drag(220, 160, 240, 200);
            Equal(canvas.Selection, new Rect(120, 60, 120, 140));
            Drag(150, 120, 0, 0);
            Equal(canvas.Selection.Value.TopLeft, new Point(0, 0));
        }

        public void ShiftMakesASquareThatStaysOnScreen()
        {
            Action<double, double, double, double> drag = (x0, y0, x1, y1) =>
            {
                canvas.Press(new Point(x0, y0));
                canvas.DragTo(new Point(x1, y1), true);
                canvas.Release();
            };
            drag(100, 50, 160, 150);
            Equal(canvas.Selection, new Rect(100, 50, 100, 100));
            // By a corner, the opposite one stays put.
            drag(200, 150, 180, 100);
            Equal(canvas.Selection, new Rect(100, 50, 80, 80));
            canvas.Select(null);
            drag(300, 200, 0, 190);
            Equal(canvas.Selection, new Rect(100, 0, 200, 200));
        }

        public void LassoKeepsOnlyWhatIsInsideIt()
        {
            // A triangle with its right angle at the bottom left.
            Lasso(100, 100, 100, 200, 200, 200);
            Equal(canvas.Selection, new Rect(100, 100, 100, 100));
            Action check = () =>
            {
                var picture = canvas.Render();
                Equal(picture.PixelWidth, 200);
                Equal(picture.PixelHeight, 200);
                var data = MarkupCanvas.ClipboardData(picture);
                foreach (var image in new[] { picture, BitmapFrame.Create((MemoryStream)data.GetData("PNG")) })
                {
                    Equal(AlphaAt(image, 40, 160), 255);
                    Equal(AlphaAt(image, 160, 40), 0);
                }
                // Apps that can't show see-through parts get white there, not black.
                Equal(At((BitmapSource)data.GetData(DataFormats.Bitmap), 160, 40), Colors.White);
            };
            check();
            // The shape moves along with the selection, and marks outside it are cut off too.
            Drag(120, 180, 140, 200);
            Equal(canvas.Selection, new Rect(120, 120, 100, 100));
            state.Tool = Tool.Box;
            state.Width = 8;
            Drag(130, 130, 210, 210);
            check();
            Check(IsRed(canvas.Render(), 20, 100));
            Equal(AlphaAt(canvas.Render(), 100, 20), 0);
            // Marks protect the selection from the right button too.
            Lasso(10, 10, 60, 10, 60, 60);
            Equal(canvas.Selection, new Rect(120, 120, 100, 100));
        }

        public void LassoStretchesAndGivesWayToABox()
        {
            Lasso(100, 100, 100, 200, 200, 200);
            Drag(200, 200, 300, 200);
            Equal(canvas.Selection, new Rect(100, 100, 200, 100));
            Equal(AlphaAt(canvas.Render(), 180, 120), 255);
            Equal(AlphaAt(canvas.Render(), 220, 80), 0);
            Drag(20, 20, 60, 60);
            Equal(canvas.Selection, new Rect(20, 20, 40, 40));
            Equal(AlphaAt(canvas.Render(), 79, 0), 255);
            // Lines that cross leave no holes, a click selects nothing, and nor does a flick too thin to use.
            Lasso(100, 100, 200, 100, 200, 200, 100, 200, 100, 100, 200, 100, 200, 200, 100, 200);
            Equal(AlphaAt(canvas.Render(), 100, 100), 255);
            Lasso(10, 10, 11, 11);
            Equal(canvas.Selection, new Rect(100, 100, 100, 100));
            Lasso(10, 10, 40, 10);
            Equal(canvas.Selection, null);
        }

        public void LassoedGifsAreSeeThroughOutsideTheLine()
        {
            Lasso(100, 100, 100, 200, 200, 200);
            canvas.Add(GifClip.Open(GifFile(20, 20, 10, 10)));
            Output saved = null;
            canvas.OnSave = output => saved = output;
            canvas.SaveImage();
            Wait(() => saved != null);
            Equal(saved.Type, "gif");
            var clip = GifClip.Open(saved.Data);
            Equal(clip.Frames.Length, 2);
            foreach (var frame in clip.Frames)
            {
                Equal(AlphaAt(frame, 40, 160), 255);
                Equal(AlphaAt(frame, 160, 40), 0);
                Check(At(frame, 40, 160).R > 230);
            }
        }

        public void OnlyNewerVersionsAreOffered()
        {
            Func<string, string> newer = tag => Updates.Newer("https://github.com/PURDUEJA/croppet/releases/tag/" + tag, new Version("1.9.0.0"));
            Equal(newer("v1.10.0"), "1.10.0");
            Equal(newer("v2.0.0"), "2.0.0");
            foreach (var tag in new[] { "v1.9.0", "v1.8.9", "v0.10.0", "v2", "v2.0.0-beta", "v2.0.0/x", "" }) Equal(newer(tag), null);
            Equal(Updates.Newer("https://example.com/PURDUEJA/croppet/releases/tag/v2.0.0", new Version("1.9.0.0")), null);
        }

        public void UpdatesOnlyComeFromGitHub()
        {
            Check(Updates.IsFileServer(new Uri("https://release-assets.githubusercontent.com/some/file?name=x")));
            foreach (var bad in new[] { "http://release-assets.githubusercontent.com/x", "https://githubusercontent.com.example.com/x", "https://example.com/.githubusercontent.com" })
                Check(!Updates.IsFileServer(new Uri(bad)), bad);
            Check(!Updates.IsFileServer(new Uri("/file", UriKind.Relative)) && !Updates.IsFileServer(null));
        }

        public void CropIsFullResolutionAndRightWayUp()
        {
            Drag(50, 0, 150, 60);
            var picture = canvas.Render();
            Equal(picture.PixelWidth, 200);
            Equal(picture.PixelHeight, 120);
            Equal(Math.Round(picture.Width), 100.0);
            Check(At(picture, 100, 10).R < 50);
            Check(At(picture, 100, 100).R > 230);
        }

        public void EveryShapeLandsWhereItWasDrawn()
        {
            Drag(50, 50, 350, 250);
            foreach (var tool in new[] { Tool.Pen, Tool.Line, Tool.Arrow, Tool.Box, Tool.Ellipse })
            {
                state.Tool = tool;
                Drag(100, 100, 200, 200);
                // Box and ellipse touch the top edge's midpoint; the rest cross the middle.
                bool isOutline = tool == Tool.Box || tool == Tool.Ellipse;
                Check(IsRed(canvas.Render(), 200, isOutline ? 100 : 200), tool.ToString());
                canvas.Undo();
                Equal(canvas.Annotations.Count, 0);
            }
        }

        public void HighlighterLetsThePictureShowThrough()
        {
            Drag(50, 50, 350, 250);
            state.Tool = Tool.Highlighter;
            canvas.Press(new Point(100, 100));
            canvas.DragTo(new Point(200, 100));
            canvas.DragTo(new Point(100, 100));
            canvas.Release();
            var c = At(canvas.Render(), 200, 100);
            Check(c.R > 240 && c.G > 150 && c.G < 220, c.ToString());
        }

        public void MarksProtectTheSelection()
        {
            Drag(50, 50, 200, 200);
            state.Tool = Tool.Line;
            Drag(100, 100, 150, 150);
            Drag(300, 250, 350, 290);
            Equal(canvas.Selection, new Rect(50, 50, 150, 150));
            Equal(canvas.Annotations.Count, 1);
        }

        public void CopiedPictureIncludesMarkupAndUnfinishedText()
        {
            Drag(50, 50, 350, 250);
            state.Tool = Tool.Box;
            Drag(100, 100, 200, 200);
            state.Tool = Tool.Text;
            canvas.Press(new Point(220, 100));
            canvas.Editor.Text = "Hi";
            var menu = canvas.Menu();
            var copy = (MenuItem)menu.Items[0];
            Check((string)copy.Header == "Copy" && copy.IsEnabled);

            var data = MarkupCanvas.ClipboardData(canvas.Render());
            Check(data.GetDataPresent(DataFormats.Bitmap));
            var picture = BitmapFrame.Create((MemoryStream)data.GetData("PNG"));
            Equal(picture.PixelWidth, 600);
            Check(IsRed(picture, 200, 100));
            Check(RedPixels(picture, 340, 100, 420, 170) > 50);
            Equal(((MemoryStream)data.GetData("CanUploadToCloudClipboard")).Length, 4L);
        }

        public void BarsMeetAtTheBottomRightCorner()
        {
            var screen = Blank(1440, 900);
            Action<double, double, double, double> tools = (left, top, right, bottom) => Equal(screen.ToolsFrame, new Rect(new Point(left, top), new Point(right, bottom)));
            Action<double, double, double, double> actions = (left, top, right, bottom) => Equal(screen.ActionsFrame, new Rect(new Point(left, top), new Point(right, bottom)));
            screen.Select(new Rect(400, 400, 300, 200));
            tools(710, 251, 750, 600);
            actions(562, 610, 700, 648);
            // No room on the right: the tools go left.
            screen.Select(new Rect(1120, 400, 300, 200));
            tools(1070, 251, 1110, 600);
            actions(1282, 610, 1420, 648);
            // No room below: the actions go above.
            screen.Select(new Rect(400, 600, 300, 280));
            tools(710, 531, 750, 880);
            actions(562, 552, 700, 590);
            // No room above for the tools: they slide down.
            screen.Select(new Rect(400, 20, 300, 40));
            tools(710, 8, 750, 357);
            // The whole screen: both go inside, with the actions in the corner.
            screen.SelectEverything();
            tools(1390, 497, 1430, 846);
            actions(1292, 852, 1430, 890);
        }

        public void CloseIsLastInTheRow()
        {
            canvas.SelectEverything();
            var row = (StackPanel)((Border)canvas.Toolbar.Actions).Child;
            Equal(string.Join(",", row.Children.Cast<Button>().Select(b => ((string)b.ToolTip).Split(' ')[0])), "Undo,Save,Copy,Cancel");
        }

        public void PickersOpenBesideTheColumnAndLeaveItInPlace()
        {
            var screen = Blank(1440, 900);
            foreach (var picker in new[] { Picker.Color, Picker.Width })
                foreach (var width in new[] { 300.0, 980 })
                {
                    screen.Select(new Rect(400, 400, width, 200));
                    Rect tools = screen.ToolsFrame, actions = screen.ActionsFrame;
                    screen.TogglePicker(picker);
                    var panel = screen.ChoicesFrame;
                    Check(panel.Width > 100);
                    if (width == 300) Equal(panel.Left, tools.Right + 6);
                    else Equal(panel.Right, tools.Left - 6);
                    // Level with its button: size is the lowest one, colour the one above.
                    Equal(panel.Top + panel.Height / 2, tools.Bottom - (picker == Picker.Width ? 20 : 50));
                    Equal(screen.ToolsFrame, tools);
                    Equal(screen.ActionsFrame, actions);
                    screen.TogglePicker(picker);
                    Check(screen.ChoicesFrame.IsEmpty);
                }
        }

        /// <summary>Wherever the selection is, on common screens divided by common scales, down to 1366 by 768 at 175%, and on tiny ones.</summary>
        public void BarsStayOnScreenAndApart()
        {
            foreach (var size in new[] { new Size(400, 300), new Size(640, 360), new Size(1366 / 1.75, 768 / 1.75), new Size(911, 512), new Size(960, 540), new Size(1093, 614), new Size(1280, 720), new Size(1920, 1080), new Size(3840, 2160) })
            {
                var screen = Blank(size.Width, size.Height);
                var bounds = new Rect(size);
                Action<Rect> check = area =>
                {
                    screen.Select(area);
                    Rect tools = screen.ToolsFrame, actions = screen.ActionsFrame;
                    Check(bounds.Contains(tools) && bounds.Contains(actions) && !tools.IntersectsWith(actions), size + ": " + area);
                    foreach (var picker in new[] { Picker.Color, Picker.Width })
                    {
                        screen.TogglePicker(picker);
                        var panel = screen.ChoicesFrame;
                        Check(bounds.Contains(panel) && !panel.IntersectsWith(tools) && !panel.IntersectsWith(actions), size + ": " + picker + " " + area);
                        screen.TogglePicker(picker);
                    }
                };
                // Small areas everywhere, and everything from this point to the far corner.
                for (int i = 0; i <= 10; i++)
                    for (int j = 0; j <= 10; j++)
                    {
                        double x = size.Width * i / 10, y = size.Height * j / 10;
                        check(new Rect(Math.Min(x, size.Width - 10), Math.Min(y, size.Height - 10), 10, 10));
                        if (i == 10 || j == 10) continue;
                        check(new Rect(x, y, size.Width - x, size.Height - y));
                        check(new Rect(0, 0, size.Width - x, size.Height - y));
                    }
            }
        }

        public void ShortcutsCanBeChangedAndClashesAreRefused()
        {
            using (var hotKey = new HotKey(command => { }))
            {
                Check(Dropdown.Assign(ModifierKeys.None, Key.K, Command.Undo, hotKey) != null);
                Check(Dropdown.Assign(ModifierKeys.Shift, Key.K, Command.Undo, hotKey) != null);
                Check(Dropdown.Assign(ModifierKeys.Control, Key.C, Command.Undo, hotKey).Contains("Copy"));
                Equal(Command.Undo.Shortcut.Label, "Ctrl+Z");
                Equal(Dropdown.Assign(ModifierKeys.None, Key.F6, Command.Undo, hotKey), null);
                Equal(Dropdown.Assign(ModifierKeys.Alt | ModifierKeys.Shift, Key.K, Command.SelectAll, hotKey), null);
                Equal(Command.SelectAll.Shortcut.Label, "Alt+Shift+K");

                // The instant captures start without keys, take some, and Esc clears them again.
                Check(Command.CopyArea.Shortcut == null && Command.CopyScreen.Shortcut == null && Command.CopyArea.IsStandard);
                Check(Dropdown.Assign(ModifierKeys.None, Key.F6, Command.CopyArea, hotKey).Contains("Undo"));
                Equal(Dropdown.Assign(ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Shift, Key.F23, Command.CopyArea, hotKey), null);
                Equal(Command.CopyArea.Shortcut.Label, "Ctrl+Alt+Shift+F23");
                Equal(Dropdown.Assign(ModifierKeys.None, Key.Escape, Command.CopyArea, hotKey), null);
                Check(Command.CopyArea.Shortcut == null && Command.CopyArea.IsStandard);
                // The others can be cleared too, and stay clear. Their old keys do nothing and are free for something else.
                Equal(Dropdown.Assign(ModifierKeys.None, Key.Escape, Command.Save, hotKey), null);
                Check(Command.Save.Shortcut == null && !Command.Save.IsStandard);
                Equal(Command.Save.Tip, "Save");
                Equal(Command.Undo.Tip, "Undo (F6)");
                Check(!canvas.Perform(ModifierKeys.Control, Key.S));
                Equal(canvas.Menu().Items.OfType<MenuItem>().First(i => (string)i.Header == "Save…").InputGestureText, "");
                Equal(Dropdown.Assign(ModifierKeys.Control, Key.S, Command.Copy, hotKey), null);
                Equal(Command.Copy.Keys, "Ctrl+S");
            }
            // The new keys work on the overlay, the old ones stop, and the right-click menu shows them.
            canvas.Perform(ModifierKeys.Alt | ModifierKeys.Shift, Key.K);
            Equal(canvas.Selection, new Rect(0, 0, 400, 300));
            state.Tool = Tool.Line;
            Drag(100, 100, 150, 150);
            Check(!canvas.Perform(ModifierKeys.Control, Key.Z));
            Equal(canvas.Annotations.Count, 1);
            var undo = canvas.Menu().Items.OfType<MenuItem>().First(i => (string)i.Header == "Undo");
            Equal(undo.InputGestureText, "F6");
            Check(canvas.Perform(ModifierKeys.None, Key.F6));
            Equal(canvas.Annotations.Count, 0);
        }

        // MARK: Checks for Windows only

        public void EveryPixelSurvivesAtEveryScale()
        {
            foreach (var scale in new[] { 1, 1.25, 1.5, 1.75, 2, 2.25, 3 })
            {
                int w = 600, h = 450, stride = w * 4;
                var noise = new byte[stride * h];
                new Random(1).NextBytes(noise);
                var image = BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgr32, null, noise, stride);
                var screen = Screen(w / scale, h / scale, image);
                Drag(screen, 31.3, 17.7, 151.2, 99.9);
                state.Tool = Tool.Line;
                Drag(screen, 40, 40, 50, 40);
                var picture = screen.Render();
                state.Tool = null;
                int x0 = (int)Math.Round(31.3 * scale), y0 = (int)Math.Round(17.7 * scale);
                Equal(picture.PixelWidth, (int)Math.Round(151.2 * scale) - x0);
                for (int i = 0; i < 40; i++)
                {
                    int x = picture.PixelWidth - 1 - i, y = picture.PixelHeight - 1 - i / 2, from = (y + y0) * stride + (x + x0) * 4;
                    Equal(At(picture, x, y), Color.FromRgb(noise[from + 2], noise[from + 1], noise[from]));
                }
            }
        }

        public void TextStaysPutWhenFinished()
        {
            Drag(20, 40, 380, 280);
            state.Tool = Tool.Text;
            canvas.Press(new Point(60, 80));
            canvas.Editor.Text = "Hello\nthere";
            canvas.UpdateLayout();
            var box = canvas.Editor;
            var first = box.TranslatePoint(box.GetRectFromCharacterIndex(0).TopLeft, canvas);
            canvas.CommitText();
            var mark = canvas.Annotations[0].Points[0];
            Check((mark - first).Length < 0.01 && (mark - new Point(60, 80)).Length < 0.6, mark.ToString());
        }

        public void ClickingFinishedTextEditsItAgain()
        {
            Drag(20, 40, 380, 280);
            state.Tool = Tool.Text;
            Action<string, double> write = (text, y) =>
            {
                canvas.Press(new Point(60, y));
                canvas.Editor.Text = text;
                canvas.CommitText();
            };
            Func<string> texts = () => string.Join(",", canvas.Annotations.Select(a => a.Text));
            write("First", 80);
            write("Second", 180);
            var red = state.Color;
            state.Color = Colors.Blue;
            state.Width = 8;

            // It opens in place, in its own colour and size, with the cursor where the click was.
            var before = canvas.Annotations[0].Points[0];
            canvas.Press(new Point(61, 90));
            Equal(canvas.Editor.Text, "First");
            Equal(canvas.Editor.CaretIndex, 0);
            Equal(state.Color, red);
            Equal(state.Width, 4.0);
            canvas.Editor.Text = "My First";

            // Clicking other text finishes this one and opens that one. The order of the marks stays the same.
            canvas.Press(new Point(61, 190));
            Equal(texts(), "My First,Second");
            Equal(canvas.Annotations[0].Points[0], before);
            Equal(canvas.Editor.Text, "Second");

            // Undo while editing brings the finished text back as it was.
            canvas.Editor.Text = "Changed";
            canvas.Undo();
            Check(canvas.Editor == null);
            Equal(texts(), "My First,Second");

            // Emptying the text removes it.
            canvas.Press(new Point(61, 90));
            canvas.Editor.Text = "";
            canvas.CommitText();
            Equal(texts(), "Second");
        }

        public void TextWrapsAtTheSelectionAndFollowsItsEdge()
        {
            Drag(20, 40, 200, 280);
            state.Tool = Tool.Text;
            canvas.Press(new Point(100, 80));
            canvas.Editor.Text = "The quick brown fox";
            canvas.UpdateLayout();
            Check(canvas.Editor.LineCount > 2, "lines: " + canvas.Editor.LineCount);
            canvas.CommitText();
            var mark = canvas.Annotations[0];
            Equal(mark.Text, "The quick brown fox");
            Check(mark.TextBounds(200).Right <= 200);

            // Dragging the edge out puts the words back on fewer lines, and back in on more.
            Func<int> reds = () => RedPixels(canvas.Render(), 160, 150, 360, 480);
            Check(reds() > 50);
            Drag(200, 280, 390, 280);
            Equal(canvas.Selection.Value.Right, 390.0);
            Equal(reds(), 0);
            Drag(390, 280, 200, 280);
            Check(reds() > 50);
        }

        /// <summary>Finished text must break into the same lines as it did while typing.</summary>
        public void TypedAndFinishedTextBreakAlike()
        {
            state.Tool = Tool.Text;
            var wrong = new System.Collections.Generic.List<string>();
            foreach (var text in new[] { "The quick brown fox jumps over it ", "One\n\ntwo three four five", "supercalifragilisticexpialidocious is long", "well-known a/b/c, etc" })
                foreach (var width in new[] { 2.0, 4, 8 })
                    for (double edge = 105; edge <= 380; edge += 7)
                    {
                        state.Width = width;
                        canvas.Select(new Rect(50, 20, edge - 50, 270));
                        canvas.Press(new Point(90, 60));
                        canvas.Editor.Text = text;
                        canvas.UpdateLayout();
                        int last = text.Length - 1;
                        double typed = canvas.Editor.GetRectFromCharacterIndex(last).Bottom - canvas.Editor.GetRectFromCharacterIndex(0).Top;
                        canvas.CommitText();
                        double finished = canvas.Annotations[0].TextBounds(edge).Height;
                        if (Math.Abs(typed - finished) >= 3) wrong.Add(text + " " + width + " " + edge + ": " + typed + " " + finished);
                        canvas.Undo();
                    }
            Check(wrong.Count == 0, wrong.Count + " differ: " + string.Join("; ", wrong.Take(8)));
        }

        public void EscapeFinishesTypingThenCancels()
        {
            bool closed = false;
            canvas.OnClose = () => closed = true;
            Drag(20, 40, 380, 280);
            state.Tool = Tool.Text;
            canvas.Press(new Point(60, 80));
            canvas.Editor.Text = "Hi";
            canvas.Perform(ModifierKeys.None, Key.Escape);
            Check(!closed && canvas.Editor == null && canvas.Annotations.Count == 1);
            canvas.Perform(ModifierKeys.None, Key.Escape);
            Check(closed);
        }

        public void ShortcutsSurviveStorageAndBadSettingsAreIgnored()
        {
            foreach (var shortcut in new[] { new Shortcut(ModifierKeys.None, Key.Snapshot), new Shortcut(ModifierKeys.Control | ModifierKeys.Alt, Key.F24), new Shortcut(ModifierKeys.Control, Key.OemComma) })
            {
                Command.Save.Shortcut = shortcut;
                Equal(Command.Save.Shortcut.Label, shortcut.Label);
            }
            using (var settings = Registry.CurrentUser.CreateSubKey(Command.Settings))
                foreach (var bad in new object[] { -1, 0, 0x20000, 0x90041, 0x41, "text", int.MaxValue })
                {
                    settings.DeleteValue("shortcut.save", false);
                    settings.SetValue("shortcut.save", bad);
                    Equal(Command.Save.Shortcut.Label, "Ctrl+S");
                }
        }

        public void DropdownStaysOnScreenBesideTheTaskbar()
        {
            var size = new Size(312, 370);
            foreach (var left in new[] { 0.0, -1920 })
            {
                var bottom = new Rect(left, 0, 1920, 1040);
                var p = Dropdown.Place(new Point(left + 1700, 1060), bottom, size, 16);
                Equal(p, new Point(left + 1544, 678));
                p = Dropdown.Place(new Point(left + 1919, 1060), bottom, size, 16);
                Equal(p.X + size.Width - 16, left + 1912);
                var top = new Rect(left, 40, 1920, 1040);
                Equal(Dropdown.Place(new Point(left + 1700, 20), top, size, 16).Y, 32.0);
                var side = new Rect(left + 62, 0, 1858, 1080);
                p = Dropdown.Place(new Point(left + 30, 1000), side, size, 16);
                Equal(p, new Point(left + 54, 718));
            }
        }

        /// <summary>The instructions name the keys as they are now, and still make sense once they are cleared.</summary>
        public void HowToUseFollowsTheShortcuts()
        {
            Func<string> words = () => string.Join("\n", HowToUse.Parts().SelectMany(p => p.Lines).Select(l => l.Name + l.Text));
            Check(words().Contains("Press Ctrl+Shift+9 in any app, or click the Croppet icon"));
            Check(words().Contains("Copy button, or press Ctrl+C."));
            foreach (var command in Command.All) command.Shortcut = null;
            Check(words().Contains("Click the Croppet icon (square") && words().Contains("Click the Copy button. "));
            Check(!words().Contains("Ctrl+C") && !words().Contains("or press"));

            var page = HowToUse.Page(Look.Styles(true));
            page.Measure(new Size(580, double.PositiveInfinity));
            Check(page.DesiredSize.Height > 1200 && page.DesiredSize.Height < 3500, page.DesiredSize.ToString());
            new HowToUse(false).Close();
        }

        public void CopiedNoteIsSmallAndInTheCorner()
        {
            var pill = (FrameworkElement)new CopiedNote().Content;
            pill.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            Check(pill.DesiredSize.Width > 50 && pill.DesiredSize.Width < 120 && pill.DesiredSize.Height < 40, pill.DesiredSize.ToString());
            Equal(CopiedNote.Place(new Rect(-1920, 0, 1920, 1040), new Size(90, 30), 12), new Point(-102, 998));
        }

        public void TrayIconsAreDrawnAtEveryScale()
        {
            foreach (var size in new[] { 16, 20, 24, 28, 32, 48 })
            {
                var icon = App.TrayIcon(size, true);
                Equal(icon.Width, size);
                Native.DestroyIcon(icon.Handle);
            }
        }

        public void EveryScreenIsCapturedAtFullSize()
        {
            foreach (var picture in App.Pictures())
            {
                Equal(picture.Value.PixelWidth, picture.Key.Width);
                Equal(picture.Value.PixelHeight, picture.Key.Height);
            }
        }
    }
}
