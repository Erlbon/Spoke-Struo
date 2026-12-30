// Spoke-Struo. Licensed under the Apache License 2.0.
// Embedded terminal host for interactive CLI/agent sessions (Claude Code CLI, agy, PowerShell)
// with split panes, Roda Metal Light / Dark toolbar styling, and double-line ornament (2723).

using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using Quadrum.Terminal;
using Roda.TerminalCore;
using Struo.Core;

namespace Struo.Terminal;

public sealed class TerminalWorkspaceView : DockPanel, IRunsPrograms
{
    private readonly IStruoHost _host;
    private readonly TerminalSettings _settings;
    private readonly List<TerminalPane> _panes = new();
    private readonly Grid _paneContainer = new();
    private readonly TextBox _workdirBox;
    private bool _verticalSplit = true;
    private TerminalPane? _activePane;

    public TerminalWorkspaceView(IStruoHost host)
    {
        _host = host;
        _settings = host.LoadSettings<TerminalSettings>("terminal");
        if (_settings.FontSize < 9.0 || _settings.FontSize > 28.0) _settings.FontSize = 13.5;
        if (string.IsNullOrWhiteSpace(_settings.WorkingDirectory) || !Directory.Exists(_settings.WorkingDirectory))
        {
            _settings.WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        }

        // Top toolbar (Metal Light / Dark neutral, sentence case)
        var toolbar = new WrapPanel { Margin = new Thickness(8, 6, 8, 6), VerticalAlignment = VerticalAlignment.Center };

        toolbar.Children.Add(MakeButton("Claude Code", () => AddPane(StruoTerminalPreset.ClaudeCode),
            Texts.Of("Open Claude Code in a terminal. It also keeps the usage limits that Roda shows up to date.")));
        toolbar.Children.Add(MakeButton("agy", () => AddPane(StruoTerminalPreset.AntigravityCli),
            Texts.Of("Open the Antigravity CLI (agy) in a terminal")));
        toolbar.Children.Add(MakeButton("PowerShell", () => AddPane(StruoTerminalPreset.PowerShell),
            Texts.Of("Open PowerShell in a terminal")));

        toolbar.Children.Add(MakeSeparator());
        toolbar.Children.Add(MakeButton(Texts.Of("Split right"), () => SetSplitOrientation(vertical: true),
            Texts.Of("Show the open terminals side by side")));
        toolbar.Children.Add(MakeButton(Texts.Of("Split down"), () => SetSplitOrientation(vertical: false),
            Texts.Of("Show the open terminals one above the other")));
        toolbar.Children.Add(MakeButton(Texts.Of("Close pane"), CloseActivePane, Texts.Of("Close the chosen terminal")));

        toolbar.Children.Add(MakeSeparator());
        toolbar.Children.Add(MakeButton(Texts.Of("Copy"), () => _activePane?.Control.CopySelection(), Texts.Of("Copy the selected text (Ctrl+Shift+C)")));
        toolbar.Children.Add(MakeButton(Texts.Of("Paste"), () => _activePane?.Control.PasteClipboard(), Texts.Of("Paste into the chosen terminal (Ctrl+Shift+V)")));
        toolbar.Children.Add(MakeButton("A-", () => AdjustFontSize(-1.0), Texts.Of("Smaller text")));
        toolbar.Children.Add(MakeButton("A+", () => AdjustFontSize(1.0), Texts.Of("Larger text")));

        toolbar.Children.Add(MakeSeparator());
        toolbar.Children.Add(new TextBlock
        {
            Text = Texts.Of("Folder:"),
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(4, 0, 4, 0),
            Opacity = 0.8,
        });
        _workdirBox = new TextBox
        {
            Text = _settings.WorkingDirectory,
            Width = 220,
            VerticalContentAlignment = VerticalAlignment.Center,
            Padding = new Thickness(6, 2, 6, 2),
            ToolTip = Texts.Of("The folder that new terminals start in"),
        };
        _workdirBox.LostFocus += (_, _) => PersistWorkingDirectory();
        _workdirBox.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Return) PersistWorkingDirectory();
        };
        toolbar.Children.Add(_workdirBox);

        // 2723: Thin double-line ornament separating toolbar from terminal panes
        var doubleRule = new Border
        {
            Height = 4,
            BorderBrush = new SolidColorBrush(Color.FromRgb(0x9A, 0xA0, 0xA8)),
            BorderThickness = new Thickness(0, 1, 0, 1),
        };

        var headerStack = new StackPanel();
        headerStack.Children.Add(toolbar);
        headerStack.Children.Add(doubleRule);
        DockPanel.SetDock(headerStack, Dock.Top);
        Children.Add(headerStack);
        Children.Add(_paneContainer);

        Loaded += (_, _) =>
        {
            if (_panes.Count == 0)
            {
                AddPane(StruoTerminalPreset.PowerShell, byItself: true);
            }
        };

        Unloaded += (_, _) =>
        {
            // Keep sessions alive across tab switches; dispose on window close.
        };

        Dispatcher.ShutdownStarted += (_, _) => DisposeAll();
    }

    /// <summary>The PowerShell that the tab opens by itself counts only after the user has typed in it.</summary>
    public IReadOnlyList<string> StillRunning() =>
        _panes.Where(p => p.IsRunning && (!p.ByItself || p.Control.HadInput)).Select(p => p.ProgramName).ToList();

    private void PersistWorkingDirectory()
    {
        string raw = _workdirBox.Text.Trim();
        if (Directory.Exists(raw))
        {
            _settings.WorkingDirectory = raw;
            Save();
        }
        else
        {
            _host.Status(Texts.Of("Folder not found: {0}", raw));
            _workdirBox.Text = _settings.WorkingDirectory;
        }
    }

    /// <summary>A settings file that is busy or read-only must not stop a terminal from opening.</summary>
    private void Save()
    {
        try { _host.SaveSettings("terminal", _settings); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { _host.Status(Texts.Of("Something went wrong: {0}", ex.Message)); }
    }

    private void AdjustFontSize(double delta)
    {
        _settings.FontSize = Math.Clamp(_settings.FontSize + delta, 9.0, 28.0);
        Save();
        foreach (TerminalPane pane in _panes)
        {
            pane.Control.FontSize = _settings.FontSize;
        }
    }

    private void SetSplitOrientation(bool vertical)
    {
        _verticalSplit = vertical;
        RebuildLayout();
    }

    private void AddPane(StruoTerminalPreset preset, bool byItself = false)
    {
        PersistWorkingDirectory();
        TerminalLaunchSpec spec = TerminalCommandBuilder.ForStruoPreset(preset, _settings.WorkingDirectory);
        var pane = new TerminalPane(spec, _settings.FontSize,
            onFocus: SetActivePane,
            onClose: ClosePane,
            onStatus: msg => Dispatcher.BeginInvoke(() => _host.Status(msg))) { ByItself = byItself };

        _panes.Add(pane);
        SetActivePane(pane);
        RebuildLayout();
        pane.Start();
        pane.Control.Focus();
    }

    private void SetActivePane(TerminalPane pane)
    {
        _activePane = pane;
        foreach (TerminalPane p in _panes)
        {
            p.SetActive(ReferenceEquals(p, pane));
        }
        _host.Status(Texts.Of("Terminal: {0}", pane.Title));
    }

    private void CloseActivePane()
    {
        if (_activePane is not null) ClosePane(_activePane);
    }

    private void ClosePane(TerminalPane pane)
    {
        int idx = _panes.IndexOf(pane);
        if (idx < 0) return;

        if (pane.IsRunning)
        {
            MessageBoxResult answer = MessageBox.Show(
                Texts.Of("{0} is still running. If you close it, the program ends, and you can lose unsaved work.", pane.Title),
                Texts.Of("Close pane"),
                MessageBoxButton.OKCancel,
                MessageBoxImage.Warning,
                MessageBoxResult.Cancel);
            if (answer != MessageBoxResult.OK) return;
        }

        _panes.RemoveAt(idx);
        pane.Dispose();

        if (_panes.Count > 0)
        {
            SetActivePane(_panes[Math.Clamp(idx, 0, _panes.Count - 1)]);
        }
        else
        {
            _activePane = null;
            _host.Status(Texts.Of("No terminal is open."));
        }

        RebuildLayout();
    }

    private void RebuildLayout()
    {
        _paneContainer.Children.Clear();
        _paneContainer.RowDefinitions.Clear();
        _paneContainer.ColumnDefinitions.Clear();

        if (_panes.Count == 0)
        {
            _paneContainer.Children.Add(new TextBlock
            {
                Text = Texts.Of("To open a terminal, choose Claude Code, agy or PowerShell above."),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Opacity = 0.7,
            });
            return;
        }

        for (int i = 0; i < _panes.Count; i++)
        {
            if (_verticalSplit)
            {
                _paneContainer.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 180 });
                Grid.SetColumn(_panes[i].Root, i * 2);
                Grid.SetRow(_panes[i].Root, 0);
                _paneContainer.Children.Add(_panes[i].Root);

                if (i < _panes.Count - 1)
                {
                    _paneContainer.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(4) });
                    var splitter = new GridSplitter
                    {
                        Width = 4,
                        HorizontalAlignment = HorizontalAlignment.Stretch,
                        VerticalAlignment = VerticalAlignment.Stretch,
                        Background = new SolidColorBrush(Color.FromRgb(0x31, 0x3B, 0x4F)),
                    };
                    Grid.SetColumn(splitter, i * 2 + 1);
                    Grid.SetRow(splitter, 0);
                    _paneContainer.Children.Add(splitter);
                }
            }
            else
            {
                _paneContainer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star), MinHeight = 120 });
                Grid.SetRow(_panes[i].Root, i * 2);
                Grid.SetColumn(_panes[i].Root, 0);
                _paneContainer.Children.Add(_panes[i].Root);

                if (i < _panes.Count - 1)
                {
                    _paneContainer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(4) });
                    var splitter = new GridSplitter
                    {
                        Height = 4,
                        HorizontalAlignment = HorizontalAlignment.Stretch,
                        VerticalAlignment = VerticalAlignment.Stretch,
                        Background = new SolidColorBrush(Color.FromRgb(0x31, 0x3B, 0x4F)),
                    };
                    Grid.SetRow(splitter, i * 2 + 1);
                    Grid.SetColumn(splitter, 0);
                    _paneContainer.Children.Add(splitter);
                }
            }
        }
    }

    private void DisposeAll()
    {
        foreach (TerminalPane pane in _panes.ToArray())
        {
            pane.Dispose();
        }
        _panes.Clear();
    }

    private static Button MakeButton(string label, Action onClick, string tooltip)
    {
        var btn = new Button
        {
            Content = label,
            Padding = new Thickness(9, 3, 9, 3),
            Margin = new Thickness(0, 0, 5, 0),
            ToolTip = tooltip,
            Focusable = false,
        };
        btn.Click += (_, _) => onClick();
        return btn;
    }

    private static FrameworkElement MakeSeparator() => new Border
    {
        Width = 1,
        Height = 18,
        Margin = new Thickness(4, 0, 8, 0),
        Background = new SolidColorBrush(Color.FromRgb(0x9A, 0xA0, 0xA8)),
        Opacity = 0.6,
    };

    private sealed class TerminalPane : IDisposable
    {
        private readonly TerminalLaunchSpec _spec;
        private readonly Action<TerminalPane> _onFocus;
        private readonly Action<TerminalPane> _onClose;
        private readonly Action<string> _onStatus;
        private readonly Ellipse _dot;
        private readonly TextBlock _titleText;
        private readonly Button _restartBtn;
        private readonly ContentControl _surfaceSlot;
        private TerminalEngineSession _session;
        private WpfTerminalControl _control;
        private bool _disposed;

        public Border Root { get; }
        public WpfTerminalControl Control => _control;
        public string Title => _titleText.Text;
        public string ProgramName => _spec.DisplayName;
        public bool ByItself { get; set; }
        public bool IsRunning => _session.IsRunning;

        public TerminalPane(
            TerminalLaunchSpec spec,
            double fontSize,
            Action<TerminalPane> onFocus,
            Action<TerminalPane> onClose,
            Action<string> onStatus)
        {
            _spec = spec;
            _onFocus = onFocus;
            _onClose = onClose;
            _onStatus = onStatus;

            _session = CreateSession();
            _control = CreateControl(_session, fontSize);

            _dot = new Ellipse
            {
                Width = 7,
                Height = 7,
                Fill = new SolidColorBrush(Color.FromRgb(0x2D, 0x7A, 0x4F)),
                Margin = new Thickness(0, 0, 6, 0),
                VerticalAlignment = VerticalAlignment.Center,
            };

            _titleText = new TextBlock
            {
                Text = spec.DisplayName,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = new SolidColorBrush(Color.FromRgb(0xE6, 0xE9, 0xEF)),
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis,
            };

            _restartBtn = new Button
            {
                Content = Texts.Of("Restart"),
                Padding = new Thickness(6, 1, 6, 1),
                Margin = new Thickness(0, 0, 4, 0),
                FontSize = 11,
                Visibility = Visibility.Collapsed,
                Focusable = false,
            };
            _restartBtn.Click += (_, _) => Restart();

            var closeBtn = new Button
            {
                Content = "×",
                Padding = new Thickness(6, 0, 6, 1),
                FontSize = 12,
                Focusable = false,
                ToolTip = Texts.Of("Close pane"),
            };
            closeBtn.Click += (_, _) => _onClose(this);

            var header = new DockPanel
            {
                Background = new SolidColorBrush(Color.FromRgb(0x1E, 0x25, 0x35)),
                Height = 24,
                LastChildFill = true,
            };
            DockPanel.SetDock(closeBtn, Dock.Right);
            DockPanel.SetDock(_restartBtn, Dock.Right);
            header.Children.Add(closeBtn);
            header.Children.Add(_restartBtn);

            var left = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(8, 0, 8, 0) };
            left.Children.Add(_dot);
            left.Children.Add(_titleText);
            header.Children.Add(left);

            _surfaceSlot = new ContentControl { Content = _control };

            var panel = new DockPanel();
            DockPanel.SetDock(header, Dock.Top);
            panel.Children.Add(header);
            panel.Children.Add(_surfaceSlot);

            Root = new Border
            {
                BorderBrush = new SolidColorBrush(Color.FromRgb(0x31, 0x3B, 0x4F)),
                BorderThickness = new Thickness(1),
                Child = panel,
            };
            Root.PreviewMouseDown += (_, _) => _onFocus(this);
        }

        public void SetActive(bool active)
        {
            Root.BorderBrush = active
                ? new SolidColorBrush(Color.FromRgb(0x3C, 0x5F, 0x86))
                : new SolidColorBrush(Color.FromRgb(0x31, 0x3B, 0x4F));
        }

        public void Start()
        {
            try
            {
                _session.StartPty(_spec);
                _dot.Fill = new SolidColorBrush(Color.FromRgb(0x4E, 0xBA, 0x7D));
                _restartBtn.Visibility = Visibility.Collapsed;
                _onStatus(Texts.Of("Started {0}", _spec.DisplayName));
            }
            catch (Exception ex)
            {
                _dot.Fill = new SolidColorBrush(Color.FromRgb(0xE8, 0xA3, 0x3D));
                _restartBtn.Visibility = Visibility.Visible;
                _session.FeedOutputText("\r\n" + Texts.Of("Could not start {0}: {1}", _spec.Executable, ex.Message) + "\r\n");
                _onStatus(Texts.Of("Could not start {0}: {1}", _spec.DisplayName, ex.Message));
            }
        }

        private void Restart()
        {
            ByItself = false;
            double size = _control.FontSize;
            _control.Dispose();
            _session.Dispose();

            _session = CreateSession();
            _control = CreateControl(_session, size);
            _surfaceSlot.Content = _control;
            _titleText.Text = _spec.DisplayName;
            Start();
            _control.Focus();
        }

        private TerminalEngineSession CreateSession()
        {
            var s = new TerminalEngineSession(
                columns: 100,
                rows: 30,
                defaultForeground: 0xFFE6E9EF,
                defaultBackground: 0xFF141923);

            s.TitleChanged += t =>
            {
                if (_disposed || string.IsNullOrWhiteSpace(t)) return;
                Root.Dispatcher.BeginInvoke(() => _titleText.Text = t);
            };
            s.ProcessExited += code =>
            {
                if (_disposed) return;
                Root.Dispatcher.BeginInvoke(() =>
                {
                    _dot.Fill = new SolidColorBrush(Color.FromRgb(0xE8, 0xA3, 0x3D));
                    _restartBtn.Visibility = Visibility.Visible;
                    _onStatus(Texts.Of("{0} exited ({1})", _spec.DisplayName, code));
                });
            };
            return s;
        }

        private WpfTerminalControl CreateControl(TerminalEngineSession session, double fontSize)
        {
            var c = new WpfTerminalControl(session, fontSize);
            c.GotKeyboardFocus += (_, _) => _onFocus(this);
            c.TextForFiles = paths => PictureFiles.ForTerminal(paths, _spec.Executable is "pwsh.exe" or "powershell.exe");
            c.ClipboardBusy += paste => _onStatus(paste ? Texts.Of("Could not paste: the clipboard is busy.") : Texts.Of("Could not copy: the clipboard is busy."));
            return c;
        }

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            _control.Dispose();
            _session.Dispose();
        }
    }
}
