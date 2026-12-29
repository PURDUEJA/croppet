using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;

namespace Croppet
{
    /// <summary>The chosen tool, colour and size, shared by every screen.</summary>
    internal sealed class ToolState
    {
        public static readonly KeyValuePair<string, Color>[] Colors =
        {
            Pair("Red", Look.Color(0xFF4245)), Pair("Yellow", Look.Color(0xFFD600)), Pair("Green", Look.Color(0x30D158)),
            Pair("Blue", Look.Color(0x0091FF)), Pair("White", Look.Color(0xFFFFFF)), Pair("Black", Look.Color(0)),
        };
        public static readonly KeyValuePair<string, double>[] Widths = { Pair("Thin", 2.0), Pair("Medium", 4.0), Pair("Thick", 8.0) };

        /// <summary>Null moves the selection instead of drawing.</summary>
        public Tool? Tool;
        public Color Color = Colors[0].Value;
        public double Width = 4;
        public readonly GifLibrary Gifs;

        public ToolState(GifLibrary gifs = null) { Gifs = gifs ?? new GifLibrary(); }

        private static KeyValuePair<string, T> Pair<T>(string name, T value) { return new KeyValuePair<string, T>(name, value); }
    }

    internal enum Picker { Color, Width, Gif }

    /// <summary>The column of drawing tools, the row of actions, and the choices for the colour, size or GIF button. The canvas places them.</summary>
    internal sealed class Toolbar : Canvas
    {
        public Action<Picker> Toggle;
        public Action Changed, Undo, Copy, Save, Close;
        public Action<GifClip> AddGif;
        public readonly GifPicker Gifs;

        public const string MoveIcon = "M12 2v20M2 12h20M9 5l3-3 3 3M9 19l3 3 3-3M5 9l-3 3 3 3M19 9l3 3-3 3", UndoIcon = "M8 4 3 9l5 5M4 9h10a6 5.5 0 0 1 0 11h-3",
            SaveIcon = "M8 8H5v13h14V8h-3M12 2v13M8 11l4 4 4-4", CopyIcon = "M9 3h7l4 4v10H9zM15 3v5h5M9 7H4v14h11v-4", CloseIcon = "M5 5l14 14M19 5 5 19";
        public static readonly Dictionary<Tool, string> Icons = new Dictionary<Tool, string>
        {
            { Tool.Pen, "M3 16C8 8 14 3 15 6s-8 10-5 11 8-9 9-6-4 6-2 7 3-1 4-2" },
            { Tool.Line, "M4 20 20 4" },
            { Tool.Arrow, "M5 19 19 5M8 5h11v11" },
            { Tool.Box, "M3 5h18v14H3z" },
            { Tool.Ellipse, "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z" },
            { Tool.Highlighter, "M4 21h16M7 17l1-5 8-9 4 4-9 8zM8 12l3 3" },
            { Tool.Text, "M3 18 8 5l5 13M5 13h6M21 10v8M21 14a3.5 4 0 1 0 0 .1" },
        };

        private readonly ToolState state;
        private FrameworkElement opener;

        public FrameworkElement Tools { get; private set; }
        public FrameworkElement Actions { get; private set; }
        /// <summary>Null while no picker is open.</summary>
        public FrameworkElement Choices { get; private set; }
        /// <summary>How far the middle of the button that opened the picker is above the column's bottom edge.</summary>
        public double Rise { get; private set; }

        public Toolbar(ToolState state)
        {
            this.state = state;
            Resources = Look.Styles(true);
            Gifs = new GifPicker(state.Gifs, Resources, clip => AddGif(clip));
            SetZIndex(Gifs, 1);
        }

        /// <summary>Rebuilds the buttons and measures them.</summary>
        public void Update(Picker? picker)
        {
            // The GIF picker stays while it is open, so that what is typed in it is kept.
            for (int i = Children.Count - 1; i >= 0; i--) if (picker != Picker.Gif || Children[i] != Gifs) Children.RemoveAt(i);
            opener = null;
            Actions = Fit(ActionRow());
            Tools = Fit(Column(picker));
            Choices = picker == null ? null : Fit(PickerRow(picker.Value));
            if (picker != null) Rise = Tools.ActualHeight - opener.TranslatePoint(new Point(0, opener.ActualHeight / 2), Tools).Y;
        }

        public static void Put(UIElement bar, Rect frame, double scale)
        {
            bar.RenderTransform = new ScaleTransform(scale, scale);
            SetLeft(bar, frame.X);
            SetTop(bar, frame.Y);
        }

