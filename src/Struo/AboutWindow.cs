// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using Roda.Common;
using Struo.Core;

namespace Struo
{
    /// <summary>About as an entry in a dictionary, the template every Spoke shares (Spoke-Sincere, docs\SPOKE-TEMPLATE.md):
    /// the word, where it comes from, two meanings, Send feedback, quiet lines, and Texts.Of("made by erlbon").</summary>
    internal sealed class AboutWindow : Window
    {
        // art\erlbon\erlbon-solid-black.svg, in its 100 x 100 units.
        private const string Mark = "M25 6.7 L75 6.7 96.5 44 91 50 96.5 56 75 93.3 63.5 93.3 63.5 79.3 67 79.3 80 57 63.5 57 63.5 43 80 43 67 20.7 56.5 20.7 56.5 93.3 43.5 93.3 43.5 20.7 33 20.7 20 43 36.5 43 36.5 57 20 57 33 79.3 36.5 79.3 36.5 93.3 25 93.3 0 50 Z";
        private static AboutWindow _open;
        private readonly Action<string> _status;

        public static void ShowFor(Window owner, Action<string> status)
        {
            if (_open != null) { _open.Activate(); return; }
            _open = new AboutWindow(status) { Owner = owner };
            _open.Closed += (s, e) => _open = null;
            _open.Show();
        }

        private AboutWindow(Action<string> status)
        {
            _status = status;
            Title = Texts.Of("About Struo");
            Width = 640;
            SizeToContent = SizeToContent.Height;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
            ShowInTaskbar = false;
            SetResourceReference(StyleProperty, "RodaWindow");
            SetResourceReference(BackgroundProperty, "SettingsContentBackground");
            SetResourceReference(ForegroundProperty, "RodaBarText");
            FontFamily = RodaFonts.Text;
            FontSize = RodaFonts.MediumSize;
            Fill();
            WindowIcon.Changed += Fill;
            Closed += (s, e) => WindowIcon.Changed -= Fill;
            KeyDown += (s, e) => { if (e.Key == Key.Escape) Close(); };
        }

