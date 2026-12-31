// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using Roda.Common;
using Struo.Core;
using Struo.Pictures;
using Struo.Terminal;

namespace Struo
{
    public static class App
    {
        /// <summary>Struo's parts. A new one (local models, say) is added here.</summary>
        private static IStruoModule[] Modules() => new IStruoModule[] { new PicturesModule(), new TerminalModule() };

        [STAThread]
        public static void Main()
        {
            string data = SettingsStore.DefaultFolder;
            // One Struo for each data folder; starting it again brings the open one forward.
            string name = "Local\\Struo-" + Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
                System.Text.Encoding.UTF8.GetBytes(Path.GetFullPath(data).ToLowerInvariant())), 0, 8);
            using var show = new EventWaitHandle(false, EventResetMode.AutoReset, name, out bool first);
            if (!first) { show.Set(); return; }

            var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
            app.DispatcherUnhandledException += (s, e) =>
            {
                MessageBox.Show(e.Exception.Message, "Struo", MessageBoxButton.OK, MessageBoxImage.Warning);
                e.Handled = true;
            };
            var look = app.Resources.MergedDictionaries;
            look.Add(RodaSettings.Colours(RodaSettings.IsDark));
            look.Add(new ResourceDictionary { Source = new Uri("/Struo;component/Look.xaml", UriKind.Relative) });
            RodaTitleBar.MatchAll(() => RodaSettings.IsDark);
            WindowIcon.Changed += () =>
            {
                look[0] = RodaSettings.Colours(RodaSettings.IsDark);
                foreach (Window w in app.Windows) RodaTitleBar.Match(w, RodaSettings.IsDark);
            };
            var window = new MainWindow(new SettingsStore(data), Modules());
            app.SessionEnding += (s, e) => window.AskBeforeClosing = false; // Windows shuts down: a question would only hold it up
            ThreadPool.RegisterWaitForSingleObject(show, (s, t) => window.Dispatcher.BeginInvoke(() =>
            {
                if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
                window.Activate();
            }), null, -1, false);
            app.Run(window);
        }
    }

    internal sealed class WindowPlace
    {
        public double Left { get; set; }
        public double Top { get; set; }
        public double Width { get; set; }
        public double Height { get; set; }
        public bool OnTop { get; set; }
    }

    internal sealed class MainWindow : Window, IStruoHost
    {
        private readonly SettingsStore _store;
        private readonly List<IRunsPrograms> _running = new List<IRunsPrograms>();
        public bool AskBeforeClosing { get; set; } = true;
        private readonly TextBlock _status = new TextBlock { Margin = new Thickness(12, 5, 12, 8), Opacity = 0.75, TextTrimming = TextTrimming.CharacterEllipsis };

        public MainWindow(SettingsStore store, IStruoModule[] modules)
        {
            _store = store;
            SetResourceReference(BackgroundProperty, "SettingsContentBackground");
            SetResourceReference(ForegroundProperty, "RodaBarText");
            FontFamily = RodaFonts.Text;
            FontSize = RodaFonts.MediumSize;
            Title = modules.Length == 1 ? "Struo – " + modules[0].Title : "Struo";
            var place = store.Load<WindowPlace>("window");
            Width = 1100; Height = 720; MinWidth = 620; MinHeight = 400;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            var screens = new Rect(SystemParameters.VirtualScreenLeft, SystemParameters.VirtualScreenTop, SystemParameters.VirtualScreenWidth, SystemParameters.VirtualScreenHeight);
            if (place.Width >= MinWidth && place.Height >= MinHeight && screens.Contains(new Point(place.Left + place.Width / 2, place.Top + 20)))
            {
                WindowStartupLocation = WindowStartupLocation.Manual;
                Left = place.Left; Top = place.Top; Width = place.Width; Height = place.Height;
            }
            Topmost = place.OnTop;

            var onTop = new CheckBox { Content = Texts.Of("Keep on top"), IsChecked = Topmost, Margin = new Thickness(0, 0, 12, 4) };
            onTop.Click += (s, e) => Topmost = onTop.IsChecked == true;
            var about = new Button { Content = Texts.Of("About"), Margin = new Thickness(0, 0, 8, 4), Padding = new Thickness(10, 3, 10, 3) };
            about.Click += (s, e) => AboutWindow.ShowFor(this, Status);
            var bottom = new DockPanel();
            DockPanel.SetDock(onTop, Dock.Right);
            DockPanel.SetDock(about, Dock.Right);
            bottom.Children.Add(onTop);
            bottom.Children.Add(about);
            bottom.Children.Add(_status);

            var root = new DockPanel();
            DockPanel.SetDock(bottom, Dock.Bottom);
            root.Children.Add(bottom);
            if (modules.Length == 1) root.Children.Add(ViewOf(modules[0]));
            else
            {
                var tabs = new TabControl();
                foreach (IStruoModule m in modules)
                {
                    var tab = new TabItem { Header = m.Title, Content = ViewOf(m), AllowDrop = true };
                    // A file dragged over a tab opens it, so that a picture can go to a terminal. The tab itself takes no files.
                    tab.DragEnter += (s, e) => { if (e.Data.GetDataPresent(DataFormats.FileDrop)) tabs.SelectedItem = tab; };
                    tab.DragOver += (s, e) => { e.Effects = DragDropEffects.None; e.Handled = true; };
                    tabs.Items.Add(tab);
                }
                root.Children.Add(tabs);
            }
            Content = root;
            SourceInitialized += (s, e) => WindowIcon.Follow(this);
            Closing += (s, e) =>
            {
                if (AskBeforeClosing && !MayEndPrograms()) { e.Cancel = true; return; }
                Rect r = WindowState == WindowState.Normal ? new Rect(Left, Top, Width, Height) : RestoreBounds;
                if (r.IsEmpty) return;
                try { _store.Save("window", new WindowPlace { Left = r.Left, Top = r.Top, Width = r.Width, Height = r.Height, OnTop = Topmost }); }
                catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { }
            };
        }

        private UIElement ViewOf(IStruoModule module)
        {
            object view = module.CreateView(this);
            if (view is IRunsPrograms runs) _running.Add(runs);
            return (UIElement)view;
        }

        private bool MayEndPrograms()
        {
            string[] names = _running.SelectMany(r => r.StillRunning()).Distinct().ToArray();
            return names.Length == 0 || MessageBox.Show(this,
                Texts.Of("These programs are still running in Struo: {0}.\n\nIf you close Struo, they end, and you can lose unsaved work.", string.Join(", ", names)),
                Texts.Of("Close Struo"), MessageBoxButton.OKCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel) == MessageBoxResult.OK;
        }

        public T LoadSettings<T>(string id) where T : class, new() => _store.Load<T>(id);
        public void SaveSettings<T>(string id, T settings) where T : class => _store.Save(id, settings);
        public void Status(string text) { _status.Text = text; _status.ToolTip = text; }
    }
}
