using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows.Input;
using System.Windows.Interop;
using Microsoft.Win32;

namespace Croppet
{
    /// <summary>Everything the user can put on a shortcut.</summary>
    internal sealed class Command
    {
        public static readonly Command
            Capture = new Command("shortcut", "Capture area", ModifierKeys.Control | ModifierKeys.Shift, Key.D9),
            Copy = new Command("shortcut.copy", "Copy", ModifierKeys.Control, Key.C),
            Save = new Command("shortcut.save", "Save", ModifierKeys.Control, Key.S),
            Undo = new Command("shortcut.undo", "Undo", ModifierKeys.Control, Key.Z),
            SelectAll = new Command("shortcut.selectAll", "Select whole screen", ModifierKeys.Control, Key.A);
        public static readonly Command[] All = { Capture, Copy, Save, Undo, SelectAll };

        /// <summary>Where the settings are kept, for this user only. The tests use a different place.</summary>
        public static string Settings = @"Software\Croppet";

        public readonly string Name;
        public readonly Shortcut Standard;
        private readonly string setting;

        private Command(string setting, string name, ModifierKeys modifiers, Key key)
        {
            this.setting = setting;
            Name = name;
            Standard = new Shortcut(modifiers, key);
        }

        public Shortcut Shortcut
        {
            get
            {
                using (var settings = Registry.CurrentUser.OpenSubKey(Settings))
                {
                    var saved = settings == null ? null : settings.GetValue(setting) as int?;
                    return (saved.HasValue ? Croppet.Shortcut.FromNumber(saved.Value) : null) ?? Standard;
                }
            }
            set
            {
                using (var settings = Registry.CurrentUser.CreateSubKey(Settings))
                    settings.SetValue(setting, value.Number, RegistryValueKind.DWord);
            }
        }

        /// <summary>Puts every shortcut back. The other settings stay.</summary>
        public static void ResetAll()
        {
            using (var settings = Registry.CurrentUser.OpenSubKey(Settings, true))
                if (settings != null) foreach (var command in All) settings.DeleteValue(command.setting, false);
        }

        /// <summary>Removes every setting. Used when Croppet is uninstalled.</summary>
        public static void ForgetEverything() { Registry.CurrentUser.DeleteSubKeyTree(Settings, false); }

        /// <summary>The command already using these keys.</summary>
        public static Command Using(Shortcut shortcut)
        {
            return All.FirstOrDefault(c => c.Shortcut.Number == shortcut.Number);
        }
    }

    internal sealed class Shortcut
    {
        public readonly ModifierKeys Modifiers;
        public readonly Key Key;

        public Shortcut(ModifierKeys modifiers, Key key)
        {
            Modifiers = modifiers;
            Key = key;
        }

        /// <summary>Null when the key would get in the way of typing: only function keys and Print Screen work without Ctrl or Alt.</summary>
        public static Shortcut From(ModifierKeys modifiers, Key key)
        {
            if (key == Key.None || key == Key.Escape || IsModifier(key) || (modifiers & ModifierKeys.Windows) != 0) return null;
            if (!StandsAlone(key) && (modifiers & (ModifierKeys.Control | ModifierKeys.Alt)) == 0) return null;
            var shortcut = new Shortcut(modifiers, key);
            return shortcut.KeyName.Length == 0 ? null : shortcut;
        }

        /// <summary>The key behind an event, which Windows reports differently with Alt held or while composing text.</summary>
        public static Key KeyOf(KeyEventArgs e)
        {
            return e.Key == Key.System ? e.SystemKey
                : e.Key == Key.ImeProcessed ? e.ImeProcessedKey
                : e.Key == Key.DeadCharProcessed ? e.DeadCharProcessedKey : e.Key;
        }

        public uint VirtualKey { get { return (uint)KeyInterop.VirtualKeyFromKey(Key); } }

        /// <summary>How the shortcut is stored: modifiers above, key code below.</summary>
        public int Number { get { return (int)Modifiers << 16 | (int)VirtualKey; } }

