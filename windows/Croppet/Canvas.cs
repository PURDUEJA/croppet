using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Media;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Croppet
{
    /// <summary>The layer over the frozen screen: selecting an area, marking it up, producing the final image.</summary>
    internal sealed class MarkupCanvas : Canvas
    {
        private enum DragKind { None, Select, Lasso, Move, Resize, Draw, MoveGif, ResizeGif }

        private readonly BitmapSource image;
        private readonly ToolState state;
        /// <summary>Asked before a new selection starts, so another screen can give up its own or refuse.</summary>
        public Func<bool> MayStartSelection = () => true;
        public Action OnClose = delegate { };
        public Action OnCopy = delegate { };
        public Action<Output> OnSave = delegate { };

        /// <summary>Copies as soon as an area is selected, without showing any tools.</summary>
        public bool CopiesAtOnce;

        public Rect? Selection { get; private set; }
        /// <summary>The outline drawn with the right button, as fractions of the selection, so it moves and stretches with it.</summary>
        private List<Point> lasso;
        /// <summary>Every point the right button has been dragged through.</summary>
        private List<Point> trail;
        /// <summary>Where the right button went down, until it is clear whether this is a click or a lasso.</summary>
        private Point? rightPress;
        private Point lastPoint;
        public readonly List<Annotation> Annotations = new List<Annotation>();
        public TextBox Editor { get; private set; }
        /// <summary>The finished text being changed in the editor. It stays in the list, hidden, until the editor closes.</summary>
        private Annotation edited;
        /// <summary>Where the text being typed starts, and how far the box insets it.</summary>
        private double editorX, editorInset;
        public readonly Toolbar Toolbar;
        private Picker? picker;
        private Annotation draft;
        private DragKind drag;
        private Point dragStart;
        private Rect original;
        private int handle;
        /// <summary>The GIF being moved or resized.</summary>
        private Annotation held;
        /// <summary>Set while a GIF is being made to be saved.</summary>
        private CancellationTokenSource export;
        private readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(33) };
        private List<int> shownFrames = new List<int>();

        public MarkupCanvas(BitmapSource image, ToolState state)
        {
            if (image.CanFreeze) image.Freeze();  // So that other threads can use it.
            this.image = image;
            this.state = state;
            Background = Brushes.Transparent;  // So clicks land here even where nothing is drawn.
            Focusable = true;
            FocusVisualStyle = null;
            ClipToBounds = true;
            Toolbar = new Toolbar(state)
            {
                Toggle = TogglePicker, Changed = ToolChanged, Undo = Undo, Copy = CopyImage, Save = SaveImage,
                Close = () => OnClose(), AddGif = Add, Visibility = Visibility.Collapsed,
            };
            SetZIndex(Toolbar, 1);
            Children.Add(Toolbar);
            SizeChanged += (s, e) => Refresh();
            timer.Tick += (s, e) => ShowNextFrames();
        }

        /// <summary>Real pixels for each unit of WPF's coordinates: 1.5 on a screen set to 150%.</summary>
        private double PixelScale { get { return image.PixelWidth / ActualWidth; } }

        // MARK: Selection

        public void Select(Rect? area)
        {
            Selection = area;
            lasso = null;
            if (area == null) picker = null;
            Refresh();
        }

        /// <summary>The lasso's outline on the screen. Null when the selection is a plain box.</summary>
        private Geometry Outline
        {
            get
            {
                if (Selection == null || lasso == null) return null;
                var s = Selection.Value;
                var points = lasso.Select(p => new Point(s.X + p.X * s.Width, s.Y + p.Y * s.Height)).ToList();
                // Lines that cross leave no holes.
                var shape = new StreamGeometry { FillRule = FillRule.Nonzero };
                using (var line = shape.Open())
                {
                    line.BeginFigure(points[0], true, true);
                    line.PolyLineTo(points, true, true);
                }
                shape.Freeze();
                return shape;
            }
        }

        private void FollowTrail()
        {
            var box = new Rect(new Point(trail.Min(p => p.X), trail.Min(p => p.Y)), new Point(trail.Max(p => p.X), trail.Max(p => p.Y)));
            Selection = box;
            lasso = trail.Select(p => new Point((p.X - box.X) / Math.Max(box.Width, 1), (p.Y - box.Y) / Math.Max(box.Height, 1))).ToList();
        }

        /// <summary>Where the opposite corner goes to make a square, as large as the drag but never past the edge of the screen.</summary>
        private Point Square(Point from, Point to)
        {
            bool left = to.X < from.X, up = to.Y < from.Y;
            double room = Math.Min(left ? from.X : ActualWidth - from.X, up ? from.Y : ActualHeight - from.Y);
            double side = Math.Min(Math.Max(Math.Abs(to.X - from.X), Math.Abs(to.Y - from.Y)), room);
            return new Point(from.X + (left ? -side : side), from.Y + (up ? -side : side));
        }

        private static readonly Point[] HandleSpots =
        {
            new Point(0, 0), new Point(0.5, 0), new Point(1, 0), new Point(0, 0.5),
            new Point(1, 0.5), new Point(0, 1), new Point(0.5, 1), new Point(1, 1),
        };
        private static readonly Cursor[] HandleCursors =
        {
            Cursors.SizeNWSE, Cursors.SizeNS, Cursors.SizeNESW, Cursors.SizeWE,
            Cursors.SizeWE, Cursors.SizeNESW, Cursors.SizeNS, Cursors.SizeNWSE,
        };

        private static IEnumerable<Point> HandleCenters(Rect r)
        {
            return HandleSpots.Select(s => new Point(r.X + r.Width * s.X, r.Y + r.Height * s.Y));
        }

        private int HandleAt(Point p)
        {
            return Selection == null ? -1 : HandleCenters(Selection.Value).ToList()
                .FindIndex(c => Math.Abs(c.X - p.X) <= 7 && Math.Abs(c.Y - p.Y) <= 7);
        }

        /// <summary>Keeps a point on the screen and on a whole pixel.</summary>
        private Point Snap(Point p)
        {
            double scale = PixelScale;
            return new Point(Math.Round(Clamp(p.X, 0, ActualWidth) * scale) / scale, Math.Round(Clamp(p.Y, 0, ActualHeight) * scale) / scale);
        }

        private static double Clamp(double value, double low, double high) { return Math.Max(low, Math.Min(value, high)); }

        // MARK: GIFs

        private static readonly Stopwatch Clock = Stopwatch.StartNew();

        /// <summary>Hundredths of a second, for choosing which frame to show.</summary>
        public static int Now { get { return (int)(Clock.ElapsedMilliseconds / 10); } }

        /// <summary>Stickers and emojis that keep still can go in a PNG.</summary>
        private bool IsMoving { get { return Annotations.Any(mark => mark.Clip != null && mark.Clip.IsMoving); } }

        private static readonly Point[] GifCorners = { new Point(0, 0), new Point(1, 0), new Point(0, 1), new Point(1, 1) };
        private static readonly Cursor[] GifCursors = { Cursors.SizeNWSE, Cursors.SizeNESW, Cursors.SizeNESW, Cursors.SizeNWSE };

        private static Point Corner(int index, Rect r)
        {
            return new Point(r.X + r.Width * GifCorners[index].X, r.Y + r.Height * GifCorners[index].Y);
        }

        /// <summary>The topmost GIF here that can be moved, and its corner if that is what is here, else -1.</summary>
        private Annotation GifAt(Point p, out int corner)
        {
            corner = -1;
            if (state.Tool != null || Selection == null || !Selection.Value.Contains(p)) return null;
            foreach (var mark in Annotations.Where(m => m.Clip != null).Reverse())
            {
                corner = Enumerable.Range(0, 4).Select(i => Corner(i, mark.Area)).ToList()
                    .FindIndex(c => Math.Abs(c.X - p.X) <= 7 && Math.Abs(c.Y - p.Y) <= 7);
                if (corner >= 0 || mark.Area.Contains(p)) return mark;
            }
            return null;
        }

        /// <summary>Puts a GIF in the middle of the selection, ready to be moved.</summary>
        public void Add(GifClip clip)
        {
            if (Selection == null) return;
            CommitText();
            var s = Selection.Value;
            double fit = Math.Min(1, Math.Min(s.Width * 0.5 / clip.Size.Width, s.Height * 0.5 / clip.Size.Height));
            var size = new Size(Math.Max(clip.Size.Width * fit, 1), Math.Max(clip.Size.Height * fit, 1));
            Annotations.Add(new Annotation
            {
                Clip = clip, Area = new Rect(new Point(s.X + (s.Width - size.Width) / 2, s.Y + (s.Height - size.Height) / 2), size),
            });
            state.Tool = null;
            picker = null;
            Refresh();
        }

        private void ShowNextFrames()
        {
            if (PresentationSource.FromVisual(this) == null) timer.Stop();  // The overlay has closed.
            int now = Now;
            var frames = Annotations.Where(mark => mark.Clip != null).Select(mark => mark.Clip.IndexAt(now)).ToList();
            if (!frames.SequenceEqual(shownFrames)) InvalidateVisual();
            shownFrames = frames;
        }

        /// <summary>Called when the overlay closes.</summary>
        public void Stop()
        {
            if (export != null) export.Cancel();
            export = null;
            timer.Stop();
            picker = null;
            if (Toolbar.Gifs.IsOpen) Toolbar.Gifs.Close();
        }

        /// <summary>Gives the keyboard to whatever is being typed in, else to the shortcuts.</summary>
        public void TakeKeyboard()
        {
            if (Toolbar.Gifs.IsOpen) Toolbar.Gifs.Search.Focus();
            else if (Editor == null) Focus();
        }

        // MARK: Mouse

        protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
        {
            e.Handled = true;
            if (drag == DragKind.Lasso) return;
            Press(e.GetPosition(this));
            if (drag != DragKind.None) CaptureMouse();
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            var p = e.GetPosition(this);
            if (e.RightButton != MouseButtonState.Pressed) rightPress = null;
            if (rightPress != null)
            {
                RightDragTo(p);
                if (drag == DragKind.Lasso) CaptureMouse();
            }
            else if (drag != DragKind.None) DragTo(p, IsShiftDown);
            else Cursor = CursorAt(p);
        }

        private static bool IsShiftDown { get { return (Keyboard.Modifiers & ModifierKeys.Shift) != 0; } }

        /// <summary>Shift takes effect at once, even while the mouse is still.</summary>
        private void ShiftChanged(Key key)
        {
            if ((key == Key.LeftShift || key == Key.RightShift) && (drag == DragKind.Select || drag == DragKind.Resize)) DragTo(lastPoint, IsShiftDown);
        }

        protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e) { if (drag != DragKind.Lasso) ReleaseMouseCapture(); }

        // Also covers a drag cut short, for example by Alt+Tab.
        protected override void OnLostMouseCapture(MouseEventArgs e) { if (e.OriginalSource == this) Release(); }

        protected override void OnPreviewMouseRightButtonDown(MouseButtonEventArgs e)
        {
            e.Handled = true;
            if (!Toolbar.IsMouseOver) RightPress(e.GetPosition(this));
        }

        /// <summary>Outside the selection, the right button can draw a lasso.</summary>
        public void RightPress(Point p)
        {
            rightPress = null;
            if (export != null || drag != DragKind.None || Annotations.Count > 0 || Editor != null) return;
            if (Selection == null || !Selection.Value.Contains(p)) rightPress = Snap(p);
        }

        public void RightDragTo(Point p)
        {
            if (rightPress != null && (p - rightPress.Value).Length >= 4 && MayStartSelection())
            {
                trail = new List<Point> { rightPress.Value };
                rightPress = null;
                Select(null);
                drag = DragKind.Lasso;
            }
            if (drag == DragKind.Lasso) DragTo(p);
        }

        // Right-clicking while typing should offer to copy the image, not the text.
        protected override void OnPreviewMouseRightButtonUp(MouseButtonEventArgs e)
        {
            e.Handled = true;
            rightPress = null;
            if (drag == DragKind.Lasso) ReleaseMouseCapture();
            else if (drag == DragKind.None && !Toolbar.IsMouseOver) OpenMenu(e);
        }

        private void OpenMenu(MouseButtonEventArgs e)
        {
            if (export != null) return;
            var menu = Menu(e.GetPosition(this));
            menu.PlacementTarget = this;
            menu.IsOpen = true;
        }

        public void Press(Point p)
        {
            if (export != null) return;
            rightPress = null;
            p = Snap(p);
            if (picker != null)
            {
                picker = null;
                Refresh();
                return;
            }
            bool wasEditing = Editor != null;
            CommitText();

            handle = HandleAt(p);
            dragStart = p;
            int corner;
            var gif = GifAt(p, out corner);
            if (handle >= 0)
            {
                drag = DragKind.Resize;
                original = Selection.Value;
            }
            else if (gif != null)
            {
                held = gif;
                original = gif.Area;
                handle = corner;
                drag = corner < 0 ? DragKind.MoveGif : DragKind.ResizeGif;
            }
            else if (Selection != null && Selection.Value.Contains(p))
            {
                if (state.Tool == null)
                {
                    drag = DragKind.Move;
                    original = Selection.Value;
                }
                else if (state.Tool == Tool.Text)
                {
                    var text = Annotations.LastOrDefault(mark => mark.TextBounds(Selection.Value.Right).Contains(p));
                    if (text != null) EditText(text, p);
                    else if (!wasEditing) BeginText(p);
                    return;
                }
                else
                {
                    draft = new Annotation { Tool = state.Tool.Value, Color = state.Color, Width = state.Width, Points = new List<Point> { p } };
                    drag = DragKind.Draw;
                }
            }
            else if (Annotations.Count == 0 && !wasEditing && MayStartSelection())
            {
                Selection = null;
                lasso = null;
                drag = DragKind.Select;
            }
            Refresh();
        }

        public void DragTo(Point p, bool square = false)
        {
            p = lastPoint = Snap(p);
            var r = original;
            switch (drag)
            {
                case DragKind.None:
                    return;
                case DragKind.Select:
                    Selection = new Rect(dragStart, square ? Square(dragStart, p) : p);
                    break;
                case DragKind.Lasso:
                    if (p == trail.Last()) return;
                    trail.Add(p);
                    FollowTrail();
                    break;
                case DragKind.Move:
                    Selection = new Rect(Clamp(r.X + p.X - dragStart.X, 0, ActualWidth - r.Width),
                                         Clamp(r.Y + p.Y - dragStart.Y, 0, ActualHeight - r.Height), r.Width, r.Height);
                    break;
                case DragKind.Resize:
                    var spot = HandleSpots[handle];
                    if (square && spot.X != 0.5 && spot.Y != 0.5)
                        p = Square(new Point(spot.X == 0 ? r.Right : r.Left, spot.Y == 0 ? r.Bottom : r.Top), p);
                    Selection = new Rect(new Point(spot.X == 0 ? p.X : r.Left, spot.Y == 0 ? p.Y : r.Top),
                                         new Point(spot.X == 1 ? p.X : r.Right, spot.Y == 1 ? p.Y : r.Bottom));
                    break;
                case DragKind.MoveGif:
                    // Its middle stays inside the selection, so it can always be picked up again.
                    var s = Selection.Value;
                    double x = Clamp(r.X + r.Width / 2 + p.X - dragStart.X, s.Left, s.Right);
                    double y = Clamp(r.Y + r.Height / 2 + p.Y - dragStart.Y, s.Top, s.Bottom);
                    held.Area = new Rect(x - r.Width / 2, y - r.Height / 2, r.Width, r.Height);
                    break;
                case DragKind.ResizeGif:
                    var corner = GifCorners[handle];
                    var still = Corner(3 - handle, r);
                    double shape = r.Width / r.Height, across = corner.X == 1 ? p.X - still.X : still.X - p.X, down = corner.Y == 1 ? p.Y - still.Y : still.Y - p.Y;
                    double width = Math.Max(Math.Max(across, down * shape), Math.Max(20, 20 * shape));
                    held.Area = new Rect(still, new Point(still.X + (corner.X == 1 ? width : -width), still.Y + (corner.Y == 1 ? width : -width) / shape));
                    break;
                case DragKind.Draw:
                    if (draft.Tool != Tool.Pen && draft.Tool != Tool.Highlighter && draft.Points.Count > 1) draft.Points.RemoveAt(1);
                    draft.Points.Add(p);
                    break;
            }
            Refresh();
        }

        public void Release()
        {
            if (drag == DragKind.None) return;
            if (draft != null && draft.Points.Count > 1) Annotations.Add(draft);
            draft = null;
            held = null;
            drag = DragKind.None;
            if (Selection != null && (Selection.Value.Width < 3 || Selection.Value.Height < 3)) Select(null);
            Refresh();
            if (CopiesAtOnce && Selection != null) CopyImage();
        }

        private Cursor CursorAt(Point p)
        {
            int over = HandleAt(p);
            if (over >= 0) return HandleCursors[over];
            int corner;
            if (GifAt(p, out corner) != null && corner >= 0) return GifCursors[corner];
            if (Selection != null && Selection.Value.Contains(p))
            {
                if (state.Tool == null) return Cursors.SizeAll;
                if (state.Tool == Tool.Text) return Cursors.IBeam;
            }
            return Cursors.Cross;
        }

        /// <summary>The point is where the click was, to offer removing a GIF there.</summary>
        public ContextMenu Menu(Point? at = null)
        {
            var menu = new ContextMenu { Resources = Look.Styles(Look.AppsAreDark) };
            Action<string, string, bool, Action> add = (title, keys, enabled, action) =>
            {
                var item = new MenuItem { Header = title, InputGestureText = keys, IsEnabled = enabled };
                item.Click += (s, e) => action();
                menu.Items.Add(item);
            };
            Action line = () => menu.Items.Add(new Separator { Style = (Style)menu.Resources["MenuLine"] });
            add("Copy", Command.Copy.Shortcut.Label, Selection != null, CopyImage);
            add("Save…", Command.Save.Shortcut.Label, Selection != null, SaveImage);
            line();
            add("Undo", Command.Undo.Shortcut.Label, Annotations.Count > 0 || Editor != null, Undo);
            int corner;
            var gif = at == null ? null : GifAt(at.Value, out corner);
            if (gif != null)
                add("Remove Picture", "", true, () =>
                {
                    Annotations.Remove(gif);
                    Refresh();
                });
            add("Select Entire Screen", Command.SelectAll.Shortcut.Label, Annotations.Count == 0, SelectEverything);
            line();
            add("Cancel", "Esc", true, () => OnClose());
            return menu;
        }

        // MARK: Keyboard

        protected override void OnPreviewKeyDown(KeyEventArgs e)
        {
            ShiftChanged(e.Key);
            var modifiers = Keyboard.Modifiers;
            // While composing Chinese, Japanese or Korean text, Esc and friends belong to the input method.
            if (e.Key == Key.ImeProcessed && modifiers == ModifierKeys.None) return;
            // AltGr reaches us as Ctrl+Alt, but while typing it is for characters such as @ and €.
            if (TypingIn != null && Keyboard.IsKeyDown(Key.RightAlt)) return;
            e.Handled = Perform(modifiers, Shortcut.KeyOf(e));
        }

        // Windows reports Print Screen only when it is let go.
        protected override void OnPreviewKeyUp(KeyEventArgs e)
        {
            ShiftChanged(e.Key);
            if (Shortcut.KeyOf(e) == Key.Snapshot) e.Handled = Perform(Keyboard.Modifiers, Key.Snapshot);
        }

        /// <summary>The box being typed in, on the picture or in the GIF search.</summary>
        private TextBox TypingIn { get { return Editor ?? (Toolbar.Gifs.Search.IsKeyboardFocused ? Toolbar.Gifs.Search : null); } }

        public bool Perform(ModifierKeys modifiers, Key key)
        {
            if (key == Key.Escape && modifiers == ModifierKeys.None)
            {
                if (picker == Picker.Gif) TogglePicker(Picker.Gif);
                else if (Editor != null) CommitText();
                else OnClose();
                return true;
            }
            if (export != null) return false;
            var shortcut = Shortcut.From(modifiers, key);
            if (shortcut == null) return false;
            var typing = TypingIn;
            // While typing, the usual text editing keys come first.
            if (typing != null && modifiers == ModifierKeys.Control)
            {
                if (key == Key.V || key == Key.A) return false;
                if ((key == Key.C || key == Key.X) && typing.SelectionLength > 0) return false;
            }
            var command = Command.Using(shortcut);
            if (command == Command.Copy) CopyImage();
            else if (command == Command.Save) SaveImage();
            else if (command == Command.Undo) Undo();
            else if (command == Command.SelectAll)
            {
                if (Annotations.Count == 0 && Editor == null) SelectEverything();
            }
            else return false;
            return true;
        }

        // MARK: Actions

        public void SelectEverything()
        {
            if (!MayStartSelection()) return;
            Select(new Rect(0, 0, ActualWidth, ActualHeight));
            if (CopiesAtOnce) CopyImage();
        }

        /// <summary>While typing, this drops what was typed; otherwise the last mark.</summary>
        public void Undo()
        {
            picker = null;
            if (Editor != null) RemoveEditor();
            else if (Annotations.Count > 0) Annotations.RemoveAt(Annotations.Count - 1);
            Refresh();
        }

        public void CopyImage()
        {
            CommitText();
            var picture = Picture;
            if (picture == null) return;
            try
            {
                // A GIF is copied at once, and made while the person gets on with things.
                if (IsMoving) CopiedGif.Copy(picture);
                else Clipboard.SetDataObject(ClipboardData(Render()), true);
            }
            catch (ExternalException)  // Another app is holding the clipboard.
            {
                SystemSounds.Beep.Play();
                return;
            }
            OnCopy();
            OnClose();
        }

        public static DataObject ClipboardData(BitmapSource picture)
        {
            var data = new DataObject();
            data.SetImage(OnWhite(picture));
            data.SetData("PNG", new MemoryStream(Png(picture)));
            // Keeps Windows from sending the picture to the user's other devices.
            data.SetData("CanUploadToCloudClipboard", new MemoryStream(new byte[4]));
            return data;
        }

        /// <summary>For apps that take only plain bitmaps, where see-through parts would turn black.</summary>
        private static BitmapSource OnWhite(BitmapSource picture)
        {
            if (picture.Format != PixelFormats.Bgra32) return picture;
            int width = picture.PixelWidth, height = picture.PixelHeight, stride = (width * 3 + 3) / 4 * 4;
            byte[] from = new byte[width * 4 * height], to = new byte[stride * height];
            picture.CopyPixels(from, width * 4, 0);
            for (int y = 0; y < height; y++)
                for (int x = 0; x < width; x++)
                {
                    int i = (y * width + x) * 4, alpha = from[i + 3];
                    for (int c = 0; c < 3; c++) to[y * stride + x * 3 + c] = (byte)((from[i + c] * alpha + 255 * (255 - alpha)) / 255);
                }
            return BitmapSource.Create(width, height, picture.DpiX, picture.DpiY, PixelFormats.Bgr24, null, to, stride);
        }

        public void SaveImage()
        {
            if (IsMoving)
            {
                SaveGif();
                return;
            }
            picker = null;
            Refresh();
            var result = Render();
            if (result != null) OnSave(new Output(Png(result), "png"));
        }

        /// <summary>Makes the moving version in the background, then hands it over unless the overlay has closed.</summary>
        private async void SaveGif()
        {
            CommitText();
            var picture = Picture;
            if (export != null || picture == null) return;
            picker = null;
            var stop = export = new CancellationTokenSource();
            Refresh();
            var data = await picture.MakeGif(stop.Token);
            if (stop.IsCancellationRequested) return;
            export = null;
            Refresh();
            if (data != null) OnSave(new Output(data, "gif"));
            else SystemSounds.Beep.Play();
        }

        public void TogglePicker(Picker kind)
        {
            picker = picker == kind ? (Picker?)null : kind;
            if (picker == Picker.Gif) CommitText();
            Refresh();
            if (picker != Picker.Gif) return;
            // Lets the user search without clicking the box.
            Toolbar.Gifs.Search.Focus();
        }

        private void ToolChanged()
        {
            picker = null;
            if (state.Tool != Tool.Text) CommitText();
            if (Editor != null) StyleEditor();
            Refresh();
        }

        // MARK: Text

        private void BeginText(Point p, string text = "")
        {
            Editor = new TextBox
            {
                AcceptsReturn = true, AcceptsTab = true, IsUndoEnabled = false, Background = null, BorderThickness = new Thickness(0),
                Padding = new Thickness(0), FontFamily = Annotation.Face.FontFamily, FontWeight = Annotation.Face.Weight,
                FocusVisualStyle = null, MinWidth = 10, Text = text, TextWrapping = TextWrapping.Wrap,
            };
            editorX = p.X;
            StyleEditor();
            Children.Add(Editor);
            SetLeft(Editor, p.X);
            SetTop(Editor, p.Y);
            Editor.UpdateLayout();
            // The box insets its text slightly; shift it so the text starts where the user clicked.
            var inset = TextOrigin() - p;
            SetLeft(Editor, p.X - inset.X);
            SetTop(Editor, p.Y - inset.Y);
            editorInset = inset.X;
            StyleEditor();
            Editor.Focus();
            Refresh();
        }

        /// <summary>Opens finished text for changes, in its own colour and size, with the cursor where the user clicked.</summary>
        private void EditText(Annotation mark, Point p)
        {
            state.Color = mark.Color;
            state.Width = mark.Width;
            edited = mark;
            BeginText(mark.Points[0], mark.Text);
            Editor.UpdateLayout();
            var spot = TranslatePoint(p, Editor);
            int index = Math.Max(0, Editor.GetCharacterIndexFromPoint(spot, true));
            // That is the letter under the click; past its middle, the cursor goes after it.
            if (index < mark.Text.Length && mark.Text[index] != '\r' && mark.Text[index] != '\n'
                && spot.X > (Editor.GetRectFromCharacterIndex(index).X + Editor.GetRectFromCharacterIndex(index, true).X) / 2) index++;
            Editor.CaretIndex = index;
        }

        private void StyleEditor()
        {
            Editor.FontSize = Annotation.FontSize(state.Width);
            // Lines break at the right edge of the selection. The box insets its text on both sides.
            Editor.MaxWidth = Annotation.TextWidth(editorX, Selection.Value.Right, state.Width) + editorInset * 2;
            Editor.Foreground = Editor.CaretBrush = Annotation.Frozen(new SolidColorBrush(state.Color));
        }

        private Point TextOrigin()
        {
            var first = Editor.GetRectFromCharacterIndex(0);
            return Editor.TranslatePoint(first.IsEmpty ? new Point() : first.TopLeft, this);
        }

        /// <summary>Turns whatever is being typed into a mark on the image. Finished text that was emptied is removed.</summary>
        public void CommitText()
        {
            if (Editor == null) return;
            int index = edited == null ? Annotations.Count : Annotations.IndexOf(edited);
            if (edited != null) Annotations.RemoveAt(index);
            if (Editor.Text.Trim().Length > 0)
            {
                Editor.UpdateLayout();
                Annotations.Insert(index, new Annotation
                {
                    Tool = Tool.Text, Color = ((SolidColorBrush)Editor.Foreground).Color, Width = state.Width,
                    Points = edited == null ? new List<Point> { TextOrigin() } : edited.Points, Text = Editor.Text,
                });
            }
            RemoveEditor();
            Refresh();
        }

        private void RemoveEditor()
        {
            Children.Remove(Editor);
            Editor = null;
            edited = null;
            Focus();
        }

        // MARK: Drawing

        /// <summary>Where each bar is; empty while it is hidden.</summary>
        public Rect ToolsFrame { get; private set; }
        public Rect ActionsFrame { get; private set; }
        public Rect ChoicesFrame { get; private set; }

        private void Refresh()
        {
            InvalidateVisual();
            if (timer.IsEnabled != IsMoving) timer.IsEnabled = IsMoving;
            if (Toolbar.Gifs.IsOpen != (picker == Picker.Gif))
            {
                if (picker == Picker.Gif) Toolbar.Gifs.Open();
                else
                {
                    // Leaving the GIF search gives the keyboard back.
                    if (Toolbar.Gifs.IsKeyboardFocusWithin) Focus();
                    Toolbar.Gifs.Close();
                }
            }
            ToolsFrame = ActionsFrame = ChoicesFrame = Rect.Empty;
            bool shown = Selection != null && drag == DragKind.None && export == null && ActualWidth > 0;
            Toolbar.Visibility = shown ? Visibility.Visible : Visibility.Collapsed;
            if (shown) PlaceBars(Selection.Value);
        }

        /// <summary>The actions run left from the selection's bottom right corner and the tools run up from it.
        /// Both move to stay on screen and clear of each other.</summary>
        private void PlaceBars(Rect s)
        {
            const double edge = 8, gap = 10, space = 6;
            double right = ActualWidth - edge, bottom = ActualHeight - edge;
            Toolbar.Update(picker);
            Size row = Toolbar.Actions.DesiredSize, column = Toolbar.Tools.DesiredSize;
            // On very small screens the bars shrink, so that both fit one above the other.
            double fit = Math.Min(1, (bottom - edge) / (column.Height + space + row.Height + gap));
            row = new Size(row.Width * fit, row.Height * fit);
            column = new Size(column.Width * fit, column.Height * fit);

            // Below the selection; else above it; else inside its bottom edge.
            double rowRight = s.Right, rowTop = s.Bottom + gap;
            if (rowTop + row.Height > bottom) rowTop = s.Top - gap - row.Height;
            if (rowTop < edge)
            {
                rowTop = s.Bottom - gap - row.Height;
                rowRight -= gap;
            }
            var actions = new Rect(new Point(Math.Max(edge, Math.Min(rowRight, right) - row.Width), rowTop), row);

            // The first place that is on screen and clear of the actions, else the first.
            // Fractions of a pixel are let through: sizes are rarely whole numbers at scales such as 175%.
            var screen = new Rect(new Point(edge - 0.01, edge - 0.01), new Point(right + 0.01, bottom + 0.01));
            Func<Size, Point[], Rect> pick = (size, places) =>
            {
                var frames = places.Select(p => new Rect(p, size)).ToList();
                int clear = frames.FindIndex(f => screen.Contains(f) && !f.IntersectsWith(actions));
                return frames[Math.Max(0, clear)];
            };

            // Right of the selection; else left of it; else inside its right edge.
            double x = s.Right + gap, columnBottom = s.Bottom;
            if (x + column.Width > right) x = s.Left - gap - column.Width;
            if (x < edge)
            {
                x = s.Right - gap - column.Width;
                columnBottom -= gap;
            }
            double y = Clamp(columnBottom - column.Height, edge, bottom - column.Height);
            var tools = pick(column, new[]
            {
                new Point(x, y),
                new Point(actions.Right + space, y),
                new Point(x, actions.Top - space - column.Height),
                new Point(actions.Left - space - column.Width, y),
            });

            Toolbar.Put(Toolbar.Actions, ActionsFrame = actions, fit);
            Toolbar.Put(Toolbar.Tools, ToolsFrame = tools, fit);
            if (picker == null) return;

            // The picker opens level with its button, to the right if there is room.
            fit = Math.Min(fit, (bottom - edge) / Toolbar.Choices.DesiredSize.Height);
            var panel = new Size(Toolbar.Choices.DesiredSize.Width * fit, Toolbar.Choices.DesiredSize.Height * fit);
            double level = Clamp(tools.Bottom - Toolbar.Rise * tools.Height / Toolbar.Tools.DesiredSize.Height - panel.Height / 2, edge, bottom - panel.Height);
            double side = tools.Right + space;
            if (side + panel.Width > right) side = tools.Left - space - panel.Width;
            ChoicesFrame = pick(panel, new[]
            {
                new Point(side, level),
                new Point(side, actions.Top - space - panel.Height),
                new Point(side, actions.Bottom + space),
            });
            Toolbar.Put(Toolbar.Choices, ChoicesFrame, fit);
        }

        protected override void OnRender(DrawingContext dc)
        {
            base.OnRender(dc);
            var everything = new RectangleGeometry(new Rect(RenderSize));
            var outline = Outline ?? (Selection == null ? null : new RectangleGeometry(Selection.Value));
            Geometry shade = outline == null ? (Geometry)everything : new CombinedGeometry(GeometryCombineMode.Exclude, everything, outline);
            dc.DrawGeometry(Look.Brush(0, 0.45), null, shade);
            if (Selection == null) return;
            var s = Selection.Value;

            int now = Now;
            dc.PushClip(outline);
            foreach (var mark in Annotations) if (mark != edited) mark.Draw(dc, s.Right, now);
            if (draft != null) draft.Draw(dc, s.Right);
            dc.Pop();

            // A whole number of pixels wide, so it stays crisp at every scale.
            double line = Math.Max(1, Math.Round(PixelScale)) / PixelScale;
            if (lasso != null) dc.DrawGeometry(null, Annotation.Pen(Brushes.White, line), outline);
            if (drag != DragKind.Lasso)
                dc.DrawRectangle(null, Annotation.Pen(lasso == null ? Brushes.White : Look.Brush(0xFFFFFF, 0.4), line, PenLineCap.Flat, PenLineJoin.Miter),
                                 new Rect(s.X - line / 2, s.Y - line / 2, s.Width + line, s.Height + line));
            var ring = Annotation.Pen(Look.Accent, 1);
            if (state.Tool == null)
                foreach (var mark in Annotations.Where(m => m.Clip != null))
                    for (int i = 0; i < 4; i++) dc.DrawEllipse(Brushes.White, ring, Corner(i, mark.Area), 4, 4);
            if (drag != DragKind.Lasso) foreach (var c in HandleCenters(s)) dc.DrawEllipse(Brushes.White, ring, c, 4, 4);

            var pixels = PixelRect(s);
            var label = new FormattedText(export == null ? pixels.Width + " × " + pixels.Height : "Making GIF…", System.Globalization.CultureInfo.InvariantCulture,
                                          FlowDirection.LeftToRight, Annotation.Face, 11, Brushes.White, PixelScale);
            // Above the selection; else inside it; else beside whichever bar is in the way.
            var above = new Rect(s.X, s.Y - label.Height - 14, label.Width + 12, label.Height + 6);
            var inside = Rect.Offset(above, 0, label.Height + 22);
            var bars = new[] { ToolsFrame, ActionsFrame }.Where(bar => !bar.IsEmpty).ToList();
            var places = new List<Rect> { above, inside };
            foreach (var bar in bars)
                foreach (var left in new[] { bar.Right + 8, bar.Left - 8 - above.Width })
                    places.Add(new Rect(new Point(left, inside.Y), inside.Size));
            int clear = places.FindIndex(place => new Rect(RenderSize).Contains(place) && !bars.Any(bar => bar.IntersectsWith(place)));
            var box = clear < 0 ? inside : places[clear];
            dc.DrawRoundedRectangle(Look.Brush(0, 0.75), null, box, 5, 5);
            dc.DrawText(label, new Point(box.X + 6, box.Y + 3));
        }

        // MARK: Output

        private Int32Rect PixelRect(Rect r)
        {
            double scale = PixelScale;
            int x = (int)Math.Round(r.X * scale), y = (int)Math.Round(r.Y * scale);
            int right = Math.Min(image.PixelWidth, (int)Math.Round(r.Right * scale));
            int bottom = Math.Min(image.PixelHeight, (int)Math.Round(r.Bottom * scale));
            return new Int32Rect(x, y, Math.Max(0, right - x), Math.Max(0, bottom - y));
        }

        /// <summary>What is selected now, with copies of the marks. Null when nothing is.</summary>
        private Picture Picture
        {
            get
            {
                if (Selection == null) return null;
                var area = PixelRect(Selection.Value);
                if (area.Width == 0 || area.Height == 0) return null;
                return new Picture { Image = image, Area = area, Scale = PixelScale, Edge = Selection.Value.Right, Annotations = Annotations.ToList(), Outline = Outline };
            }
        }

        /// <summary>The selected area at full resolution with every mark drawn on it. GIFs show their first frame.</summary>
        public BitmapSource Render()
        {
            CommitText();
            var picture = Picture;
            return picture == null ? null : AtScale(picture.Bitmap(), PixelScale, picture.Outline != null);
        }

        /// <summary>Records the screen's scale, so the picture pastes at the size it appeared.</summary>
        public static BitmapSource AtScale(BitmapSource picture, double scale, bool seeThrough = false)
        {
            var format = seeThrough ? PixelFormats.Bgra32 : PixelFormats.Bgr24;
            int width = picture.PixelWidth, height = picture.PixelHeight, stride = (width * format.BitsPerPixel + 31) / 32 * 4;
            var pixels = new byte[stride * height];
            new FormatConvertedBitmap(picture, format, null, 0).CopyPixels(pixels, stride, 0);
            var result = BitmapSource.Create(width, height, 96 * scale, 96 * scale, format, null, pixels, stride);
            result.Freeze();
            return result;
        }

        public static byte[] Png(BitmapSource picture)
        {
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(picture));
            using (var file = new MemoryStream())
            {
                encoder.Save(file);
                return file.ToArray();
            }
        }
    }
}
