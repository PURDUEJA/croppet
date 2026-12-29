using System;
using System.Diagnostics;
using System.Linq;
using System.Reflection;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Croppet
{
    /// <summary>The panel that opens from the icon beside the clock.</summary>
    internal sealed class Dropdown : Window
    {
        private const double Shadow = 16;

        private readonly HotKey hotKey;
        private readonly StackPanel rows = new StackPanel();
        private readonly TextBlock hint = new TextBlock { FontSize = 11, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 1, 0, 5) };
        private readonly TextBlock problem = new TextBlock { FontSize = 11, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 6, 0, 0) };
        private readonly Button resetAll, update;
        private readonly TextBlock updateText = new TextBlock { Margin = new Thickness(8, 0, 0, 1) };
        private readonly TextBlock updateProblem = new TextBlock
        {
            Text = "Croppet could not update itself. Download the new version and install it like the first time.",
            FontSize = 11, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 6, 0, 0),
        };
        private Command recording;
        private string[] held = new string[0];
        private Func<Size, Point> position;
        private bool isClosing;
        // Windows may refuse the dropdown the keyboard, and then never says when the user clicks elsewhere.
        private readonly DispatcherTimer clickWatch = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(50) };
        public DateTime ClosedAt { get; private set; }

        public Dropdown(HotKey hotKey, Action capture, Action howToUse, Action install, Action quit, bool dark)
        {
            this.hotKey = hotKey;
            Resources = Look.Styles(dark);
            Title = "Croppet";
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ShowInTaskbar = false;
            Topmost = true;
            UseLayoutRounding = true;
            SizeToContent = SizeToContent.WidthAndHeight;
            FontFamily = new FontFamily("Segoe UI");
            FontSize = 13;
            SetResourceReference(ForegroundProperty, "Text");
            hint.SetResourceReference(TextBlock.ForegroundProperty, "Faint");
            problem.SetResourceReference(TextBlock.ForegroundProperty, "Problem");
            // Read out by screen readers as soon as it appears.
            AutomationProperties.SetLiveSetting(problem, AutomationLiveSetting.Assertive);

            var main = new StackPanel { Orientation = Orientation.Horizontal };
            main.Children.Add(Look.Icon(Look.Viewfinder, 15, 1.4));
            main.Children.Add(new TextBlock { Text = "Capture Area", Margin = new Thickness(8, 0, 0, 1) });
            var captureButton = Button("MainButton", main, capture);
            AutomationProperties.SetName(captureButton, "Capture Area");

            var arrow = Look.Icon("M12 4v11M7 10l5 5 5-5M5 20h14", 14, 1.4);
            arrow.SetResourceReference(Shape.StrokeProperty, "Text");
            var news = new StackPanel { Orientation = Orientation.Horizontal };
            news.Children.Add(arrow);
            news.Children.Add(updateText);
            update = Button("MainButton", news, () =>
            {
                if (Updates.HasFailed) Process.Start(Updates.Page);
                else install();
            });
            updateProblem.SetResourceReference(TextBlock.ForegroundProperty, "Problem");
            update.SetResourceReference(BackgroundProperty, "Key");
            update.SetResourceReference(ForegroundProperty, "Text");
            update.Margin = new Thickness(0, 8, 0, 0);
            ShowUpdate(null);

            var link = new TextBlock { Text = "Reset all", FontSize = 11, Foreground = Look.Accent };
            resetAll = Button("PlainButton", link, Reset);
            resetAll.VerticalAlignment = VerticalAlignment.Center;

            var login = new CheckBox { Style = (Style)Resources["Switch"], IsChecked = OpenAtLogin };
            AutomationProperties.SetName(login, "Open on startup");
            login.Click += (s, e) =>
            {
                try
                {
                    OpenAtLogin = login.IsChecked == true;
                }
                catch (Exception error)
                {
                    ShowProblem(error.Message);
                }
                login.IsChecked = OpenAtLogin;
            };

            var gifs = new CheckBox { Style = (Style)Resources["Switch"], IsChecked = GifLibrary.Enabled };
            AutomationProperties.SetName(gifs, "GIFs and stickers");
            gifs.Click += (s, e) => GifLibrary.Enabled = gifs.IsChecked == true;
            var about = new TextBlock
            {
                Text = "From KLIPY, over the internet.", FontSize = 11, TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 4, 0, 0),
            };
            about.SetResourceReference(TextBlock.ForegroundProperty, "Faint");
            var gifRow = Sides(new TextBlock { Text = "GIFs and stickers", VerticalAlignment = VerticalAlignment.Center }, gifs);
            gifRow.Margin = new Thickness(0, 10, 0, 0);

            var help = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 11, 0, 0) };
            var question = Look.Icon("M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.3-1 .8-1 1.7M12 16.5v.1", 15, 1.3);
            question.SetResourceReference(Shape.StrokeProperty, "Text");
            question.VerticalAlignment = VerticalAlignment.Center;
            help.Children.Add(question);
            help.Children.Add(new TextBlock { Text = "How to use Croppet", Margin = new Thickness(6, 0, 0, 0) });
            var helpButton = Button("PlainButton", help, howToUse);
            AutomationProperties.SetName(helpButton, "How to use Croppet");

            var credit = new TextBlock { Text = "Made by PURDUEJA", FontSize = 11, Opacity = 0.7, Margin = new Thickness(0, 11, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            credit.SetResourceReference(TextBlock.ForegroundProperty, "Faint");

            var divider = new Rectangle { Height = 1, Margin = new Thickness(0, 11, 0, 12) };
            divider.SetResourceReference(Shape.FillProperty, "Edge");

            var content = new StackPanel { Margin = new Thickness(13) };
            foreach (var item in new UIElement[]
            {
                captureButton, update, updateProblem,
                Sides(new TextBlock { Text = "Shortcuts", FontWeight = FontWeights.Bold, Margin = new Thickness(0, 11, 0, 0) }, resetAll),
                hint, rows, problem, divider,
                Sides(new TextBlock { Text = "Open on startup", VerticalAlignment = VerticalAlignment.Center }, login),
                gifRow, about, helpButton,
                Sides(Button("PlainButton", new TextBlock { Text = "Quit Croppet", Margin = new Thickness(0, 11, 0, 0) }, quit), credit),
            }) content.Children.Add(item);

            var panel = new Border { Width = 280, CornerRadius = new CornerRadius(12), BorderThickness = new Thickness(1), Child = content };
            panel.SetResourceReference(Border.BackgroundProperty, "Window");
            panel.SetResourceReference(Border.BorderBrushProperty, "Rim");
            // The shadow is its own layer, because effects blur any text they touch.
            var shadow = new Border
            {
                CornerRadius = new CornerRadius(12), Background = Brushes.Black,
                Effect = new DropShadowEffect { BlurRadius = Shadow, ShadowDepth = 2, Direction = 270, Opacity = 0.35 },
            };
            var root = new Grid { Margin = new Thickness(Shadow) };
            root.Children.Add(shadow);
            root.Children.Add(panel);
            Content = root;

            UpdateRows();
            ShowBlocked();

            SourceInitialized += (s, e) => Native.MakePlain(new WindowInteropHelper(this).Handle);
            SizeChanged += (s, e) => MoveIntoPlace();  // Grows away from the taskbar when a message appears.
            Deactivated += (s, e) => Dismiss();
            Closing += (s, e) => isClosing = true;
            clickWatch.Tick += (s, e) => { if (Native.IsMouseDown && !IsMouseOver) Dismiss(); };
            Closed += (s, e) =>
            {
                clickWatch.Stop();
                ClosedAt = DateTime.UtcNow;
                StopRecording();
            };
        }

        /// <summary>Offers a newer version, or hides the button when there is none.</summary>
        public void ShowUpdate(string version)
        {
            updateText.Text = Updates.IsInstalling ? "Updating to " + version + "…" : (Updates.HasFailed ? "Download " : "Update to ") + version;
            update.IsEnabled = !Updates.IsInstalling;
            update.Opacity = Updates.IsInstalling ? 0.6 : 1;
            updateProblem.Visibility = version != null && Updates.HasFailed ? Visibility.Visible : Visibility.Collapsed;
            AutomationProperties.SetHelpText(update, Updates.HasFailed ? "Opens the download page" : "Installs it and reopens Croppet");
            AutomationProperties.SetName(update, updateText.Text);
            update.Visibility = version == null ? Visibility.Collapsed : Visibility.Visible;
        }

        // MARK: Placement

        /// <summary>Opens beside the taskbar, centred on the click and kept on screen. Everything is in real pixels.</summary>
        public void Open(Point click, Rect free)
        {
            position = size => Place(click, free, size, Shadow * VisualTreeHelper.GetDpi(this).DpiScaleX);
            // Start on the right screen, so Windows gives the window that screen's scale before it is measured.
            var window = new WindowInteropHelper(this).EnsureHandle();
            Native.Move(window, (int)free.X, (int)free.Y);
            Show();
            MoveIntoPlace();
            Activate();
            Native.SetForegroundWindow(window);
            clickWatch.Start();
        }

        private void MoveIntoPlace()
        {
            Native.RECT r;
            var window = new WindowInteropHelper(this).Handle;
            if (position == null || !Native.GetWindowRect(window, out r)) return;
            var p = position(new Size(r.Right - r.Left, r.Bottom - r.Top));
            Native.Move(window, (int)p.X, (int)p.Y);
        }

        /// <summary>The window includes a see-through border for the shadow, which may hang over the edges of the free area.</summary>
        public static Point Place(Point click, Rect free, Size size, double shadow)
        {
            double gap = shadow / 2, spill = shadow - gap;
            double x = Math.Max(free.Left - spill, Math.Min(click.X - size.Width / 2, free.Right + spill - size.Width));
            // Below a taskbar at the top of the screen, otherwise at the bottom.
            double y = click.Y < free.Top ? free.Top - spill : free.Bottom + spill - size.Height;
            // Beside the click when the taskbar is on the left or right.
            if (click.X < free.Left || click.X > free.Right)
                y = Math.Max(free.Top - spill, Math.Min(click.Y - size.Height / 2, free.Bottom + spill - size.Height));
            return new Point(Math.Round(x), Math.Round(y));
        }

        public void Dismiss() { if (!isClosing) Close(); }

        // MARK: Shortcuts

        private void UpdateRows()
        {
            hint.Text = recording == null ? "Click one to change it."
                : "Press the new keys, or Esc for none. Click it again to keep the old ones. If nothing happens, Windows or another app is using those keys.";
            resetAll.Visibility = Command.All.Any(c => !c.IsStandard) ? Visibility.Visible : Visibility.Collapsed;

            if (rows.Children.Count == 0)
                foreach (var command in Command.All)
                {
                    var target = command;
                    rows.Children.Add(Button("Row", null, () =>
                    {
                        bool wasRecording = recording == target;
                        StopRecording();
                        if (!wasRecording) StartRecording(target);
                    }));
                }
            for (int i = 0; i < Command.All.Length; i++)
            {
                var command = Command.All[i];
                var row = (Button)rows.Children[i];
                bool isRecording = recording == command;
                var shortcut = command.Shortcut;
                var keys = new StackPanel { Orientation = Orientation.Horizontal };
                foreach (var key in isRecording ? held : shortcut == null ? new string[0] : shortcut.Keys) keys.Children.Add(KeyCap(key));
                if (isRecording)
                    keys.Children.Add(new TextBlock { Text = held.Length == 0 ? "Press keys…" : "…", Foreground = Look.Accent, Margin = new Thickness(3, 0, 0, 0) });
                else if (shortcut == null)
                {
                    var none = new TextBlock { Text = "Not set" };
                    none.SetResourceReference(TextBlock.ForegroundProperty, "Faint");
                    keys.Children.Add(none);
                }
                row.Content = Sides(new TextBlock { Text = command.Name, VerticalAlignment = VerticalAlignment.Center }, keys);
                row.BorderBrush = isRecording ? Look.Accent : Brushes.Transparent;
                AutomationProperties.SetName(row, command.Name + " shortcut, " + (isRecording ? "press the new keys" : shortcut == null ? "not set" : shortcut.Label));
                AutomationProperties.SetHelpText(row, "Changes the shortcut");
            }
        }

        private static UIElement KeyCap(string key)
        {
            var cap = new Border
            {
                Child = new TextBlock
                {
                    Text = key, FontSize = 12, MinWidth = 10, TextAlignment = TextAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                },
                Height = 20, Padding = new Thickness(4, 0, 4, 1), Margin = new Thickness(3, 0, 0, 0),
                CornerRadius = new CornerRadius(5), BorderThickness = new Thickness(1),
            };
            cap.SetResourceReference(Border.BackgroundProperty, "Key");
            cap.SetResourceReference(Border.BorderBrushProperty, "Edge");
            return cap;
        }

        public void StartRecording(Command command)
        {
            ShowProblem(null);
            recording = command;
            hotKey.Unregister();  // So its own keys can be pressed here.
            UpdateRows();
        }

        private void StopRecording()
        {
            if (recording == null) return;
            recording = null;
            held = new string[0];
            hotKey.Register();
            ShowBlocked();
            UpdateRows();
        }

        protected override void OnPreviewKeyDown(KeyEventArgs e)
        {
            var key = Shortcut.KeyOf(e);
            if (recording == null)
            {
                if (key == Key.Escape) Dismiss();
                return;
            }
            e.Handled = true;
            Press(Keyboard.Modifiers, key);
        }

        protected override void OnPreviewKeyUp(KeyEventArgs e)
        {
            if (recording == null) return;
            e.Handled = true;
            // Windows reports Print Screen only when it is let go.
            if (Shortcut.KeyOf(e) == Key.Snapshot) Press(Keyboard.Modifiers, Key.Snapshot);
            else ShowHeld(Keyboard.Modifiers);
        }

        private void ShowHeld(ModifierKeys modifiers)
        {
            held = Shortcut.Names(modifiers).ToArray();
            UpdateRows();
        }

        /// <summary>Handles a key pressed while recording.</summary>
        public void Press(ModifierKeys modifiers, Key key)
        {
            if (Shortcut.IsModifier(key))
            {
                ShowHeld(modifiers);
                return;
            }
            var refusal = Assign(modifiers, key, recording, hotKey);
            if (refusal == null) StopRecording();
            else ShowProblem(refusal);
        }

        /// <summary>Saves the pressed keys for the command, or returns why they can't be used. Esc leaves it without any.</summary>
        public static string Assign(ModifierKeys modifiers, Key key, Command command, HotKey hotKey)
        {
            if (key == Key.Escape)
            {
                command.Shortcut = null;
                return null;
            }
            var shortcut = Shortcut.From(modifiers, key);
            if (shortcut == null) return "Hold Ctrl or Alt as well, or use a function key.";
            var other = Command.Using(shortcut);
            if (other != null && other != command) return shortcut.Label + " is already used for " + other.Name + ".";
            if (Command.Everywhere.Contains(command) && !hotKey.IsFree(shortcut)) return Taken(shortcut, command);
            command.Shortcut = shortcut;
            return null;
        }

        private static string Taken(Shortcut shortcut, Command command)
        {
            return "Another app is using " + shortcut.Label + ". Pick different keys for " + command.Name + ".";
        }

        private void ShowBlocked()
        {
            ShowProblem(hotKey.Blocked == null ? null : Taken(hotKey.Blocked.Shortcut, hotKey.Blocked));
        }

        private void Reset()
        {
            StopRecording();
            Command.ResetAll();
            hotKey.Register();
            ShowBlocked();
            UpdateRows();
        }

        private void ShowProblem(string text)
        {
            problem.Text = text ?? "";
            problem.Visibility = text == null ? Visibility.Collapsed : Visibility.Visible;
        }

        // MARK: Open on startup

        private const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
        // Where Task Manager and Settings note the startup apps the user has turned off.
        private const string Approved = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";

        public static bool OpenAtLogin
        {
            get
            {
                using (var run = Registry.CurrentUser.OpenSubKey(Run))
                using (var approved = Registry.CurrentUser.OpenSubKey(Approved))
                {
                    var off = approved == null ? null : approved.GetValue("Croppet") as byte[];
                    return run != null && string.Equals(run.GetValue("Croppet") as string, LoginCommand, StringComparison.OrdinalIgnoreCase)
                        && !(off != null && off.Length > 0 && (off[0] & 1) == 1);
                }
            }
            set
            {
                using (var approved = Registry.CurrentUser.OpenSubKey(Approved, true))
                    if (approved != null) approved.DeleteValue("Croppet", false);
                using (var run = Registry.CurrentUser.CreateSubKey(Run))
                {
                    if (value) run.SetValue("Croppet", LoginCommand);
                    else run.DeleteValue("Croppet", false);
                }
            }
        }

        private static string LoginCommand
        {
            get { return "\"" + Assembly.GetExecutingAssembly().Location + "\" " + Program.Quietly; }
        }

        // MARK: Building blocks

        private Button Button(string style, UIElement content, Action action)
        {
            var button = new Button { Style = (Style)Resources[style], Content = content };
            button.Click += (s, e) => action();
            return button;
        }

        private static FrameworkElement Sides(UIElement left, UIElement right)
        {
            var row = new DockPanel();
            DockPanel.SetDock(right, Dock.Right);
            row.Children.Add(right);
            row.Children.Add(left);
            return row;
        }
    }
}
