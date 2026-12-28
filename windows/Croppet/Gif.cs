using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;

namespace Croppet
{
    /// <summary>What KLIPY offers. All of it is called a GIF in this code, moving or not.</summary>
    internal sealed class GifKind
    {
        public static readonly GifKind
            Gifs = new GifKind("gifs", "GIFs", 2),
            Stickers = new GifKind("stickers", "Stickers", 3),
            Emojis = new GifKind("emojis", "Emojis", 4),
            Memes = new GifKind("static-memes", "Memes", 2);
        public static readonly GifKind[] All = { Gifs, Stickers, Emojis, Memes };

        /// <summary>KLIPY's name for it.</summary>
        public readonly string Id;
        public readonly string Name;
        public readonly int Columns;
        /// <summary>Emojis and memes keep still, so they come as PNG.</summary>
        public string Format { get { return this == Gifs || this == Stickers ? "gif" : "png"; } }

        private GifKind(string id, string name, int columns)
        {
            Id = id;
            Name = name;
            Columns = columns;
        }
    }

    /// <summary>A search result or favourite. Only the addresses are kept, never the pictures.</summary>
    internal sealed class Gif
    {
        public GifKind Kind;
        public string Slug, Title;
        public Uri Preview, Full;
        public string Id { get { return Kind.Id + "/" + Slug; } }
    }

    internal sealed class GifException : Exception
    {
        public const string NoKey = "This copy of Croppet was built without GIF search.",
                            Busy = "Too many searches at once. Try again in a minute.",
                            Offline = "GIFs can’t be reached. Check your internet connection.",
                            Unusable = "That could not be loaded.";

        public GifException(string message) : base(message) { }
    }

    /// <summary>Searches KLIPY and downloads pictures from it. Everything it receives is treated as untrusted.</summary>
    internal sealed class GifClient
    {
        public static readonly string[] MediaHosts = { "static.klipy.com", "static1.klipy.com", "static2.klipy.com" };

        internal sealed class Results
        {
            public List<Gif> Gifs;
            public bool HasNext;
        }

        private readonly HttpClient web;
        private readonly string key;

        public GifClient() : this(new HttpClientHandler(), BuiltInKey) { }

        public GifClient(HttpMessageHandler handler, string key)
        {
            // A redirect could lead to a server that has not been checked, so none are followed.
            var real = handler as HttpClientHandler;
            if (real != null)
            {
                real.AllowAutoRedirect = false;
                real.UseCookies = false;
            }
            this.key = key;
            ServicePointManager.DefaultConnectionLimit = Math.Max(8, ServicePointManager.DefaultConnectionLimit);
            web = new HttpClient(handler);
            web.DefaultRequestHeaders.UserAgent.ParseAdd("Croppet");
        }

        /// <summary>Croppet's KLIPY key, added when the app is built. Never show it, log it or send it anywhere but KLIPY.</summary>
        private static string BuiltInKey
        {
            get
            {
                using (var file = Assembly.GetExecutingAssembly().GetManifestResourceStream("gifs.bin"))
                using (var data = new MemoryStream())
                {
                    file.CopyTo(data);
                    return Unscramble(data.ToArray());
                }
            }
        }

        /// <summary>The second half of the data is the key, mixed with the random bytes in the first half.
        /// This hides it from anyone searching the app's files for keys, but not from someone determined to work it out.</summary>
        public static string Unscramble(byte[] data)
        {
            int half = data.Length / 2;
            var text = Encoding.UTF8.GetString(data.Take(half).Zip(data.Skip(half), (a, b) => (byte)(a ^ b)).ToArray());
            return Regex.IsMatch(text, @"\A[A-Za-z0-9_-]+\z") ? text : null;
        }

