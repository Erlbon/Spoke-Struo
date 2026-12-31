// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using Roda.Common;

namespace Struo
{
    /// <summary>
    /// The program's icon, dark or light, as in Spoke-Sincere: on the title bar as Struo's own pages (Roda's theme, or without
    /// Roda Windows' setting for programs), on the taskbar as Windows' setting for itself. The file, the Start menu and a pinned
    /// button have one fixed icon, the dark one.
    /// </summary>
    internal static class WindowIcon
    {
        private const string Key = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
        private static readonly byte[] Dark = Read("Struo.ico"), Light = Read("Struo-light.ico");
        private static (bool Programs, bool Taskbar)? _shown;

        /// <summary>After the look or Windows' setting for the taskbar changed.</summary>
        public static event Action Changed;

        private static byte[] Read(string name)
        {
            using Stream s = typeof(WindowIcon).Assembly.GetManifestResourceStream(name);
            using var m = new MemoryStream();
            s.CopyTo(m);
            return m.ToArray();
        }

        /// <summary>One picture of the icon, for a page.</summary>
        public static ImageSource Picture(bool onLight, int size) =>
            new IconBitmapDecoder(new MemoryStream(onLight ? Light : Dark), BitmapCreateOptions.None, BitmapCacheOption.OnLoad)
                .Frames.OrderBy(f => f.PixelWidth).First(f => f.PixelWidth >= size);

        /// <summary>Puts the right icons on the window now, and again within a second of a change.</summary>
        public static void Follow(Window window)
        {
            Show(window);
            var timer = new DispatcherTimer(TimeSpan.FromSeconds(1), DispatcherPriority.Background, (s, e) => Show(window), window.Dispatcher);
            window.Closed += (s, e) => timer.Stop();
        }

        private static void Show(Window window)
        {
            var now = (Programs: !RodaSettings.IsDark, Taskbar: TaskbarIsLight);
            if (now == _shown) return;
            bool first = _shown == null;
            _shown = now;
            window.Icon = BitmapFrame.Create(new MemoryStream(now.Programs ? Light : Dark));
            // Window.Icon sets both; the large one, which the taskbar uses, goes by Windows' other setting.
            SendMessage(new WindowInteropHelper(window).Handle, WmSetIcon, IconBig, now.Taskbar ? LightBig.Value : DarkBig.Value);
            if (!first) Changed?.Invoke();
        }

        private static readonly Lazy<IntPtr> DarkBig = new Lazy<IntPtr>(() => Handle(Dark)), LightBig = new Lazy<IntPtr>(() => Handle(Light));

        /// <summary>The icon at the taskbar's size, as a handle Windows keeps for as long as Struo runs.</summary>
        private static IntPtr Handle(byte[] ico)
        {
            int want = GetSystemMetrics(SmCxIcon), count = BitConverter.ToUInt16(ico, 4);
            var sizes = Enumerable.Range(0, count).Select(n => (Size: ico[6 + 16 * n] == 0 ? 256 : ico[6 + 16 * n],
                Length: BitConverter.ToInt32(ico, 6 + 16 * n + 8), At: BitConverter.ToInt32(ico, 6 + 16 * n + 12))).OrderBy(e => e.Size).ToList();
            var best = sizes.FirstOrDefault(e => e.Size >= want);
            if (best.Length == 0) best = sizes.Last();
            return CreateIconFromResourceEx(ico.AsSpan(best.At, best.Length).ToArray(), best.Length, true, 0x00030000, want, want, 0);
        }

        private static bool TaskbarIsLight => Registry.GetValue(Key, "SystemUsesLightTheme", 0) is int v && v != 0;

        private const int WmSetIcon = 0x80, SmCxIcon = 11;
        private static readonly IntPtr IconBig = 1;

        [DllImport("user32.dll", EntryPoint = "SendMessageW")]
        private static extern IntPtr SendMessage(IntPtr window, int message, IntPtr w, IntPtr l);

        [DllImport("user32.dll")]
        private static extern int GetSystemMetrics(int index);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr CreateIconFromResourceEx(byte[] bits, int length, bool icon, int version, int cx, int cy, int flags);
    }
}
