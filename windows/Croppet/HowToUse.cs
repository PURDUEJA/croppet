using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;

namespace Croppet
{
    /// <summary>The instructions, written for someone who has never used a screenshot tool. The Mac app has the same ones in HowToUse.swift.
    /// An ordinary window, so it can stay open beside other apps while following along.</summary>
    internal sealed class HowToUse : Window
    {
        /// <summary>With a name it is one of several things to choose from; without, it is the next numbered step.</summary>
        internal sealed class Line
        {
            public string Icon, Name, Text;
        }

        internal sealed class Part
        {
            public string Title;
            public Line[] Lines;
        }

        private const string Dashed = "M3 8V5h3M10 5h4M18 5h3v3M21 11v3M21 16v3h-3M14 19h-4M6 19H3v-3M3 14v-3", Screen = "M3 4h18v12H3zM8 20h8M12 16v4",
            Again = "M4 4v6h6M4.5 10A8 8 0 1 1 4 14", Question = "M8.5 9a3.5 3.5 0 1 1 5 3.2c-1 .5-1.5 1.2-1.5 2.3M12 18.5v.1";

        public HowToUse(bool dark)
        {
            Resources = Look.Styles(dark);
            Title = "How to use Croppet";
            Width = 600;
            Height = 700;
            MinWidth = 400;
            MinHeight = 320;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            UseLayoutRounding = true;
            SetResourceReference(BackgroundProperty, "Window");
            Content = new ScrollViewer
            {
                Content = Page(Resources), VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, PanningMode = PanningMode.VerticalOnly,
            };
            SourceInitialized += (s, e) => Native.DarkenTitle(new WindowInteropHelper(this).Handle, dark);
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            base.OnKeyDown(e);
            if (e.Key == Key.Escape) Close();
        }

        private static Line Step(string text) { return new Line { Text = text }; }
        private static Line Item(string name, string text, string icon) { return new Line { Name = name, Text = text, Icon = icon }; }

        private static string Or(Command command)
        {
            var keys = command.Keys;
            return keys.Length == 0 ? "" : ", or press " + keys;
        }

        /// <summary>Uses the shortcuts as they are now, and does without them where they have been cleared.</summary>
        public static Part[] Parts()
        {
            const string open = "lick the Croppet icon (square corner brackets beside the clock) and choose Capture Area.";
            var keys = Command.Capture.Keys;
            Func<Tool, string> icon = tool => Toolbar.Icons[tool];
            return new[]
            {
                new Part { Title = "Take a screenshot", Lines = new[]
                {
                    Step((keys.Length == 0 ? "C" : "Press " + keys + " in any app, or c") + open + " The screen goes darker and stops moving."),
                    Step("Hold down the left mouse button and drag across the part you want."),
                    Step("Let go. The tools appear beside the part you chose."),
                    Step("Click the Copy button" + Or(Command.Copy) + ". A small note says “Copied”."),
                    Step("Go to your email, chat or document and press Ctrl+V to paste the picture."),
                    Item("Changed your mind?", "Press Esc to leave without taking anything.", Toolbar.CloseIcon),
                } },
                new Part { Title = "Choose the part you want", Lines = new[]
                {
                    Item("A box", "Drag with the left mouse button.", Dashed),
                    Item("A perfect square", "Hold down Shift while you drag.", "M4 4h16v16H4z"),
                    Item("Any shape", "Hold down the right mouse button and draw around it. Everything outside your line is left out.",
                        "M7 16C2 14 2 7 8 5s13 0 13 5-7 7-12 5M9 15a2 2 0 1 1-3 2c0-1 1-2 3-2M6 18c0 2 1 3 3 3"),
                    Item("The whole screen", "Right-click while the screen is dark and choose Select Entire Screen" + Or(Command.SelectAll) + ".", Screen),
                    Item("Adjust it", "Drag one of the dots on the edge to change the size. Drag inside to move it.", Toolbar.MoveIcon),
                    Item("Start again", "Drag somewhere outside the part you chose. If you have already added something, undo that first.", Again),
                } },
                new Part { Title = "Point things out", Lines = new[]
                {
                    Step("Click one of the tools beside your screenshot."),
                    Step("Drag across the picture to draw with it."),
                    Item("Pen", "Draw freely, like on paper.", icon(Tool.Pen)),
                    Item("Line", "Drag from one end to the other.", icon(Tool.Line)),
                    Item("Arrow", "Drag toward the thing you want to point at.", icon(Tool.Arrow)),
                    Item("Box", "Drag from corner to corner to put a frame around something.", icon(Tool.Box)),
                    Item("Ellipse", "Like the box, but round.", icon(Tool.Ellipse)),
                    Item("Highlighter", "Drag over words to color them, like a marker.", icon(Tool.Highlighter)),
                    Item("Text", "Click where the words should go and type. To change them later, click them with this tool.", icon(Tool.Text)),
                    Item("Color and size", "Use the last two buttons in the column of tools, before you draw.", "M12 3c4 5 6 8 6 11a6 6 0 0 1-12 0c0-3 2-6 6-11z"),
                    Item("Undo", "Click the curved arrow" + Or(Command.Undo) + " to take away the last thing you added.", Toolbar.UndoIcon),
                } },
                new Part { Title = "Add a GIF, sticker, emoji or meme", Lines = new[]
                {
                    Step("Click the GIF button in the column of tools."),
                    Step("Look through the tabs or type what you are looking for, then click a picture to add it."),
                    Step("Drag the picture to move it. Drag one of its corners to change its size."),
                    Item("Remove it", "Right-click the picture and choose Remove Picture.", "M4 6h16M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7M14 10v7"),
                    Item("Keep a favorite", "Click the star on a picture. The star tab shows the ones you kept.",
                        "M12 3l2.7 5.8 6.3.8-4.6 4.4 1.2 6.3L12 17.2 6.4 20.3 7.6 14 3 9.6l6.3-.8z"),
                    Item("No GIF button?", "Click the Croppet icon and turn on GIFs and stickers. They need the internet.", Question),
                } },
                new Part { Title = "Copy or save it", Lines = new[]
                {
                    Item("Copy", "Click the Copy button" + Or(Command.Copy) + ". Then paste the picture wherever you need it.", Toolbar.CopyIcon),
                    Item("Save", "Click the Save button" + Or(Command.Save) + " to keep it as a file. You choose the name and the folder.", Toolbar.SaveIcon),
                    Item("Does the GIF stand still?", "Some apps paste only a still picture. Save the screenshot and attach the file instead.",
                        "M3 5h18v14H3zM3 16l5-5 4 4 3-3 6 5M15 9v.1"),
                } },
                new Part { Title = "Copy without the tools", Lines = new[]
                {
                    Step("Click the Croppet icon and choose keys for one of these two. They have none until you do."),
                    Item("Copy area instantly", "Drag across the part you want. It is copied as soon as you let go.", Dashed),
                    Item("Copy screen instantly", "Copies the whole screen at once.", Screen),
                } },
                new Part { Title = "Change the shortcuts", Lines = new[]
                {
                    Step("Click the Croppet icon, then click the shortcut you want to change."),
                    Step("Press the new keys together. Press Esc if you want no keys for it."),
                    Item("Put them back", "Click “Reset all” to return every shortcut to how it was.", Again),
                } },
                new Part { Title = "Get the newest version", Lines = new[]
                {
                    Item("Update", "Click the Croppet icon. When there is a new version, an Update button appears at the top. Click it, and Croppet installs it and opens again.", "M12 4v11M7 10l5 5 5-5M5 20h14"),
                } },
                new Part { Title = "If something goes wrong", Lines = new[]
                {
                    Item("The icon is missing", "Click the ^ arrow beside the clock. Drag the Croppet icon from there onto the taskbar to keep it in view.", Look.Viewfinder),
                    Item("The keys do nothing", "Another app may be using them. Choose different ones.", "M2 6h20v12H2zM6 10v.1M10 10v.1M14 10v.1M18 10v.1M7 14h10"),
                } },
            };
        }