        public static Shortcut FromNumber(int number)
        {
            return (number >> 16 & ~7) != 0 ? null
                : From((ModifierKeys)(number >> 16), KeyInterop.KeyFromVirtualKey(number & 0xFFFF));
        }

        /// <summary>One entry per key, in the order Windows shows them.</summary>
        public string[] Keys { get { return Names(Modifiers).Concat(new[] { KeyName }).ToArray(); } }

        public string Label { get { return string.Join("+", Keys); } }

        public static IEnumerable<string> Names(ModifierKeys modifiers)
        {
            if ((modifiers & ModifierKeys.Control) != 0) yield return "Ctrl";
            if ((modifiers & ModifierKeys.Alt) != 0) yield return "Alt";
            if ((modifiers & ModifierKeys.Shift) != 0) yield return "Shift";
        }

        private static bool StandsAlone(Key key) { return key >= Key.F1 && key <= Key.F24 || key == Key.Snapshot; }

        public static bool IsModifier(Key key)
        {
            return key >= Key.LeftShift && key <= Key.RightAlt || key == Key.LWin || key == Key.RWin
                || key == Key.CapsLock || key == Key.NumLock || key == Key.Scroll;
        }

        private string KeyName
        {
            get
            {
                if (Key >= Key.F1 && Key <= Key.F24) return Key.ToString();
                if (Key >= Key.D0 && Key <= Key.D9) return ((char)('0' + (Key - Key.D0))).ToString();
                if (Key >= Key.NumPad0 && Key <= Key.NumPad9) return "Num " + (Key - Key.NumPad0);
                switch (Key)
                {
                    case Key.Snapshot: return "PrtSc";
                    case Key.Space: return "Space";
                    case Key.Return: return "Enter";
                    case Key.Tab: return "Tab";
                    case Key.Back: return "Backspace";
                    case Key.Delete: return "Del";
                    case Key.Insert: return "Ins";
                    case Key.Left: return "←";
                    case Key.Right: return "→";
                    case Key.Up: return "↑";
                    case Key.Down: return "↓";
                    case Key.Home: return "Home";
                    case Key.End: return "End";
                    case Key.PageUp: return "PgUp";
                    case Key.PageDown: return "PgDn";
                    case Key.Multiply: return "Num *";
                    case Key.Add: return "Num +";
                    case Key.Subtract: return "Num -";
                    case Key.Decimal: return "Num .";
                    case Key.Divide: return "Num /";
                }
                // What the key types on the current keyboard layout. The top bit only marks accent keys.
                const uint toCharacter = 2;
                char c = (char)(Native.MapVirtualKey(VirtualKey, toCharacter) & 0x7FFF);
                return c > ' ' ? char.ToUpper(c).ToString() : "";
            }
        }
    }

    /// <summary>A system-wide hotkey. Needs no special rights, and sees only its own keys.</summary>
    internal sealed class HotKey : IDisposable
    {
        private readonly HwndSource window = new HwndSource(new HwndSourceParameters("Croppet") { WindowStyle = 0 });
        public bool IsRegistered { get; private set; }

        public HotKey(Action action)
        {
            window.AddHook(delegate(IntPtr w, int message, IntPtr id, IntPtr keys, ref bool handled)
            {
                if (message == Native.WM_HOTKEY)
                {
                    handled = true;
                    action();
                }
                return IntPtr.Zero;
            });
        }

        public bool Register(Shortcut shortcut)
        {
            Unregister();
            const uint noRepeat = 0x4000;
            // WPF numbers the modifiers the same way Windows does.
            return IsRegistered = Native.RegisterHotKey(window.Handle, 1, (uint)shortcut.Modifiers | noRepeat, shortcut.VirtualKey);
        }

        public void Unregister()
        {
            if (IsRegistered) Native.UnregisterHotKey(window.Handle, 1);
            IsRegistered = false;
        }

        public void Dispose()
        {
            Unregister();
            window.Dispose();
        }
    }
}
