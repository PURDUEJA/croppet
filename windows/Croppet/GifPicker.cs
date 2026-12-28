using System;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;
using System.Xml.Linq;

namespace Croppet
{
    /// <summary>The search box, a tab for each kind, and the pictures.</summary>
    internal sealed class GifPicker : Border
    {
        private const double Inner = 300, Space = 6;
        private const string StarShape = "M12 3l2.8 5.7 6.2.9-4.5 4.4 1.1 6.2-5.6-2.9-5.6 2.9 1.1-6.2L3 9.6l6.2-.9z";

        private readonly GifLibrary library;
        private readonly Action<GifClip> add;
        private readonly ResourceDictionary styles;
        public readonly TextBox Search;
        private readonly List<KeyValuePair<GifKind, Button>> tabs = new List<KeyValuePair<GifKind, Button>>();
        private readonly WrapPanel grid = new WrapPanel { Width = Inner + Space + 1, HorizontalAlignment = HorizontalAlignment.Left };
        private readonly ScrollViewer scroll;
        private readonly TextBlock note = Words(""), problem = Words("");
        private readonly Button again;
        private readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(33) };
        private CancellationTokenSource picking = new CancellationTokenSource();
        private Gif picked;
        private int columns = 2;

        public bool IsOpen { get; private set; }

        public GifPicker(GifLibrary library, ResourceDictionary styles, Action<GifClip> add)
        {
            this.library = library;
            this.styles = styles;
            this.add = add;
            Look.Bar(this);
            Width = 320;
            Height = 380;
            Padding = new Thickness(9);

            // KLIPY's terms ask for this wording, and for its logo beside it.
            var logo = Logo(15);
            var hint = new TextBlock
            {
                Text = "Search KLIPY", Foreground = Look.Brush(0xFFFFFF, 0.5), IsHitTestVisible = false, FontSize = 13,
                Margin = new Thickness(8, 0, 0, 1), VerticalAlignment = VerticalAlignment.Center,
            };
            Search = new TextBox
            {
                Height = 26, MaxLength = 100, IsUndoEnabled = false, FontSize = 13, Padding = new Thickness(4, 0, 4, 1),
                VerticalContentAlignment = VerticalAlignment.Center, Foreground = Brushes.White, CaretBrush = Brushes.White,
                Background = Look.Brush(0xFFFFFF, 0.08), BorderBrush = Look.Brush(0xFFFFFF, 0.2),
            };
            AutomationProperties.SetName(Search, "Search KLIPY");
            Search.TextChanged += (s, e) =>
            {
                hint.Visibility = Search.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
                if (!IsOpen) return;
                library.Query = Search.Text;
                library.Tab = library.Tab ?? library.Kind;
                library.Reload();
            };
            var box = new Grid { Margin = new Thickness(0, 0, 8, 0) };
            box.Children.Add(Search);
            box.Children.Add(hint);
            DockPanel.SetDock(logo, Dock.Right);
            var top = new DockPanel();
            top.Children.Add(logo);
            top.Children.Add(box);

            var row = new DockPanel { Margin = new Thickness(0, 8, 0, 8) };
            var star = Icon();
            star.Fill = Brushes.White;
            var favourites = Tab(null, "Favourites", star);
            favourites.Width = 32;
            DockPanel.SetDock(favourites, Dock.Right);
            row.Children.Add(favourites);
            var kinds = new UniformGrid { Rows = 1 };
            foreach (var kind in GifKind.All)
                kinds.Children.Add(Tab(kind, kind.Name, new TextBlock { Text = kind.Name, FontSize = 12, FontWeight = FontWeights.Medium, Foreground = Brushes.White }));
            row.Children.Add(kinds);

            note.Margin = new Thickness(0, 10, 0, 10);
            var content = new StackPanel();
            content.Children.Add(grid);
            content.Children.Add(note);
            scroll = new ScrollViewer
            {
                Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Hidden, Focusable = false,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, PanningMode = PanningMode.VerticalOnly,
            };

            again = Make("Try again", new TextBlock { Text = "Try again", FontSize = 12, Foreground = Brushes.White }, library.Reload);
            again.Width = 80;
            again.Height = 24;
            again.Background = Look.Brush(0xFFFFFF, 0.15);
            problem.Margin = new Thickness(0, 6, 0, 4);
            // Read out by screen readers as soon as it appears.
            AutomationProperties.SetLiveSetting(problem, AutomationLiveSetting.Polite);
            var foot = new StackPanel();
            foot.Children.Add(problem);
            foot.Children.Add(again);

            var all = new DockPanel();
            DockPanel.SetDock(top, Dock.Top);
            DockPanel.SetDock(row, Dock.Top);
            DockPanel.SetDock(foot, Dock.Bottom);
            foreach (var part in new UIElement[] { top, row, foot, scroll }) all.Children.Add(part);
            Child = all;
            timer.Tick += (s, e) => ShowFrames();
        }

