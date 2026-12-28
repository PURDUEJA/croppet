using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Croppet
{
    /// <summary>Answers web requests from memory.</summary>
    internal sealed class FakeServer : HttpMessageHandler
    {
        public Func<Uri, HttpResponseMessage> Answer = url => Reply("{\"data\":{\"data\":[]}}");
        public readonly List<Uri> Asked = new List<Uri>();

        public GifClient Client { get { return new GifClient(this, "test-key"); } }

        public static HttpResponseMessage Reply(string text) { return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(text) }; }
        public static HttpResponseMessage Reply(byte[] data) { return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(data) }; }

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancel)
        {
            lock (Asked) Asked.Add(request.RequestUri);
            return Task.FromResult(Answer(request.RequestUri));
        }
    }

    /// <summary>The same checks as the Mac app's GifTests.</summary>
    internal sealed partial class Tests
    {
        private static BitmapSource Plain(Color color, int width, int height)
        {
            var picture = Paint(width, height, dc => dc.DrawRectangle(Annotation.Frozen(new SolidColorBrush(color)), null, new Rect(0, 0, width, height)));
            picture.Freeze();
            return picture;
        }

        private static byte[] GifFile(int width, int height, params int[] delays)
        {
            var file = new GifWriter(width, height);
            for (int i = 0; i < delays.Length; i++) file.Add(Plain(i % 2 == 0 ? Colors.Red : Colors.Lime, width, height), delays[i]);
            return file.Finish();
        }

        private static byte[] PngFile(int width, int height) { return MarkupCanvas.Png(Plain(Colors.Red, width, height)); }

        /// <summary>Lets the app's own work go on until something is true.</summary>
        private static void Wait(Func<bool> until, double seconds = 30)
        {
            var end = DateTime.UtcNow.AddSeconds(seconds);
            while (!until())
            {
                if (DateTime.UtcNow > end) throw new Exception("Waited too long.");
                Pump();
            }
        }

        internal static void Settle(double seconds)
        {
            var end = DateTime.UtcNow.AddSeconds(seconds);
            while (DateTime.UtcNow < end) Pump();
        }

        private static void Pump()
        {
            var frame = new DispatcherFrame();
            Dispatcher.CurrentDispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() => frame.Continue = false));
            Dispatcher.PushFrame(frame);
            Thread.Sleep(5);
        }

        private static string Problem(Func<Task> action)
        {
            try
            {
                action().GetAwaiter().GetResult();
                return null;
            }
            catch (GifException error)
            {
                return error.Message;
            }
        }

        private void AddGif(byte[] file)
        {
            canvas.Select(new Rect(100, 100, 200, 100));
            canvas.Add(GifClip.Open(file));
        }

        public void OnlySensiblePicturesAreOpened()
        {
            var clip = GifClip.Open(GifFile(40, 20, 10, 30));
            Check(clip.IsMoving && clip.Ends.SequenceEqual(new[] { 10, 40 }));
            Check(clip.IndexAt(9) == 0 && clip.IndexAt(10) == 1 && clip.IndexAt(45) == 0);
            var still = GifClip.Open(PngFile(40, 20));
            Check(!still.IsMoving && still.Size == new Size(40, 20));
            foreach (var bad in new[] { new byte[0], System.Text.Encoding.ASCII.GetBytes("GIF89a nonsense, but long enough"), PngFile(2001, 1), GifFile(2001, 1, 5) })
                Check(GifClip.Open(bad) == null);
            var jpeg = new JpegBitmapEncoder();
            jpeg.Frames.Add(BitmapFrame.Create(Plain(Colors.Red, 40, 20)));
            using (var file = new MemoryStream())
            {
                jpeg.Save(file);
                Check(GifClip.Open(file.ToArray()) == null, "JPEG");
            }
            // A GIF too big for memory loses frames, not time.
            Check(GifClip.Open(GifFile(40, 20, 10, 10, 10, 10), 1600).Ends.SequenceEqual(new[] { 20, 40 }));
        }

        /// <summary>Red all over; then green on the right but for one see-through pixel, cleared afterwards; then blue in the corner.</summary>
        public void FramesArePatchedTogether()
        {
            Func<byte[], byte[]> squeeze = pixels =>
            {
                using (var to = new MemoryStream())
                {
                    GifWriter.Compress(pixels, to);
                    return to.ToArray();
                }
            };
            var colors = new byte[768];
            colors[0] = colors[4] = colors[8] = 255;
            Func<byte, byte, byte, byte, byte, byte[]> head = (flags, delay, x, w, h) =>
                new byte[] { 0x21, 0xF9, 4, flags, delay, 0, 3, 0, 0x2C, x, 0, 0, 0, w, 0, h, 0, 0x87 }.Concat(colors).ToArray();
            var file = new byte[] { 0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 4, 0, 2, 0, 0x70, 0, 0 }
                .Concat(head(4, 10, 0, 4, 2)).Concat(squeeze(new byte[8]))
                .Concat(head(9, 20, 2, 2, 2)).Concat(squeeze(new byte[] { 1, 1, 1, 3 }))
                .Concat(head(4, 0, 0, 1, 1)).Concat(squeeze(new byte[] { 2 })).Concat(new byte[] { 0x3B }).ToArray();
            var clip = GifClip.Open(file);
            Check(clip.Ends.SequenceEqual(new[] { 10, 30, 40 }), string.Join(",", clip.Ends));
            Func<int, string> look = frame =>
            {
                var pixels = new byte[32];
                clip.Frames[frame].CopyPixels(pixels, 16, 0);
                return new string(Enumerable.Range(0, 8).Select(i => i * 4).Select(i => pixels[i + 3] == 0 ? '.' : pixels[i + 2] == 255 ? 'R' : pixels[i + 1] == 255 ? 'G' : 'B').ToArray());
            };
            Equal(look(0), "RRRRRRRR");
            Equal(look(1), "RRGGRRGR");
            Equal(look(2), "BR..RR..");
        }

        public void GifIsMovedResizedAndRemoved()
        {
            AddGif(GifFile(40, 20, 10, 30));
            var gif = canvas.Annotations[0];
            Equal(gif.Area, new Rect(180, 140, 40, 20));
            Drag(200, 150, 210, 160);
            Equal(gif.Area, new Rect(190, 150, 40, 20));
            Drag(230, 170, 270, 180);
            Equal(gif.Area, new Rect(190, 150, 80, 40));
            // It cannot be lost outside the selection, and the selection itself has not moved.
            Drag(220, 170, 0, 0);
            Equal(gif.Area.TopLeft, new Point(60, 80));
            Equal(canvas.Selection, new Rect(100, 100, 200, 100));
            Func<Point, bool> removable = at => canvas.Menu(at).Items.OfType<MenuItem>().Any(item => (string)item.Header == "Remove Picture");
            Check(removable(new Point(110, 110)) && !removable(new Point(290, 190)));
            canvas.Undo();
            Equal(canvas.Annotations.Count, 0);
            canvas.Stop();
        }

        public void SavesAMovingGif()
        {
            AddGif(GifFile(40, 20, 10, 30));
            Output output = null;
            canvas.OnSave = result => output = result;
            canvas.SaveImage();
            Check(canvas.ToolsFrame.IsEmpty, "The toolbar hides while the GIF is made.");
            Wait(() => output != null);
            canvas.Stop();
            Equal(output.Type, "gif");
            var clip = GifClip.Open(output.Data);
            Check(clip.Ends.SequenceEqual(new[] { 10, 40 }));
            Equal(clip.Size, new Size(400, 200));
            for (int i = 0; i < 2; i++)
            {
                Color middle = At(clip.Frames[i], 200, 100), edge = At(clip.Frames[i], 10, 10);
                Check(middle.R > 200 == (i == 0) && middle.G > 200 == (i == 1) && middle.B < 50, middle.ToString());
                Check(edge.R > 230 && edge.G > 230, edge.ToString());
            }
        }

        /// <summary>Emojis, memes and stickers that keep still are part of an ordinary screenshot.</summary>
        public void SavesAPngWhenNothingMoves()
        {
            AddGif(PngFile(40, 20));
            Output output = null;
            canvas.OnSave = result => output = result;
            canvas.SaveImage();
            Equal(output.Type, "png");
            var picture = BitmapFrame.Create(new MemoryStream(output.Data));
            Equal(picture.PixelWidth, 400);
            Check(IsRed(picture, 200, 100) && At(picture, 10, 10).G > 230);
        }

        /// <summary>What another app gets when it pastes. Does not touch the real clipboard.</summary>
        public void ACopiedGifIsAlsoAFile()
        {
            CopiedGif.Folder = Path.Combine(Path.GetTempPath(), Path.GetRandomFileName());
            var clip = GifClip.Open(GifFile(40, 20, 10, 30));
            var gif = new CopiedGif(new Picture
            {
                Image = Plain(Colors.White, 800, 600), Area = new Int32Rect(0, 0, 200, 100), Scale = 2, Edge = 400,
                Annotations = new List<Annotation> { new Annotation { Clip = clip, Area = new Rect(0, 0, 40, 20) } },
            });
            var file = ((string[])gif.GetData(DataFormats.FileDrop))[0];
            Check(file.EndsWith("Screenshot.gif"));
            Equal(GifClip.Open(File.ReadAllBytes(file)).Duration, 40);
            Equal(((MemoryStream)gif.GetData("GIF")).Length, new FileInfo(file).Length);
            Equal(((MemoryStream)gif.GetData("CanUploadToCloudClipboard")).Length, 4L);
            Check(gif.GetData(DataFormats.Text) == null);
            CopiedGif.Clear();
            Check(!Directory.Exists(CopiedGif.Folder));
        }

        public void GifsOfDifferentLengthsShareOneTimeline()
        {
            var one = Plain(Colors.Red, 1, 1);
            var clips = new[] { new GifClip(new[] { one, one }, new[] { 10, 20 }), new GifClip(new[] { one, one }, new[] { 25, 50 }) };
            Equal(string.Join(",", Picture.Times(clips)), "0,10,20,25,30,40,50");
        }

        public void BigAreasAreShrunk()
        {
            var picture = new Picture
            {
                Image = Plain(Colors.White, 800, 600), Area = new Int32Rect(0, 0, 800, 600), Scale = 2, Edge = 400,
                Annotations = new List<Annotation> { new Annotation { Clip = GifClip.Open(GifFile(40, 20, 10, 30)), Area = new Rect(5, 0, 40, 20) } },
            };
            Equal(GifClip.Open(picture.Gif(CancellationToken.None, 240000)).Size, new Size(400, 300));
        }

        public void ResultsPointingElsewhereAreDropped()
        {
            const string good = "https://static.klipy.com/a.gif";
            Func<string, string, string> item = (url, type) => "{\"slug\":\"a\",\"title\":\"T\",\"type\":\"" + type
                + "\",\"file\":{\"sm\":{\"gif\":{\"url\":\"" + url + "\"}},\"md\":{\"gif\":{\"url\":\"" + url + "\"}}}}";
            var items = new[]
            {
                item(good, "gif"), item(good, "ad"), "{\"type\":\"ad\",\"content\":\"<script>\"}", "7", "null",
                item("http://static.klipy.com/a.gif", "gif"), item("https://static.klipy.com.evil.test/a.gif", "gif"),
                item("https://static.klipy.com@evil.test/a.gif", "gif"), item("https://static.klipy.com:8443/a.gif", "gif"),
                item("file:///c:/windows/win.ini", "gif"), item("https://127.0.0.1/a.gif", "gif"), item("https://api.klipy.com/a.gif", "gif"),
            };
            var page = GifClient.Parse("{\"result\":true,\"data\":{\"data\":[" + string.Join(",", items) + "],\"has_next\":true}}", GifKind.Stickers);
            Equal(string.Join(",", page.Gifs.Select(gif => gif.Full.AbsoluteUri)), good);
            Check(page.HasNext && page.Gifs[0].Kind == GifKind.Stickers);
            // Emojis and memes come only as PNG.
            page = GifClient.Parse("{\"data\":{\"data\":[{\"slug\":\"e\",\"type\":\"emoji\",\"file\":{\"md\":{\"webp\":{\"url\":\"https://static.klipy.com/e.webp\"},"
                + "\"png\":{\"url\":\"https://static.klipy.com/e.png\"}}}}]}}", GifKind.Emojis);
            Check(page.Gifs[0].Full.AbsolutePath == "/e.png" && !page.HasNext);
            foreach (var bad in new[] { "<html>", "", "[]", "{\"data\":7}" })
                Check(Problem(() => Task.Run(() => GifClient.Parse(bad, GifKind.Gifs))) == GifException.Unusable, bad);
        }

        public void SearchesGoStraightToKlipy()
        {
            var server = new FakeServer();
            var client = server.Client;
            client.Page(1, GifKind.Memes, "cats&key=x #/../é", CancellationToken.None).GetAwaiter().GetResult();
            client.Page(2, GifKind.Stickers, "", CancellationToken.None).GetAwaiter().GetResult();
            const string start = "https://api.klipy.com/api/v1/test-key/", options = "&per_page=24&content_filter=high&format_filter=";
            Equal(server.Asked[0].AbsoluteUri, start + "static-memes/search?page=1" + options + "png&q=cats%26key%3Dx%20%23%2F..%2F%C3%A9");
            Equal(server.Asked[1].AbsoluteUri, start + "stickers/trending?page=2" + options + "gif");
        }

        public void KeyIsUnscrambled()
        {
            Func<string, byte[]> mix = text =>
            {
                var key = Encoding.UTF8.GetBytes(text);
                var random = new byte[key.Length];
                new Random().NextBytes(random);
                return random.Concat(key.Zip(random, (a, b) => (byte)(a ^ b))).ToArray();
            };
            Equal(GifClient.Unscramble(mix("aB3_-z")), "aB3_-z");
            // Anything that could change the address is refused.
            foreach (var bad in new[] { "", "a/b", "a?b", "a b", "a\n" }) Check(GifClient.Unscramble(mix(bad)) == null, bad);
            Equal(Problem(() => new GifClient(new FakeServer(), null).Page(1, GifKind.Gifs, "", CancellationToken.None)), GifException.NoKey);
        }

        /// <summary>Errors shown to the user never contain the address, which has the key in it.</summary>
        public void ErrorsDoNotShowTheKey()
        {
            foreach (var status in new[] { 400, 401, 404, 429, 500 })
            {
                var server = new FakeServer { Answer = url => new HttpResponseMessage((HttpStatusCode)status) { Content = new StringContent(url.AbsoluteUri) } };
                Check(!Problem(() => server.Client.Page(1, GifKind.Gifs, "", CancellationToken.None)).Contains("test-key"));
            }
        }

        public void DownloadsRefuseRedirectsOtherServersAndOtherFiles()
        {
            var url = new Uri("https://static.klipy.com/a.gif");
            var file = GifFile(40, 20, 10);
            var server = new FakeServer { Answer = asked => FakeServer.Reply(file) };
            var client = server.Client;
            Check(client.Picture(url, CancellationToken.None).GetAwaiter().GetResult().SequenceEqual(file));
            Equal(Problem(() => client.Picture(new Uri("https://evil.test/a.gif"), CancellationToken.None)), GifException.Unusable);
            Equal(server.Asked.Count, 1);
            server.Answer = asked => FakeServer.Reply("<svg/>");
            Equal(Problem(() => client.Picture(url, CancellationToken.None)), GifException.Unusable);
            server.Answer = asked => FakeServer.Reply(new byte[25000001]);
            Equal(Problem(() => client.Picture(url, CancellationToken.None)), GifException.Unusable);
            server.Answer = asked => new HttpResponseMessage(HttpStatusCode.Redirect) { Headers = { Location = new Uri("https://evil.test/a.gif") }, Content = new ByteArrayContent(file) };
            Equal(Problem(() => client.Picture(url, CancellationToken.None)), GifException.Unusable);
            server.Answer = asked => new HttpResponseMessage((HttpStatusCode)429) { Content = new StringContent("") };
            Equal(Problem(() => client.Picture(url, CancellationToken.None)), GifException.Busy);
            Check(server.Asked.All(asked => asked == url));
        }

        public void FavouritesAreRememberedAndSurviveAShortcutReset()
        {
            var url = new Uri("https://static.klipy.com/a.gif");
            var gif = new Gif { Kind = GifKind.Emojis, Slug = "a", Title = "A \"b\" é", Preview = url, Full = url };
            new GifLibrary(new FakeServer().Client).ToggleFavourite(gif);
            Command.ResetAll();
            var again = new GifLibrary(new FakeServer().Client);
            Check(again.Favourites.Count == 1 && again.IsFavourite(gif) && again.Favourites[0].Title == gif.Title);
            again.ToggleFavourite(gif);
            Equal(new GifLibrary(new FakeServer().Client).Favourites.Count, 0);
        }

        public void SearchingFillsThePickerAndClosingClearsIt()
        {
            var file = GifFile(40, 20, 10, 30);
            const string results = "{\"data\":{\"data\":[{\"slug\":\"a\",\"title\":\"T\",\"type\":\"gif\",\"file\":{\"md\":{\"gif\":{\"url\":\"https://static.klipy.com/a.gif\"}}}}]}}";
            var server = new FakeServer { Answer = url => url.Host == "api.klipy.com" ? FakeServer.Reply(results) : FakeServer.Reply(file) };
            var own = new ToolState(new GifLibrary(server.Client));
            var screen = new MarkupCanvas(Plain(Colors.White, 1024, 640), own);
            Lay(screen, 1024, 640);
            screen.SelectEverything();
            screen.TogglePicker(Picker.Gif);
            Wait(() => own.Gifs.Found.Count == 1);
            Equal(server.Asked[0].AbsolutePath, "/api/v1/test-key/gifs/trending");
            // Several quick changes make one search.
            foreach (var text in new[] { "c", "ca", "cats" }) screen.Toolbar.Gifs.Search.Text = text;
            Wait(() => server.Asked.Any(url => url.Query.EndsWith("q=cats")) && own.Gifs.Found.Count == 1);
            Equal(server.Asked.Count(url => url.AbsolutePath.EndsWith("search")), 1);

            var bounds = new Rect(0, 0, 1024, 640);
            Check(bounds.Contains(screen.ChoicesFrame) && !screen.ChoicesFrame.IntersectsWith(screen.ActionsFrame) && !screen.ChoicesFrame.IntersectsWith(screen.ToolsFrame));
            int asked = server.Asked.Count;
            screen.Stop();
            Equal(own.Gifs.Query, "");
            var later = DateTime.UtcNow.AddSeconds(0.7);
            Wait(() => DateTime.UtcNow > later);
            Equal(server.Asked.Count, asked);
        }

        /// <summary>Typing searches straight away, each time the picker opens.</summary>
        public void OpeningThePickerIsReadyForTyping()
        {
            var own = new ToolState(new GifLibrary(new FakeServer().Client));
            var screen = new MarkupCanvas(Plain(Colors.White, 1024, 640), own);
            // Only a real window can have the keyboard.
            var window = new Window { Content = screen, Width = 1024, Height = 640, Left = -9000, Top = -9000, WindowStyle = WindowStyle.None, ShowInTaskbar = false };
            window.Show();
            window.Activate();
            Settle(0.2);
            screen.SelectEverything();
            var search = screen.Toolbar.Gifs.Search;
            foreach (var text in new[] { "c", "a" })
            {
                screen.TogglePicker(Picker.Gif);
                Check(search.IsKeyboardFocused, "The search box has the keyboard.");
                search.SelectedText = text;
                Equal(own.Gifs.Query, text);
                screen.TogglePicker(Picker.Gif);
                Check(screen.IsKeyboardFocused, "The keyboard goes back to the shortcuts.");
            }
            screen.Stop();
            window.Close();
        }

        /// <summary>Whichever way the picker closes, the next search starts empty.</summary>
        public void OtherButtonsCloseThePickerAndClearTheSearch()
        {
            var own = new ToolState(new GifLibrary(new FakeServer().Client));
            var screen = new MarkupCanvas(Plain(Colors.White, 1024, 640), own) { OnSave = output => { } };
            Lay(screen, 1024, 640);
            screen.SelectEverything();
            var ways = new Dictionary<string, Action>
            {
                { "tool", () => { own.Tool = Tool.Pen; screen.Toolbar.Changed(); } }, { "undo", () => screen.Toolbar.Undo() },
                { "save", () => screen.Toolbar.Save() }, { "color", () => screen.Toolbar.Toggle(Picker.Color) },
                { "click", () => screen.Press(new Point(500, 300)) }, { "add", () => screen.Add(GifClip.Open(GifFile(40, 20, 10, 30))) },
            };
            foreach (var way in ways)
            {
                screen.TogglePicker(Picker.Gif);
                screen.Toolbar.Gifs.Search.Text = "cats";
                Equal(own.Gifs.Query, "cats");
                way.Value();
                Check(!screen.Toolbar.Gifs.IsOpen && own.Gifs.Query.Length == 0, way.Key);
                if (way.Key == "color") screen.TogglePicker(Picker.Color);
                screen.TogglePicker(Picker.Gif);
                Equal(screen.Toolbar.Gifs.Search.Text, "");
                screen.TogglePicker(Picker.Gif);
            }
            screen.Stop();
        }

        public void EscapeClosesTheGifSearchFirst()
        {
            bool closed = false;
            var screen = new MarkupCanvas(Plain(Colors.White, 1024, 640), new ToolState(new GifLibrary(new FakeServer().Client))) { OnClose = () => closed = true };
            Lay(screen, 1024, 640);
            screen.SelectEverything();
            screen.TogglePicker(Picker.Gif);
            screen.Perform(ModifierKeys.None, Key.Escape);
            Check(!closed && screen.ChoicesFrame.IsEmpty);
            screen.Perform(ModifierKeys.None, Key.Escape);
            Check(closed);
            screen.Stop();
        }

        public void GifButtonIsOnUnlessTurnedOff()
        {
            canvas.SelectEverything();
            Check(GifLibrary.Enabled);
            double with = canvas.Toolbar.Tools.DesiredSize.Height;
            GifLibrary.Enabled = false;
            Check(!GifLibrary.Enabled);
            canvas.Select(null);
            canvas.SelectEverything();
            Equal(canvas.Toolbar.Tools.DesiredSize.Height, with - 30);
        }
    }
}