        /// <summary>Everything in the window, at its full height.</summary>
        public static FrameworkElement Page(ResourceDictionary styles)
        {
            var page = new StackPanel { Margin = new Thickness(28, 4, 28, 28), MaxWidth = 560, Resources = styles };
            TextElement.SetFontFamily(page, new FontFamily("Segoe UI"));
            TextElement.SetFontSize(page, 14);
            page.SetResourceReference(TextElement.ForegroundProperty, "Text");
            foreach (var part in Parts())
            {
                var title = new TextBlock { Text = part.Title, FontSize = 20, FontWeight = FontWeights.Bold, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 24, 0, 8) };
                page.Children.Add(title);
                for (int i = 0; i < part.Lines.Length; i++) page.Children.Add(Row(part.Lines[i], i + 1));
            }
            return page;
        }

        private static UIElement Row(Line line, int number)
        {
            var words = new TextBlock { TextWrapping = TextWrapping.Wrap, LineHeight = 20, Margin = new Thickness(12, 4, 0, 4) };
            if (line.Name != null) words.Inlines.Add(new Bold(new Run(line.Name + "  ")));
            words.Inlines.Add(new Run(line.Text));
            if (line.Name == null) AutomationProperties.SetName(words, number + ". " + line.Text);

            // Tools look as they do beside the screenshot.
            var badge = new Border { Width = 28, Height = 28, VerticalAlignment = VerticalAlignment.Top };
            FrameworkElement mark;
            if (line.Name == null)
            {
                mark = new TextBlock { Text = number.ToString(), FontWeight = FontWeights.SemiBold, Foreground = Brushes.White };
                badge.Background = Look.Accent;
                badge.CornerRadius = new CornerRadius(14);
            }
            else
            {
                mark = Look.Icon(line.Icon, 17, 1.5);
                Look.Bar(badge).CornerRadius = new CornerRadius(7);
            }
            mark.HorizontalAlignment = HorizontalAlignment.Center;
            mark.VerticalAlignment = VerticalAlignment.Center;
            badge.Child = mark;

            var row = new DockPanel { Margin = new Thickness(0, 0, 0, 8) };
            DockPanel.SetDock(badge, Dock.Left);
            row.Children.Add(badge);
            row.Children.Add(words);
            return row;
        }
    }
}