        /// <summary>Filled again when the look changes.</summary>
        private void Fill()
        {
            var amber = (Brush)FindResource("RodaAccent");
            var page = new StackPanel { Margin = new Thickness(28, 22, 28, 18) };

            var head = new DockPanel();
            var icon = new Image { Source = WindowIcon.Picture(!RodaSettings.IsDark, 48), Width = 48, Height = 48, VerticalAlignment = VerticalAlignment.Top };
            DockPanel.SetDock(icon, Dock.Right);
            head.Children.Add(icon);
            var words = new StackPanel();
            words.Children.Add(new TextBlock { Text = "stru·o", FontFamily = new FontFamily("Georgia"), FontSize = 37, FontWeight = FontWeights.Bold });
            words.Children.Add(new TextBlock { Text = Texts.Of("verb, Latin: I build, I arrange"), FontFamily = new FontFamily("Georgia"), FontSize = 15, FontStyle = FontStyles.Italic, Opacity = 0.65, Margin = new Thickness(0, 2, 0, 0) });
            head.Children.Add(words);
            page.Children.Add(head);

            var meanings = new Grid { Margin = new Thickness(0, 22, 0, 0), MaxWidth = 600, HorizontalAlignment = HorizontalAlignment.Left };
            meanings.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(30) });
            meanings.ColumnDefinitions.Add(new ColumnDefinition());
            string[] said =
            {
                Texts.Of("to build; to put in order, to arrange."),
                Texts.Of("a program that shows the pictures your AI tools make, as soon as they are saved, and opens AI tools in terminals. Struo itself never goes online. The programs that you open in a terminal can."),
            };
            for (int i = 0; i < said.Length; i++)
            {
                meanings.RowDefinitions.Add(new RowDefinition());
                var n = new TextBlock { Text = (i + 1).ToString(), FontFamily = new FontFamily("Georgia"), FontSize = 16.5, FontWeight = FontWeights.Bold };
                var t = new TextBlock { Text = said[i], FontFamily = new FontFamily("Georgia"), FontSize = 16.5, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 10) };
                Grid.SetRow(n, i); Grid.SetRow(t, i); Grid.SetColumn(t, 1);
                meanings.Children.Add(n); meanings.Children.Add(t);
            }
            page.Children.Add(meanings);

            var send = new Button { Content = Texts.Of("Send feedback..."), Padding = new Thickness(12, 6, 12, 6), Foreground = amber,
                ToolTip = Texts.Of("Opens a public page on GitHub, with Struo's version and Windows' build filled in.\nNothing is sent until you send it there.") };
            send.Click += (s, e) => Open(Feedback.Link());
            page.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 14, 0, 24), Children = { send } });

            page.Children.Add(Quiet(amber, (Texts.Of("Version {0}, built {1}", Feedback.Version, Feedback.BuildDate) + "   ·   Apache License 2.0   ·   ", null),
                (Texts.Of("Struo on GitHub"), Feedback.Project), ("   ·   ", null), ("Roda", Feedback.Roda)));
            var built = Quiet(amber, (Texts.Of("Built with "), null), (".NET 10", "https://dotnet.microsoft.com/"), (Texts.Of(" and "), null),
                ("WPF", "https://github.com/dotnet/wpf"), (Texts.Of(". The "), null), (".NET 10 Desktop Runtime", "https://dotnet.microsoft.com/download/dotnet/10.0"), (Texts.Of(" is an extra download."), null));
            built.Margin = new Thickness(0, 8, 0, 0);
            page.Children.Add(built);

            var made = new DockPanel { Margin = new Thickness(24, 10, 24, 10) };
            var mark = new Path { Data = Geometry.Parse(Mark), Fill = (Brush)FindResource("RodaBarText"), Stretch = Stretch.Uniform,
                Width = 28, Height = 28, Cursor = Cursors.Hand, ToolTip = Feedback.Erlbon };
            mark.MouseLeftButtonUp += (s, e) => Open(Feedback.Erlbon);
            DockPanel.SetDock(mark, Dock.Right);
            made.Children.Add(mark);
            var by = new TextBlock { Text = Texts.Of("made by erlbon"), Foreground = amber, Cursor = Cursors.Hand, VerticalAlignment = VerticalAlignment.Center };
            by.MouseLeftButtonUp += (s, e) => Open(Feedback.Erlbon);
            made.Children.Add(by);

            var all = new DockPanel();
            var line = new Border { BorderThickness = new Thickness(0, 1, 0, 0), BorderBrush = (Brush)FindResource("PaneLine"), Child = made };
            DockPanel.SetDock(line, Dock.Bottom);
            all.Children.Add(line);
            all.Children.Add(page);
            Content = all;
        }

        /// <summary>Dim text; the parts with a page are links to it.</summary>
        private TextBlock Quiet(Brush amber, params (string Text, string Page)[] parts)
        {
            var t = new TextBlock { TextWrapping = TextWrapping.Wrap, Opacity = 0.8, FontSize = 13 };
            foreach (var (text, page) in parts)
            {
                if (page == null) { t.Inlines.Add(new Run(text) { Foreground = (Brush)FindResource("RodaBarMuted") }); continue; }
                var link = new Hyperlink(new Run(text)) { Foreground = amber, TextDecorations = null, ToolTip = page };
                link.Click += (s, e) => Open(page);
                t.Inlines.Add(link);
            }
            return t;
        }

        private void Open(string page)
        {
            try { Process.Start(new ProcessStartInfo(page) { UseShellExecute = true }); }
            catch (System.ComponentModel.Win32Exception ex) { _status(Texts.Of("Could not open the page: {0}", ex.Message)); }
        }
    }
}
