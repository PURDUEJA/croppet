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

        private static KeyValuePair<string, T> Pair<T>(string name, T value) { return new KeyValuePair<string, T>(name, value); }
    }

    internal enum Picker { Color, Width }

    /// <summary>A column of tools. The colour and size buttons open a small picker beside the column.</summary>
    internal sealed class Toolbar : Canvas
    {
        public const double ColumnWidth = 40;
        private const double Gap = 6;

        public Action<Picker> Toggle;
        public Action Changed, Undo, Copy, Save, Close;

        private static readonly Dictionary<Tool, string> Icons = new Dictionary<Tool, string>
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

        public Toolbar(ToolState state)
        {
            this.state = state;
            Resources = Look.Styles(true);
            HorizontalAlignment = HorizontalAlignment.Left;
            VerticalAlignment = VerticalAlignment.Top;
        }

        /// <summary>Rebuilds the buttons and sets Width and Height to fit them.</summary>
        public void Update(Picker? picker, bool pickerOnLeft)
        {
            Children.Clear();
            opener = null;
            var column = Column(picker);
            var size = Fit(column);
            double left = 0, width = size.Width;
            if (picker != null)
            {
                var row = PickerRow(picker.Value);
                var rowSize = Fit(row);
                double middle = opener.TranslatePoint(new Point(0, opener.ActualHeight / 2), column).Y;
                if (pickerOnLeft) left = rowSize.Width + Gap;
                Put(row, pickerOnLeft ? 0 : size.Width + Gap, middle - rowSize.Height / 2);
                width += rowSize.Width + Gap;
            }
            Put(column, left, 0);
            Width = width;
            Height = size.Height;
        }

        private void Put(UIElement item, double x, double y)
        {
            SetLeft(item, x);
            SetTop(item, y);
        }

        private Size Fit(FrameworkElement item)
        {
            Children.Add(item);
            item.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            item.Arrange(new Rect(item.DesiredSize));
            return item.DesiredSize;
        }

        private FrameworkElement Column(Picker? picker)
        {
            var column = new StackPanel { Margin = new Thickness(0, 4, 0, 4) };
            Action<UIElement> add = item => column.Children.Add(item);
            add(ToolButton("Move selection", "M12 2v20M2 12h20M9 5l3-3 3 3M9 19l3 3 3-3M5 9l-3 3 3 3M19 9l3 3-3 3", null));
            foreach (Tool tool in Enum.GetValues(typeof(Tool))) add(ToolButton(tool.ToString(), Icons[tool], tool));
            add(Line());
            add(Opener(Picker.Color, "Color", Swatch(state.Color), picker));
            add(Opener(Picker.Width, "Size", Dot(state.Width), picker));
            add(Line());
            add(Action("Undo (" + Command.Undo.Shortcut.Label + ")", "M8 4 3 9l5 5M4 9h10a6 5.5 0 0 1 0 11h-3", () => Undo()));
            add(Action("Save (" + Command.Save.Shortcut.Label + ")", "M8 8H5v13h14V8h-3M12 2v13M8 11l4 4 4-4", () => Save()));
            add(Action("Copy (" + Command.Copy.Shortcut.Label + ")", "M9 3h7l4 4v10H9zM15 3v5h5M9 7H4v14h11v-4", () => Copy()));
            add(Action("Cancel (Esc)", "M5 5l14 14M19 5 5 19", () => Close()));
            var bar = Bar(column);
            bar.Width = ColumnWidth;
            return bar;
        }

        private FrameworkElement PickerRow(Picker picker)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4) };
            if (picker == Picker.Color)
                foreach (var item in ToolState.Colors)
                {
                    var color = item.Value;
                    row.Children.Add(Chip(item.Key, state.Color == color, Swatch(color), () => { state.Color = color; Toggle(picker); Changed(); }));
                }
            else
                foreach (var item in ToolState.Widths)
                {
                    var width = item.Value;
                    row.Children.Add(Chip(item.Key, state.Width == width, Dot(width), () => { state.Width = width; Toggle(picker); Changed(); }));
                }
            foreach (Button chip in row.Children) chip.Margin = new Thickness(1, 0, 1, 0);
            return Bar(row);
        }

        private static Border Bar(UIElement content)
        {
            var bar = new Border
            {
                Background = Look.Brush(0x212121), BorderBrush = Look.Brush(0x424242), BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(12), Child = content, Cursor = System.Windows.Input.Cursors.Arrow,
            };
            // A click between buttons must not reach the screenshot underneath.
            bar.MouseLeftButtonDown += (s, e) => e.Handled = true;
            return bar;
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
