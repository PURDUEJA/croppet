using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Media;

namespace Croppet
{
    internal enum Tool { Pen, Line, Arrow, Box, Ellipse, Highlighter, Text }

    /// <summary>One mark on the screenshot. Coordinates start at the top left of the screen.</summary>
    internal sealed class Annotation
    {
        public Tool Tool;
        public Color Color;
        public double Width;
        public List<Point> Points;
        public string Text = "";

        public static readonly Typeface Face = new Typeface(
            new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal);

        public static double FontSize(double width) { return 12 + width * 3; }

        /// <summary>The area the text covers. Empty for every other kind of mark.</summary>
        public Rect TextBounds
        {
            get
            {
                if (Tool != Tool.Text) return Rect.Empty;
                var text = Formatted(Brushes.Black);
                return new Rect(Points[0], new Size(text.WidthIncludingTrailingWhitespace, text.Height));
            }
        }

        private FormattedText Formatted(Brush brush)
        {
            return new FormattedText(Text, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, Face, FontSize(Width), brush, 1);
        }

        public void Draw(DrawingContext dc)
        {
            Point first = Points.First(), last = Points.Last();
            var brush = Frozen(new SolidColorBrush(Color));
            switch (Tool)
            {
                case Tool.Pen:
                    dc.DrawGeometry(null, Pen(brush, Width), Path(Points, false));
                    break;
                case Tool.Highlighter:
                    var pale = Frozen(new SolidColorBrush(Color) { Opacity = 0.4 });
                    dc.DrawGeometry(null, Pen(pale, Width * 5), Path(Points, false));
                    break;
                case Tool.Line:
                    dc.DrawLine(Pen(brush, Width), first, last);
                    break;
                case Tool.Arrow:
                    var along = last - first;
                    if (along.Length == 0) return;
                    double head = Math.Min(8 + Width * 3, along.Length);
                    along.Normalize();
                    var side = new Vector(-along.Y, along.X) * head * 0.5;
                    var neck = last - along * head;
                    dc.DrawGeometry(brush, null, Path(new[] { last, neck + side, neck - side }, true));
                    dc.DrawLine(Pen(brush, Width, PenLineCap.Flat), first, neck);
                    break;
                case Tool.Box:
                    dc.DrawRectangle(null, Pen(brush, Width, PenLineCap.Flat, PenLineJoin.Miter), new Rect(first, last));
                    break;
                case Tool.Ellipse:
                    var r = new Rect(first, last);
                    dc.DrawEllipse(null, Pen(brush, Width), new Point(r.X + r.Width / 2, r.Y + r.Height / 2), r.Width / 2, r.Height / 2);
                    break;
                case Tool.Text:
                    dc.DrawText(Formatted(brush), first);
                    break;
            }
        }

        private static Geometry Path(IList<Point> points, bool closed)
        {
            var path = new StreamGeometry();
            using (var pen = path.Open())
            {
                pen.BeginFigure(points[0], closed, closed);
                pen.PolyLineTo(points.Skip(1).ToList(), true, true);
            }
            return Frozen(path);
        }

        public static Pen Pen(Brush brush, double width, PenLineCap cap = PenLineCap.Round, PenLineJoin join = PenLineJoin.Round)
        {
            return Frozen(new Pen(brush, width) { StartLineCap = cap, EndLineCap = cap, LineJoin = join });
        }

        public static T Frozen<T>(T item) where T : Freezable
        {
            item.Freeze();
            return item;
        }
    }
}