        private FrameworkElement Fit(FrameworkElement item)
        {
            if (!Children.Contains(item)) Children.Add(item);
            item.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            item.Arrange(new Rect(item.DesiredSize));
            return item;
        }

        private FrameworkElement Column(Picker? picker)
        {
            var column = new StackPanel { Margin = new Thickness(0, 4, 0, 4) };
            Action<UIElement> add = item => column.Children.Add(item);
            add(ToolButton("Move selection", MoveIcon, null));
            foreach (Tool tool in Enum.GetValues(typeof(Tool))) add(ToolButton(tool.ToString(), Icons[tool], tool));
            if (GifLibrary.Enabled)
                add(Opener(Picker.Gif, "GIFs, stickers, emojis and memes",
                    new TextBlock { Text = "GIF", FontSize = 11, FontWeight = FontWeights.Bold, Foreground = Brushes.White }, picker));
            add(Line());
            add(Opener(Picker.Color, "Color", Swatch(state.Color), picker));
            add(Opener(Picker.Width, "Size", Dot(state.Width), picker));
            var bar = Bar(column);
            bar.Width = 40;
            return bar;
        }

        private FrameworkElement ActionRow()
        {
            return Row(new[]
            {
                Action(Command.Undo.Tip, UndoIcon, () => Undo()),
                Action(Command.Save.Tip, SaveIcon, () => Save()),
                Action(Command.Copy.Tip, CopyIcon, () => Copy()),
                Action("Cancel (Esc)", CloseIcon, () => Close()),
            });
        }

        private FrameworkElement PickerRow(Picker picker)
        {
            if (picker == Picker.Gif) return Gifs;
            var chips = new List<Button>();
            if (picker == Picker.Color)
                foreach (var item in ToolState.Colors)
                {
                    var color = item.Value;
                    chips.Add(Chip(item.Key, state.Color == color, Swatch(color), () => { state.Color = color; Toggle(picker); Changed(); }));
                }
            else
                foreach (var item in ToolState.Widths)
                {
                    var width = item.Value;
                    chips.Add(Chip(item.Key, state.Width == width, Dot(width), () => { state.Width = width; Toggle(picker); Changed(); }));
                }
            return Row(chips);
        }

        private static Border Row(IEnumerable<Button> buttons)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4) };
            foreach (var button in buttons)
            {
                button.Margin = new Thickness(1, 0, 1, 0);
                row.Children.Add(button);
            }
            return Bar(row);
        }

        private static Border Bar(UIElement content)
        {
            return Look.Bar(new Border { Child = content });
        }

        private Button Opener(Picker kind, string name, UIElement label, Picker? open)
        {
            var button = Chip(name, open == kind, label, () => Toggle(kind));
            if (open == kind) opener = button;
            return button;
        }

        private Button ToolButton(string name, string icon, Tool? tool)
        {
            var button = Action(name, icon, () => { state.Tool = tool; Changed(); });
            if (state.Tool == tool) Mark(button, Look.Accent);
            return button;
        }

        private Button Action(string name, string icon, Action action)
        {
            return Make(name, Look.Icon(icon, 17, 1.5), action);
        }

        private Button Chip(string name, bool on, UIElement label, Action action)
        {
            var button = Make(name, label, action);
            if (on) Mark(button, Look.Brush(0xFFFFFF, 0.22));
            return button;
        }

        private static void Mark(Button button, Brush brush)
        {
            button.Background = brush;
            AutomationProperties.SetItemStatus(button, "Selected");
        }

        private Button Make(string name, UIElement label, Action action)
        {
            var button = new Button
            {
                Content = label, ToolTip = name, Style = (Style)Resources["ToolButton"], Margin = new Thickness(0, 1, 0, 1),
            };
            AutomationProperties.SetName(button, name);
            button.Click += (s, e) => action();
            return button;
        }

        private static UIElement Swatch(Color color)
        {
            return new Ellipse
            {
                Width = 16, Height = 16, Fill = Annotation.Frozen(new SolidColorBrush(color)),
                Stroke = Look.Brush(0xFFFFFF, 0.35), StrokeThickness = 1,
            };
        }

        private static UIElement Dot(double width)
        {
            return new Ellipse { Width = 3 + width, Height = 3 + width, Fill = Brushes.White };
        }

        private static UIElement Line()
        {
            return new Rectangle { Width = 22, Height = 1, Fill = Look.Brush(0xFFFFFF, 0.15), Margin = new Thickness(0, 4, 0, 4) };
        }
    }
}