        public void Open()
        {
            Search.Text = library.Query;
            IsOpen = true;
            library.Changed += Refresh;
            timer.Start();
            library.Reload();
        }

        public void Close()
        {
            IsOpen = false;
            library.Changed -= Refresh;
            timer.Stop();
            library.Cancel();
            library.Query = "";
            picking.Cancel();
            picked = null;
            foreach (var cell in Cells) cell.LetGo();
            grid.Children.Clear();
        }

        private IEnumerable<GifCell> Cells { get { return grid.Children.Cast<GifCell>(); } }

        private async void Pick(Gif gif)
        {
            picking.Cancel();
            picking = new CancellationTokenSource();
            var token = picking.Token;
            picked = gif;
            var clip = await library.Clip(gif, token);
            if (token.IsCancellationRequested) return;
            picked = null;
            Refresh();
            if (clip != null) add(clip);
        }

        private void Refresh()
        {
            foreach (var tab in tabs)
            {
                bool on = tab.Key == library.Tab;
                tab.Value.Background = on ? Look.Brush(0xFFFFFF, 0.22) : Brushes.Transparent;
                AutomationProperties.SetItemStatus(tab.Value, on ? "Selected" : "");
            }

            // Keeps the cells that are still wanted, so their pictures are not downloaded again.
            int count = library.Tab == null ? 3 : library.Tab.Columns;
            var old = Cells.ToList();
            var kept = count == columns ? old.ToDictionary(cell => cell.Gif.Id) : new Dictionary<string, GifCell>();
            columns = count;
            double width = (Inner - Space * (columns - 1)) / columns, height = columns > 2 ? 200.0 / columns : 100;
            var cells = library.Shown.Select(gif => kept.ContainsKey(gif.Id) ? kept[gif.Id] : new GifCell(gif, library.Client, width, height, styles, Pick, library.ToggleFavourite)).ToList();
            if (!cells.SequenceEqual(old))
            {
                foreach (var cell in old.Except(cells)) cell.LetGo();
                grid.Children.Clear();
                foreach (var cell in cells) grid.Children.Add(cell);
                if (!old.Intersect(cells).Any()) scroll.ScrollToTop();
            }
            foreach (var cell in cells) cell.Mark(picked != null && cell.Gif.Id == picked.Id, library.IsFavourite(cell.Gif));

            bool favourites = library.Tab == null;
            note.Text = favourites && library.Favourites.Count == 0 ? "Press the star on anything to keep it here."
                : !favourites && library.IsLoading ? "Loading…" : "";
            note.Visibility = note.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            bool failed = library.Problem != null && (!favourites || library.Favourites.Count > 0);
            problem.Text = library.Problem ?? "";
            problem.Visibility = failed ? Visibility.Visible : Visibility.Collapsed;
            again.Visibility = failed && !favourites ? Visibility.Visible : Visibility.Collapsed;
        }

        /// <summary>Moves the pictures on. Those well out of view are dropped from memory, and load again on the way back.</summary>
        private void ShowFrames()
        {
            double view = scroll.ViewportHeight, y = scroll.VerticalOffset;
            int i = 0;
            foreach (var cell in Cells)
            {
                double top = i++ / columns * (cell.Height + Space);
                cell.Show(top + cell.Height > y - view && top < y + view * 2);
            }
            if (library.Tab != null && library.Problem == null && y + view > scroll.ExtentHeight - 200) library.LoadMore();
        }

        // MARK: Building blocks

        private Button Tab(GifKind kind, string name, UIElement label)
        {
            var button = Make(name, label, () =>
            {
                if (library.Tab == kind) return;
                library.Tab = kind;
                library.Reload();
            });
            button.Height = 24;
            button.Margin = new Thickness(0, 0, 4, 0);
            tabs.Add(new KeyValuePair<GifKind, Button>(kind, button));
            return button;
        }

        private Button Make(string name, UIElement label, Action action) { return Make(styles, "ToolButton", name, label, action); }

        internal static Button Make(ResourceDictionary styles, string style, string name, UIElement label, Action action)
        {
            var button = new Button { Content = label, ToolTip = name, Style = (Style)styles[style], Width = double.NaN };
            AutomationProperties.SetName(button, name);
            button.Click += (s, e) => action();
            return button;
        }

        private static TextBlock Words(string text)
        {
            return new TextBlock
            {
                Text = text, FontSize = 12, Foreground = Look.Brush(0xFFFFFF, 0.6), TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center,
            };
        }

        internal static Path Icon() { return (Path)Look.Icon(StarShape, 13, 1.5); }