        /// <summary>Search results, or what is trending when the query is empty.</summary>
        public async Task<Results> Page(int number, GifKind kind, string query, CancellationToken cancel)
        {
            if (key == null) throw new GifException(GifException.NoKey);
            var address = "https://api.klipy.com/api/v1/" + key + "/" + kind.Id + (query.Length == 0 ? "/trending?page=" : "/search?page=") + number
                + "&per_page=24&content_filter=high&format_filter=" + kind.Format;
            if (query.Length > 0) address += "&q=" + Uri.EscapeDataString(query);
            var data = await Fetch(new Uri(address), 4000000, cancel).ConfigureAwait(false);
            return Parse(Encoding.UTF8.GetString(data), kind);
        }

        public async Task<byte[]> Picture(Uri url, CancellationToken cancel)
        {
            if (!IsAllowed(url)) throw new GifException(GifException.Unusable);
            var data = await Fetch(url, 25000000, cancel).ConfigureAwait(false);
            if (!GifClip.IsSensible(data)) throw new GifException(GifException.Unusable);
            return data;
        }

        public static bool IsAllowed(Uri url)
        {
            return url != null && url.IsAbsoluteUri && url.Scheme == Uri.UriSchemeHttps && MediaHosts.Contains(url.Host)
                && url.IsDefaultPort && url.UserInfo.Length == 0;
        }

        private static Uri Allowed(object address)
        {
            Uri url;
            return Uri.TryCreate(address as string, UriKind.Absolute, out url) && IsAllowed(url) ? url : null;
        }

        public static Results Parse(string json, GifKind kind)
        {
            object body;
            try
            {
                body = Get(new JavaScriptSerializer { MaxJsonLength = 4000000 }.DeserializeObject(json), "data");
            }
            catch (Exception)
            {
                throw new GifException(GifException.Unusable);
            }
            var items = Get(body, "data") as IList;
            if (items == null) throw new GifException(GifException.Unusable);
            var results = new Results { Gifs = new List<Gif>(), HasNext = Equals(Get(body, "has_next"), true) };
            foreach (var item in items)
            {
                var file = Get(item, "file");
                var gif = new Gif
                {
                    Kind = kind, Slug = Get(item, "slug") as string, Title = Get(item, "title") as string ?? "Untitled",
                    Full = First(file, "md", "hd", "sm"), Preview = First(file, "sm", "xs", "md"),
                };
                // Skips anything that is not a complete picture, such as an advert.
                var type = Get(item, "type") as string;
                if (type != null && type != "ad" && gif.Slug != null && gif.Full != null && gif.Preview != null) results.Gifs.Add(gif);
            }
            return results;
        }

        /// <summary>The first size there is, moving if there is a choice. Null if it is somewhere it should not be.</summary>
        private static Uri First(object file, params string[] sizes)
        {
            var address = sizes.Select(size => Get(file, size)).Select(size => Get(size, "gif") ?? Get(size, "png"))
                .Select(found => Get(found, "url")).FirstOrDefault(url => url != null);
            return Allowed(address);
        }

        private static object Get(object from, string name)
        {
            var map = from as Dictionary<string, object>;
            object value;
            return map != null && map.TryGetValue(name, out value) ? value : null;
        }

        private async Task<byte[]> Fetch(Uri url, int limit, CancellationToken cancel)
        {
            using (var stop = CancellationTokenSource.CreateLinkedTokenSource(cancel))
            {
                stop.CancelAfter(TimeSpan.FromSeconds(60));
                try
                {
                    using (var reply = await web.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, stop.Token).ConfigureAwait(false))
                    using (stop.Token.Register(reply.Dispose))
                    {
                        if ((int)reply.StatusCode == 429) throw new GifException(GifException.Busy);
                        if (reply.StatusCode != HttpStatusCode.OK || reply.Content.Headers.ContentLength > limit)
                            throw new GifException(GifException.Unusable);
                        using (var stream = await reply.Content.ReadAsStreamAsync().ConfigureAwait(false))
                        using (var data = new MemoryStream())
                        {
                            var part = new byte[65536];
                            int count;
                            while ((count = await stream.ReadAsync(part, 0, part.Length, stop.Token).ConfigureAwait(false)) > 0)
                            {
                                if (data.Length + count > limit) throw new GifException(GifException.Unusable);
                                data.Write(part, 0, count);
                            }
                            return data.ToArray();
                        }
                    }
                }
                catch (GifException)
                {
                    throw;
                }
                catch (Exception)
                {
                    cancel.ThrowIfCancellationRequested();
                    throw new GifException(GifException.Offline);
                }
            }
        }

