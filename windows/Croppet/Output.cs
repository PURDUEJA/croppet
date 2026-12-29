using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Croppet
{
    /// <summary>The finished screenshot, ready to save.</summary>
    internal sealed class Output
    {
        public readonly byte[] Data;
        /// <summary>"png" or "gif".</summary>
        public readonly string Type;

        public Output(byte[] data, string type)
        {
            Data = data;
            Type = type;
        }
    }

    /// <summary>Everything needed to draw the selected area, so a GIF can be made away from the main thread.</summary>
    internal sealed class Picture
    {
        public BitmapSource Image;
        /// <summary>The selected area in the image's own pixels.</summary>
        public Int32Rect Area;
        /// <summary>Image pixels for each unit of WPF's coordinates.</summary>
        public double Scale;
        /// <summary>Where text wraps.</summary>
        public double Edge;
        public List<Annotation> Annotations;
        /// <summary>Everything outside this is see-through. Null keeps the whole area.</summary>
        public Geometry Outline;

        private Transform ToPixels { get { return new MatrixTransform(Scale, 0, 0, Scale, -Area.X, -Area.Y); } }

        /// <summary>Draws the area with every mark on it. A shrink below 1 makes the result smaller than the screen.
        /// Only a picture that is cut leaves out what is outside the outline.</summary>
        public BitmapSource Bitmap(int time = 0, double shrink = 1, bool cut = true)
        {
            var crop = new CroppedBitmap(Image, Area);
            cut = cut && Outline != null;
            if (Annotations.Count == 0 && shrink == 1 && !cut) return crop;
            int width = Math.Max(1, (int)(Area.Width * shrink)), height = Math.Max(1, (int)(Area.Height * shrink));
            var visual = new DrawingVisual();
            RenderOptions.SetBitmapScalingMode(visual, shrink < 1 ? BitmapScalingMode.HighQuality : BitmapScalingMode.NearestNeighbor);
            using (var dc = visual.RenderOpen())
            {
                if (shrink < 1) dc.PushTransform(new ScaleTransform((double)width / Area.Width, (double)height / Area.Height));
                if (cut)
                {
                    var outline = Outline.Clone();
                    outline.Transform = ToPixels;
                    dc.PushClip(outline);
                }
                dc.DrawImage(crop, new Rect(0, 0, Area.Width, Area.Height));
                dc.PushTransform(ToPixels);
                foreach (var mark in Annotations) mark.Draw(dc, Edge, time);
            }
            var target = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
            target.Render(visual);
            return target;
        }

        /// <summary>Which pixels are inside the outline. A GIF's are either there or not, so they are cut out separately, without soft edges.</summary>
        private bool[] Inside(int width, int height)
        {
            var visual = new DrawingVisual();
            using (var dc = visual.RenderOpen())
            {
                dc.PushTransform(new ScaleTransform((double)width / Area.Width, (double)height / Area.Height));
                dc.PushTransform(ToPixels);
                dc.DrawGeometry(Brushes.White, null, Outline);
            }
            var target = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
            target.Render(visual);
            var pixels = new byte[width * 4 * height];
            target.CopyPixels(pixels, width * 4, 0);
            var inside = new bool[width * height];
            for (int i = 0; i < inside.Length; i++) inside[i] = pixels[i * 4 + 3] >= 128;
            return inside;
        }

        /// <summary>When each frame of the finished GIF starts, and when the last one ends. Runs for as long as the longest GIF.</summary>
        public static List<int> Times(ICollection<GifClip> clips)
        {
            int total = clips.Max(clip => clip.Duration);
            var changes = new SortedSet<int>();
            foreach (var clip in clips.Where(c => c.Duration > 0))
                for (int start = 0; start < total; start += clip.Duration)
                    foreach (var end in clip.Ends) if (start + end < total) changes.Add(start + end);
            // Viewers slow down frames shorter than 2, and a very long GIF would be too big to share.
            int gap = Math.Max(2, total / 200);
            var times = new List<int> { 0 };
            foreach (var time in changes) if (time - times.Last() >= gap && total - time >= 2) times.Add(time);
            times.Add(total);
            return times;
        }

        /// <summary>Large areas are shrunk so that the file stays a reasonable size. Null if it was cancelled.</summary>
        public byte[] Gif(CancellationToken cancel, double maxPixels = 40000000)
        {
            var times = Times(Annotations.Where(mark => mark.Clip != null).Select(mark => mark.Clip).ToList());
            int count = times.Count - 1;
            double shrink = Math.Min(1, Math.Sqrt(maxPixels / ((double)Area.Width * Area.Height * count)));
            GifWriter file = null;
            bool[] inside = null;
            for (int i = 0; i < count; i++)
            {
                if (cancel.IsCancellationRequested) return null;
                var frame = Bitmap(times[i], shrink, false);
                if (file == null)
                {
                    file = new GifWriter(frame.PixelWidth, frame.PixelHeight);
                    if (Outline != null) inside = Inside(frame.PixelWidth, frame.PixelHeight);
                }
                file.Add(frame, times[i + 1] - times[i], inside);
            }
            return file.Finish();
        }

        /// <summary>Makes the GIF on a thread of its own, set up the way WPF needs in order to draw text. Null if it was cancelled or failed.</summary>
        public Task<byte[]> MakeGif(CancellationToken cancel)
        {
            var done = new TaskCompletionSource<byte[]>();
            var thread = new Thread(() =>
            {
                byte[] data = null;
                try
                {
                    data = Gif(cancel);
                }
                catch (Exception)  // Most likely out of memory. The caller beeps.
                {
                }
                Dispatcher.CurrentDispatcher.InvokeShutdown();
                done.SetResult(data);
            });
            thread.IsBackground = true;
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            return done.Task;
        }
    }

    /// <summary>Writes a GIF that repeats for ever. Windows' own writer can't store how long each frame lasts.</summary>
    internal sealed class GifWriter
    {
        private readonly MemoryStream file = new MemoryStream();
        private readonly int width, height;

        public GifWriter(int width, int height)
        {
            this.width = width;
            this.height = height;
            Write(Encoding.ASCII.GetBytes("GIF89a"));
            Number(width);
            Number(height);
            Write(0x70, 0, 0);
            Write(0x21, 0xFF, 11);
            Write(Encoding.ASCII.GetBytes("NETSCAPE2.0"));
            Write(3, 1, 0, 0, 0);
        }

        /// <summary>The time is in hundredths of a second. Pixels that are not inside are see-through; null keeps them all.</summary>
        public void Add(BitmapSource frame, int time, bool[] inside = null)
        {
            const byte seeThrough = 255;
            var opaque = new FormatConvertedBitmap(frame, PixelFormats.Bgr32, null, 0);
            var palette = new BitmapPalette(opaque, inside == null ? 256 : seeThrough);
            var pixels = new byte[width * height];
            new FormatConvertedBitmap(opaque, PixelFormats.Indexed8, palette, 0).CopyPixels(pixels, width, 0);
            if (inside != null)
                for (int i = 0; i < pixels.Length; i++) if (!inside[i]) pixels[i] = seeThrough;
            var colors = new byte[768];
            for (int i = 0; i < palette.Colors.Count && i < 256; i++)
            {
                colors[i * 3] = palette.Colors[i].R;
                colors[i * 3 + 1] = palette.Colors[i].G;
                colors[i * 3 + 2] = palette.Colors[i].B;
            }
            Write(0x21, 0xF9, 4, (byte)(inside == null ? 4 : 5));
            Number(time);
            Write(seeThrough, 0, 0x2C, 0, 0, 0, 0);
            Number(width);
            Number(height);
            Write(0x87);
            Write(colors);
            Compress(pixels, file);
        }

        public byte[] Finish()
        {
            Write(0x3B);
            return file.ToArray();
        }

        private void Write(params byte[] bytes) { file.Write(bytes, 0, bytes.Length); }
        private void Number(int value) { Write((byte)value, (byte)(value >> 8)); }

        /// <summary>The compression GIF uses, LZW: runs seen before are replaced by codes that grow from 9 to 12 bits.</summary>
        internal static void Compress(byte[] pixels, Stream to)
        {
            const int clear = 256, end = 257, size = 8192;
            int[] keys = new int[size], codes = new int[size];
            byte[] block = new byte[256];
            int filled = 0, held = 0, bits = 0, width = 9, next = 258;
            Action flush = () =>
            {
                block[0] = (byte)filled;
                to.Write(block, 0, filled + 1);
                filled = 0;
            };
            Action<int> put = code =>
            {
                held |= code << bits;
                bits += width;
                while (bits >= 8)
                {
                    block[++filled] = (byte)held;
                    held >>= 8;
                    bits -= 8;
                    if (filled == 255) flush();
                }
            };
            to.WriteByte(8);
            put(clear);
            int run = pixels[0];
            for (int i = 1; i < pixels.Length; i++)
            {
                int key = (run << 8 | pixels[i]) + 1;
                int slot = (key ^ key >> 7) & size - 1;
                while (keys[slot] != 0 && keys[slot] != key) slot = slot + 1 & size - 1;
                if (keys[slot] == key)
                {
                    run = codes[slot];
                    continue;
                }
                put(run);
                if (next < 4096)
                {
                    if (next == 1 << width) width++;
                    keys[slot] = key;
                    codes[slot] = next++;
                }
                else
                {
                    put(clear);
                    Array.Clear(keys, 0, size);
                    width = 9;
                    next = 258;
                }
                run = pixels[i];
            }
            put(run);
            if (next == 1 << width && width < 12) width++;
            put(end);
            if (bits > 0) block[++filled] = (byte)held;
            if (filled > 0) flush();
            to.WriteByte(0);
        }
    }

    /// <summary>A copied GIF. It goes on the clipboard at once as a promise, and pasting waits for it if it is still being made.
    /// Apps such as Discord only keep a pasted GIF moving when it is a file, so it is offered as a temporary file too.</summary>
    internal sealed class CopiedGif : IDataObject
    {
        /// <summary>The tests use a different place.</summary>
        internal static string Folder = Path.Combine(Path.GetTempPath(), "io.github.purdueja.croppet.copied");
        private const string Cloud = "CanUploadToCloudClipboard";
        private static readonly string[] Formats = { DataFormats.FileDrop, "GIF", Cloud };
        private static CopiedGif current;

        private readonly CancellationTokenSource cancel = new CancellationTokenSource();
        private readonly Task<byte[]> work;
        private readonly DataObject offer;
        private string file;

        internal CopiedGif(Picture picture)
        {
            work = picture.MakeGif(cancel.Token);
            offer = new DataObject(this);
        }

        /// <summary>Throws if another app is holding the clipboard.</summary>
        public static void Copy(Picture picture)
        {
            var gif = new CopiedGif(picture);
            try
            {
                Clipboard.SetDataObject(gif.offer, false);
            }
            catch (ExternalException)
            {
                gif.cancel.Cancel();
                throw;
            }
            if (current != null) current.cancel.Cancel();
            Clear();
            current = gif;
        }

        /// <summary>Called when Croppet quits, so that the GIF can still be pasted afterwards.</summary>
        public static void Finish()
        {
            try
            {
                if (current != null && Clipboard.IsCurrent(current.offer)) Clipboard.Flush();
            }
            catch (ExternalException)
            {
            }
        }

        public static void Clear()
        {
            try
            {
                if (Directory.Exists(Folder)) Directory.Delete(Folder, true);
            }
            catch (IOException)  // Another app is still reading it. It goes next time.
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        /// <summary>Called when something is pasted.</summary>
        public object GetData(string format, bool convert)
        {
            // Keeps Windows from sending the picture to the user's other devices.
            if (format == Cloud) return new MemoryStream(new byte[4]);
            if (!GetDataPresent(format)) return null;
            var data = work.Result;
            if (data == null) return null;
            if (format != DataFormats.FileDrop) return new MemoryStream(data);
            if (file == null)
            {
                // A new folder each time, in case another app still has the last file open.
                var folder = Path.Combine(Folder, Path.GetRandomFileName());
                Directory.CreateDirectory(folder);
                var path = Path.Combine(folder, "Screenshot.gif");
                File.WriteAllBytes(path, data);
                file = path;
            }
            return new[] { file };
        }

        public object GetData(string format) { return GetData(format, false); }
        public object GetData(Type format) { return GetData(format.FullName, false); }
        public bool GetDataPresent(string format) { return Formats.Contains(format); }
        public bool GetDataPresent(string format, bool convert) { return GetDataPresent(format); }
        public bool GetDataPresent(Type format) { return GetDataPresent(format.FullName); }
        public string[] GetFormats() { return (string[])Formats.Clone(); }
        public string[] GetFormats(bool convert) { return GetFormats(); }
        public void SetData(object data) { throw new NotSupportedException(); }
        public void SetData(string format, object data) { throw new NotSupportedException(); }
        public void SetData(string format, object data, bool convert) { throw new NotSupportedException(); }
        public void SetData(Type format, object data) { throw new NotSupportedException(); }
    }
}