        /// <summary>KLIPY's own "Powered by KLIPY" file, drawn as it is.</summary>
        private static FrameworkElement Logo(double height)
        {
            var shapes = new GeometryGroup { FillRule = FillRule.Nonzero };
            Size size;
            using (var file = Assembly.GetExecutingAssembly().GetManifestResourceStream("PoweredByKlipy.svg"))
            {
                var svg = XDocument.Load(file).Root;
                var box = Rect.Parse((string)svg.Attribute("viewBox"));
                size = box.Size;
                foreach (var part in svg.Descendants())
                {
                    if (part.Name.LocalName == "path") 
                        // The file runs numbers together, as in 9.84.0, so put a space between them.
                        shapes.Children.Add(Geometry.Parse("F1 " + Regex.Replace((string)part.Attribute("d"), @"(\.\d+)(?=\.)", "$1 ")));
                    if (part.Name.LocalName == "rect")
                        shapes.Children.Add(new RectangleGeometry(new Rect((double)part.Attribute("x"), (double)part.Attribute("y"),
                                                                           (double)part.Attribute("width"), (double)part.Attribute("height")),
                                                                  (double)part.Attribute("rx"), (double)part.Attribute("ry")));
                }
            }
            var canvas = new Canvas { Width = size.Width, Height = size.Height };
            canvas.Children.Add(new Path { Data = shapes, Fill = Brushes.White });
            var logo = new Viewbox { Child = canvas, Height = height };
            AutomationProperties.SetName(logo, "Powered by KLIPY");
            return logo;
        }
    }

    /// <summary>One picture in the grid, with a star to keep it.</summary>
    internal sealed class GifCell : Grid
    {
        public readonly Gif Gif;
        private readonly GifClient client;
        private readonly CancellationTokenSource cancel = new CancellationTokenSource();
        private readonly Image image = new Image { Stretch = Stretch.Uniform };
        private readonly Border busy = new Border
        {
            Background = Look.Brush(0, 0.5), Visibility = Visibility.Collapsed, IsHitTestVisible = false,
            Child = new TextBlock
            {
                Text = "Loading…", FontSize = 11, Foreground = Brushes.White,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            },
        };
        private readonly Path icon = GifPicker.Icon();
        private readonly Button star;
        private byte[] data;
        private GifClip clip;
        private bool isLoading, hasFailed, isNear, isFavourite;

        public GifCell(Gif gif, GifClient client, double width, double height, ResourceDictionary styles, Action<Gif> pick, Action<Gif> favourite)
        {
            Gif = gif;
            this.client = client;
            Width = width;
            Height = height;
            Margin = new Thickness(0, 0, 6, 6);
            Clip = new RectangleGeometry(new Rect(0, 0, width, height), 7, 7);
            var button = GifPicker.Make(styles, "ToolButton", gif.Title, image, () => pick(gif));
            button.Height = height;
            button.Margin = new Thickness(0);
            button.Background = Look.Brush(0xFFFFFF, 0.08);
            star = GifPicker.Make(styles, "Star", "Add to favourites", icon, () => favourite(gif));
            star.Width = 24;
            Children.Add(button);
            Children.Add(busy);
            Children.Add(star);
            MouseEnter += (s, e) => ShowStar();
            MouseLeave += (s, e) => ShowStar();
            ShowStar();
        }

        // Small pictures would disappear behind their stars.
        private void ShowStar() { star.Opacity = Height >= 100 || isFavourite || IsMouseOver ? 1 : 0; }

        public void Mark(bool isPicked, bool isFavourite)
        {
            this.isFavourite = isFavourite;
            busy.Visibility = isPicked ? Visibility.Visible : Visibility.Collapsed;
            icon.Fill = isFavourite ? Look.Brush(0xFFD600) : null;
            icon.Stroke = isFavourite ? Look.Brush(0xFFD600) : Brushes.White;
            var name = isFavourite ? "Remove from favourites" : "Add to favourites";
            star.ToolTip = name;
            AutomationProperties.SetName(star, name);
            ShowStar();
        }

        /// <summary>Called for every frame. Near means in view or about to be.</summary>
        public void Show(bool near)
        {
            isNear = near;
            if (!near) clip = null;
            else if (clip == null) Load();
            var frame = clip == null ? null : clip.Frames[clip.IndexAt(MarkupCanvas.Now)];
            if (image.Source != frame) image.Source = frame;
        }

        private async void Load()
        {
            if (isLoading || hasFailed) return;
            isLoading = true;
            try
            {
                if (data == null) data = await client.Picture(Gif.Preview, cancel.Token);
                var opened = await Task.Run(() => GifClip.Open(data, 1000000));
                hasFailed = opened == null;
                if (isNear) clip = opened;
            }
            catch (Exception)  // The space stays empty, as it does for a picture in a web page.
            {
                hasFailed = true;
            }
            isLoading = false;
        }

        public void LetGo()
        {
            cancel.Cancel();
            isNear = false;
            clip = null;
            image.Source = null;
        }
    }
}