        // MARK: Favourites

        public static string Write(IEnumerable<Gif> gifs)
        {
            return new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.Serialize(gifs.Select(gif => new Dictionary<string, string>
            {
                { "kind", gif.Kind.Id }, { "slug", gif.Slug }, { "title", gif.Title },
                { "preview", gif.Preview.AbsoluteUri }, { "full", gif.Full.AbsoluteUri },
            }).ToList());
        }

        public static List<Gif> Read(string json)
        {
            try
            {
                return ((IList)new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(json)).Cast<object>().Select(item => new Gif
                {
                    Kind = GifKind.All.FirstOrDefault(kind => kind.Id == Get(item, "kind") as string),
                    Slug = Get(item, "slug") as string, Title = Get(item, "title") as string ?? "Untitled",
                    Preview = Allowed(Get(item, "preview")), Full = Allowed(Get(item, "full")),
                }).Where(gif => gif.Kind != null && gif.Slug != null && gif.Preview != null && gif.Full != null).ToList();
            }
            catch (Exception)  // Nothing saved yet, or not by Croppet.
            {
                return new List<Gif>();
            }
        }
    }

    /// <summary>A decoded picture, with one frame if it does not move. Times are in hundredths of a second, as in the file.</summary>
    internal sealed class GifClip
    {
        public readonly BitmapSource[] Frames;
        /// <summary>When each frame stops showing.</summary>
        public readonly int[] Ends;

        public int Duration { get { return Ends[Ends.Length - 1]; } }
        public bool IsMoving { get { return Frames.Length > 1; } }
        public Size Size { get { return new Size(Frames[0].PixelWidth, Frames[0].PixelHeight); } }

        public GifClip(BitmapSource[] frames, int[] ends)
        {
            Frames = frames;
            Ends = ends;
        }

        public int IndexAt(int time)
        {
            time %= Math.Max(Duration, 1);
            return Math.Max(0, Array.FindIndex(Ends, end => time < end));
        }

        private static bool IsGif(byte[] data)
        {
            var start = Encoding.ASCII.GetString(data, 0, Math.Min(6, data.Length));
            return start == "GIF87a" || start == "GIF89a";
        }

        private static bool IsPng(byte[] data)
        {
            return data.Take(8).SequenceEqual(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A });
        }

        private static Int32Rect Bounds(byte[] data)
        {
            if (data.Length < 24) return Int32Rect.Empty;
            if (IsGif(data)) return new Int32Rect(0, 0, data[6] | data[7] << 8, data[8] | data[9] << 8);
            if (!IsPng(data) || (data[16] | data[17] | data[20] | data[21]) != 0) return Int32Rect.Empty;
            return new Int32Rect(0, 0, data[18] << 8 | data[19], data[22] << 8 | data[23]);
        }

        /// <summary>Whether this says it is a GIF or PNG of a sensible size. Checked before Windows is asked to open it.</summary>
        public static bool IsSensible(byte[] data)
        {
            var size = Bounds(data);
            return size.Width >= 1 && size.Width <= 2000 && size.Height >= 1 && size.Height <= 2000;
        }

        /// <summary>Null if it can't be opened. Skips frames evenly when all of them would need too much memory.</summary>
        public static GifClip Open(byte[] data, double maxPixels = 60000000)
        {
            if (!IsSensible(data)) return null;
            try
            {
                return Decode(data, maxPixels);
            }
            catch (Exception)  // Windows has many ways to say that a file is broken.
            {
                return null;
            }
        }

        private static GifClip Decode(byte[] data, double maxPixels)
        {
            var size = Bounds(data);
            int width = size.Width, height = size.Height, stride = width * 4;
            const BitmapCreateOptions options = BitmapCreateOptions.PreservePixelFormat | BitmapCreateOptions.IgnoreColorProfile;
            using (var stream = new MemoryStream(data, false))
            {
                // Not caching means that no frame is unpacked before its size has been checked.
                var decoder = IsGif(data) ? (BitmapDecoder)new GifBitmapDecoder(stream, options, BitmapCacheOption.None)
                    : new PngBitmapDecoder(stream, options, BitmapCacheOption.None);
                int count = decoder.Frames.Count, time = 0;
                if (count < 1 || count > 2000) return null;
                int step = Math.Max(1, (int)Math.Ceiling((double)width * height * count / maxPixels));
                var frames = new List<BitmapSource>();
                var ends = new List<int>();
                var page = new byte[stride * height];
                for (int i = 0; i < count; i++)
                {
                    bool keep = i % step == 0;
                    if (keep && i > 0) ends.Add(time);

                    // Each frame is a patch over the ones before it.
                    var frame = decoder.Frames[i];
                    int w = frame.PixelWidth, h = frame.PixelHeight;
                    if (w > 2000 || h > 2000) return null;
                    var details = IsGif(data) ? frame.Metadata as BitmapMetadata : null;
                    int left = Number(details, "/imgdesc/Left"), top = Number(details, "/imgdesc/Top");
                    int delay = Number(details, "/grctlext/Delay"), disposal = Number(details, "/grctlext/Disposal");
                    const int clear = 2, putBack = 3;
                    var before = disposal == putBack ? (byte[])page.Clone() : null;
                    var patch = new byte[w * 4 * h];
                    new FormatConvertedBitmap(frame, PixelFormats.Pbgra32, null, 0).CopyPixels(patch, w * 4, 0);
                    int across = Math.Min(w, width - left), down = Math.Min(h, height - top);
                    for (int y = 0; y < down; y++)
                        for (int x = 0; x < across; x++)
                        {
                            int from = (y * w + x) * 4, to = ((y + top) * width + x + left) * 4;
                            if (patch[from + 3] != 0) Buffer.BlockCopy(patch, from, page, to, 4);
                        }

                    // Like browsers, treat "no delay" as a tenth of a second.
                    time += delay > 1 && delay < 6000 ? delay : 10;
                    if (keep)
                    {
                        var picture = BitmapSource.Create(width, height, 96, 96, PixelFormats.Pbgra32, null, page, stride);
                        picture.Freeze();
                        frames.Add(picture);
                    }
                    if (disposal == clear)
                        for (int y = 0; y < down && across > 0; y++) Array.Clear(page, ((y + top) * width + left) * 4, across * 4);
                    if (before != null) page = before;
                }
                ends.Add(time);
                return new GifClip(frames.ToArray(), ends.ToArray());
            }
        }

        private static int Number(BitmapMetadata details, string name)
        {
            return details != null && details.ContainsQuery(name) ? Convert.ToInt32(details.GetQuery(name)) : 0;
        }

        public void Draw(DrawingContext dc, Rect area, int time)
        {
            var smooth = new DrawingGroup();
            RenderOptions.SetBitmapScalingMode(smooth, BitmapScalingMode.HighQuality);
            smooth.Children.Add(new ImageDrawing(Frames[IndexAt(time)], area));
            smooth.Freeze();
            dc.DrawDrawing(smooth);
        }
    }

    /// <summary>What the GIF picker is showing, shared by every screen.</summary>
    internal sealed class GifLibrary
    {
        private const string EnabledSetting = "gifs", FavouritesSetting = "gifs.favourites";

        public readonly GifClient Client;
        public event Action Changed = delegate { };

        public string Query = "";
        /// <summary>Null shows the favourites.</summary>
        public GifKind Tab = GifKind.Gifs;
        /// <summary>The kind to go back to when a search starts from the favourites.</summary>
        public GifKind Kind { get; private set; }
        public readonly List<Gif> Found = new List<Gif>();
        public readonly List<Gif> Favourites;
        public string Problem { get; private set; }
        public bool IsLoading { get; private set; }
        private int? next;
        /// <summary>Replaced by each search, so a late answer to an old one is ignored.</summary>
        private CancellationTokenSource cancel = new CancellationTokenSource();

        public GifLibrary(GifClient client = null)
        {
            Client = client ?? new GifClient();
            Kind = GifKind.Gifs;
            using (var settings = Registry.CurrentUser.OpenSubKey(Command.Settings))
                Favourites = GifClient.Read(settings == null ? null : settings.GetValue(FavouritesSetting) as string);
        }

        /// <summary>On unless it is turned off in the dropdown.</summary>
        public static bool Enabled
        {
            get
            {
                using (var settings = Registry.CurrentUser.OpenSubKey(Command.Settings))
                    return settings == null || !Equals(settings.GetValue(EnabledSetting), 0);
            }
            set
            {
                using (var settings = Registry.CurrentUser.CreateSubKey(Command.Settings))
                    settings.SetValue(EnabledSetting, value ? 1 : 0, RegistryValueKind.DWord);
            }
        }

        public List<Gif> Shown { get { return Tab == null ? Favourites : Found; } }

        public void Cancel()
        {
            cancel.Cancel();
            cancel = new CancellationTokenSource();
        }

        public async void Reload()
        {
            Cancel();
            var token = cancel.Token;
            var tab = Tab;
            Changed();
            if (tab == null) return;
            // Wait for a pause in typing.
            if (Query.Length > 0) await Task.Delay(400);
            if (token.IsCancellationRequested) return;
            Kind = tab;
            Found.Clear();
            next = 1;
            Problem = null;
            LoadMore();
        }

        public async void LoadMore()
        {
            if (next == null) return;
            int number = next.Value;
            var token = cancel.Token;
            next = null;
            IsLoading = true;
            Changed();
            string problem = null;
            try
            {
                var page = await Client.Page(number, Kind, Query.Trim(), token);
                // A newer search has replaced this one, and will say when it is done.
                if (token.IsCancellationRequested) return;
                Found.AddRange(page.Gifs.Where(gif => Found.All(known => known.Id != gif.Id)).GroupBy(gif => gif.Id).Select(same => same.First()).ToList());
                if (page.HasNext && page.Gifs.Count > 0) next = number + 1;
                if (Found.Count == 0) problem = "Nothing found.";
            }
            catch (Exception error)
            {
                if (token.IsCancellationRequested) return;
                next = number;
                problem = Describe(error);
            }
            Problem = problem;
            IsLoading = false;
            Changed();
        }

        private static string Describe(Exception error) { return error is GifException ? error.Message : GifException.Unusable; }

        public bool IsFavourite(Gif gif) { return Favourites.Any(kept => kept.Id == gif.Id); }

        public void ToggleFavourite(Gif gif)
        {
            if (Favourites.RemoveAll(kept => kept.Id == gif.Id) == 0) Favourites.Insert(0, gif);
            using (var settings = Registry.CurrentUser.CreateSubKey(Command.Settings))
                settings.SetValue(FavouritesSetting, GifClient.Write(Favourites));
            Changed();
        }

        /// <summary>Downloads the full GIF, or says why it could not.</summary>
        public async Task<GifClip> Clip(Gif gif, CancellationToken token)
        {
            Problem = null;
            Changed();
            string problem;
            try
            {
                var data = await Client.Picture(gif.Full, token);
                var clip = await Task.Run(() => GifClip.Open(data));
                if (clip != null || token.IsCancellationRequested) return token.IsCancellationRequested ? null : clip;
                problem = GifException.Unusable;
            }
            catch (Exception error)
            {
                if (token.IsCancellationRequested) return null;
                problem = Describe(error);
            }
            Problem = problem;
            Changed();
            return null;
        }
    }
}
