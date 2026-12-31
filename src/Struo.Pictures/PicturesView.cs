// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;
using Struo.Core;

namespace Struo.Pictures
{
    /// <summary>The pictures on the left, newest first; the chosen one large on the right with its buttons.</summary>
    internal sealed class PicturesView : UserControl
    {
        private const int MostShown = 300;
        private static readonly SemaphoreSlim Decoding = new SemaphoreSlim(3);

        private sealed class Tile : ListBoxItem
        {
            public Picture Picture;
            public readonly Image Thumb = new Image { Width = 150, Height = 112, Stretch = Stretch.Uniform };
            public readonly TextBlock Note = new TextBlock { Text = Texts.Of("No preview"), Opacity = 0.6, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Visibility = Visibility.Collapsed };
            public readonly TextBlock Name1 = new TextBlock { Width = 150, TextTrimming = TextTrimming.CharacterEllipsis, TextAlignment = TextAlignment.Center, Margin = new Thickness(0, 4, 0, 0), FontSize = 12 };

            public Tile()
            {
                var pic = new Grid();
                pic.Children.Add(Thumb);
                pic.Children.Add(Note);
                var all = new StackPanel();
                all.Children.Add(pic);
                all.Children.Add(Name1);
                Content = all;
                Padding = new Thickness(6);
            }
        }

        private readonly IStruoHost _host;
        private readonly string _id;
        private readonly PicturesSettings _settings;
        private readonly Dictionary<string, Tile> _tiles = new Dictionary<string, Tile>(StringComparer.OrdinalIgnoreCase);
        private readonly ListBox _list = new ListBox { BorderThickness = new Thickness(0) };
        private readonly Image _large = new Image { Stretch = Stretch.Uniform, StretchDirection = StretchDirection.DownOnly, Margin = new Thickness(12) };
        private readonly TextBlock _empty = new TextBlock { TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(40), FontSize = 15, Opacity = 0.75 };
        private readonly TextBlock _info = new TextBlock { TextTrimming = TextTrimming.CharacterEllipsis, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(12, 0, 12, 6), Opacity = 0.75 };
        private readonly TextBox _words = new TextBox { VerticalContentAlignment = VerticalAlignment.Center };
        private readonly WrapPanel _buttons = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(8, 0, 8, 4) };
        private PictureWatcher _watcher;
        private int _generation, _shown;
        private Point? _dragFrom;

        public PicturesView(IStruoHost host, string id)
        {
            _host = host;
            _id = id;
            _settings = host.LoadSettings<PicturesSettings>(id);
            if (_settings.FillIn()) Save();
            Content = Build();
            ShowSelected();
            Watch();
        }

        private UIElement Build()
        {
            var ask = Button(Texts.Of("Copy request"), Texts.Of("Copies a request for a new picture; paste it into any AI"), CopyRequest);
            var hint = new TextBlock { Text = Texts.Of("Describe a new picture, or a change to the chosen one..."), Opacity = 0.55, IsHitTestVisible = false, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(14, 0, 0, 0) };
            _words.TextChanged += (s, e) => hint.Visibility = _words.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
            _words.KeyDown += (s, e) => { if (e.Key == Key.Enter) CopyRequest(); };
            var box = new Grid();
            box.Children.Add(_words);
            box.Children.Add(hint);
            Button folders = null;
            folders = Button(Texts.Of("Folders ▾"), Texts.Of("The folders Struo watches"), () => FoldersMenu(folders));
            var top = new DockPanel { Margin = new Thickness(10, 10, 8, 8) };
            DockPanel.SetDock(folders, Dock.Right);
            DockPanel.SetDock(ask, Dock.Right);
            top.Children.Add(folders);
            top.Children.Add(ask);
            top.Children.Add(box);

            var wrap = new FrameworkElementFactory(typeof(WrapPanel));
            _list.ItemsPanel = new ItemsPanelTemplate(wrap);
            _list.SetResourceReference(ItemsControl.ItemContainerStyleProperty, typeof(ListBoxItem));   // a Tile does not find it by itself
            ScrollViewer.SetHorizontalScrollBarVisibility(_list, ScrollBarVisibility.Disabled);
            _list.SelectionChanged += (s, e) => ShowSelected();
            _list.MouseDoubleClick += (s, e) => { if (Over(e) != null) OpenIt(); };
            _list.PreviewMouseLeftButtonDown += (s, e) => _dragFrom = Over(e) != null ? e.GetPosition(this) : null;
            _list.PreviewMouseMove += (s, e) => Drag(e, Over(e)?.Picture);
            _large.MouseLeftButtonDown += (s, e) => _dragFrom = e.GetPosition(this);
            _large.MouseMove += (s, e) => Drag(e, Selected?.Picture);

            void Add(string text, string tip, Action act) => _buttons.Children.Add(Button(text, tip, act));
            Add(Texts.Of("Edit"), Texts.Of("Copies a request to change this picture, with the words in the box; paste it into any AI"), () => CopyChange(true));
            Add(Texts.Of("Variation"), Texts.Of("Copies a request for another version of this picture; paste it into any AI"), () => CopyChange(false));
            Add(Texts.Of("Use in project"), Texts.Of("Copies the picture file into your project folder (chosen under Folders)"), UseInProject);
            Add(Texts.Of("Copy picture"), Texts.Of("Copies the picture itself"), CopyPicture);
            Add(Texts.Of("Copy path"), Texts.Of("Copies the file's path, for an AI in a console"), () => { if (Selected is Tile t) Copy($"\"{t.Picture.Path}\"", Texts.Of("Path copied.")); });
            Add(Texts.Of("Show in folder"), Texts.Of("Opens the folder in File Explorer"), () => { if (Selected is Tile t) Run(() => Process.Start("explorer.exe", $"/select,\"{t.Picture.Path}\"")); });

            var right = new DockPanel { Background = Brushes.Transparent };
            DockPanel.SetDock(_buttons, Dock.Bottom);
            DockPanel.SetDock(_info, Dock.Bottom);
            right.Children.Add(_buttons);
            right.Children.Add(_info);
            var middle = new Grid();
            middle.Children.Add(_empty);
            middle.Children.Add(_large);
            right.Children.Add(middle);

            var split = new GridSplitter { Width = 5, HorizontalAlignment = HorizontalAlignment.Stretch, Background = Brushes.Transparent };
            var main = new Grid();
            main.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(380), MinWidth = 190 });
            main.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            main.ColumnDefinitions.Add(new ColumnDefinition { MinWidth = 280 });
            Grid.SetColumn(split, 1);
            Grid.SetColumn(right, 2);
            main.Children.Add(_list);
            main.Children.Add(split);
            main.Children.Add(right);

            var root = new DockPanel();
            DockPanel.SetDock(top, Dock.Top);
            root.Children.Add(top);
            root.Children.Add(main);
            return root;
        }

        private Button Button(string text, string tip, Action act)
        {
            var b = new Button { Content = text, ToolTip = tip, Margin = new Thickness(6, 0, 0, 6), Padding = new Thickness(11, 6, 11, 6) };
            b.Click += (s, e) => act();
            return b;
        }

        private Tile Selected => _list.SelectedItem as Tile;

        private static Tile Over(RoutedEventArgs e)
        {
            var d = e.OriginalSource as DependencyObject;
            while (d != null && d is not Tile) d = d is Visual ? VisualTreeHelper.GetParent(d) : LogicalTreeHelper.GetParent(d);
            return d as Tile;
        }

        // ---- watching ----

        private void Watch()
        {
            _watcher?.Dispose();
            int mine = ++_generation; // events still on their way from the old watcher are dropped
            _tiles.Clear();
            _list.Items.Clear();
            string problem = null;
            try { Directory.CreateDirectory(_settings.Inbox); }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { problem = Texts.Of("Cannot make {0}: {1}", _settings.Inbox, ex.Message); }
            DateTime started = DateTime.UtcNow;
            var folders = new[] { new WatchedFolder { Path = _settings.Inbox, Subfolders = true } }.Concat(_settings.Folders);
            _watcher = new PictureWatcher(folders);
            _watcher.Found += p => Dispatcher.BeginInvoke(() => { if (mine == _generation) Put(p, p.WhenUtc >= started); });
            _watcher.Gone += p => Dispatcher.BeginInvoke(() => { if (mine == _generation) Forget(p); });
            _watcher.Start();
            _host.Status(problem ?? (_settings.Folders.Count == 0 ? Texts.Of("Watching {0}", _settings.Inbox)
                : Texts.Of("Watching {0} and {1} more", _settings.Inbox, _settings.Folders.Count)));
        }

        private void Put(Picture p, bool isNew)
        {
            // A new picture is shown at once, unless you are looking at an older one.
            bool follow = _list.SelectedIndex <= 0;
            bool replacedSelected = _tiles.TryGetValue(p.Path, out Tile old) && _list.SelectedItem == old;
            Forget(p.Path, keepSelection: true);
            var tile = new Tile { Picture = p, ToolTip = p.Path };
            tile.Name1.Text = Path.GetFileName(p.Path);
            int at = 0;
            while (at < _list.Items.Count && ((Tile)_list.Items[at]).Picture.WhenUtc > p.WhenUtc) at++;
            _list.Items.Insert(at, tile);
            _tiles[p.Path] = tile;
            while (_list.Items.Count > MostShown) Forget(((Tile)_list.Items[_list.Items.Count - 1]).Picture.Path);
            if (follow) { _list.SelectedIndex = 0; _list.ScrollIntoView(_list.Items[0]); }
            else if (replacedSelected) _list.SelectedItem = tile;
            if (isNew) _host.Status(Texts.Of("New picture: {0}", Path.GetFileName(p.Path)));
            _ = LoadThumb(tile);
        }

        private void Forget(string path, bool keepSelection = false)
        {
            if (!_tiles.Remove(path, out Tile t)) return;
            int at = _list.Items.IndexOf(t);
            bool was = _list.SelectedItem == t;
            _list.Items.Remove(t);
            if (was && !keepSelection && _list.Items.Count > 0) _list.SelectedIndex = Math.Min(at, _list.Items.Count - 1);
        }

        private static async Task LoadThumb(Tile tile)
        {
            BitmapSource b = await Decode(tile.Picture.Path, 300);
            tile.Thumb.Source = b;
            if (b == null) tile.Note.Visibility = Visibility.Visible;
        }

        /// <summary>Reads the picture off the window's thread and lets go of the file; null when Windows cannot show it.</summary>
        private static async Task<BitmapSource> Decode(string path, int width)
        {
            await Decoding.WaitAsync();
            try
            {
                return await Task.Run(() =>
                {
                    try
                    {
                        byte[] bytes;
                        using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                        {
                            bytes = new byte[f.Length];
                            f.ReadExactly(bytes);
                        }
                        int full = BitmapFrame.Create(new MemoryStream(bytes), BitmapCreateOptions.DelayCreation, BitmapCacheOption.None).PixelWidth;
                        var b = new BitmapImage();
                        b.BeginInit();
                        b.CacheOption = BitmapCacheOption.OnLoad;
                        if (full > width) b.DecodePixelWidth = width;
                        b.StreamSource = new MemoryStream(bytes);
                        b.EndInit();
                        b.Freeze();
                        return (BitmapSource)b;
                    }
                    catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is NotSupportedException
                        || ex is FormatException || ex is ArgumentException || ex is OverflowException || ex is InvalidOperationException
                        || ex is COMException || ex is OutOfMemoryException) { return null; }
                });
            }
            finally { Decoding.Release(); }
        }

        private async void ShowSelected()
        {
            int mine = ++_shown;
            Tile t = Selected;
            _buttons.IsEnabled = t != null;
            _large.Source = null;
            _info.Text = "";
            if (t == null)
            {
                _empty.Text = Texts.Of("No pictures yet.\n\nAsk any AI to save a picture in\n{0}\nand it shows up here. Pictures you download show up too.", _settings.Inbox);
                return;
            }
            _empty.Text = "";
            BitmapSource b = await Decode(t.Picture.Path, 2400);
            if (mine != _shown) return;
            _large.Source = b;
            if (b == null) _empty.Text = Texts.Of("Windows cannot show this picture. Try to open it in another program.");
            _info.Text = $"{Path.GetFileName(t.Picture.Path)}  ·  {t.Picture.WhenUtc.ToLocalTime():g}  ·  {Math.Max(1, t.Picture.Size / 1024):N0} KB";
            _info.ToolTip = t.Picture.Path;
        }

        // ---- the buttons ----

        private void CopyRequest()
        {
            if (Words(Texts.Of("Describe the picture first."))) Copy(PictureFiles.AskFor(_words.Text, _settings.Inbox), Texts.Of("Request copied. Paste it into any AI."));
        }

        private void CopyChange(bool edit)
        {
            if (!(Selected is Tile t)) return;
            if (edit && !Words(Texts.Of("Write what to change in the box first, then press Edit."))) return;
            Copy(edit ? PictureFiles.AskToEdit(t.Picture.Path, _words.Text, _settings.Inbox)
                      : PictureFiles.AskToVary(t.Picture.Path, _words.Text, _settings.Inbox), Texts.Of("Request copied. Paste it into any AI."));
        }

        private bool Words(string ifNone)
        {
            if (!string.IsNullOrWhiteSpace(_words.Text)) return true;
            _words.Focus();
            _host.Status(ifNone);
            return false;
        }

        private void Copy(string text, string said) => Run(() => { Clipboard.SetDataObject(text, true); _host.Status(said); });

        private void CopyPicture()
        {
            if (!(Selected is Tile t) || !(_large.Source is BitmapSource)) return;
            Run(() =>
            {
                var full = new BitmapImage();
                full.BeginInit();
                full.CacheOption = BitmapCacheOption.OnLoad;
                full.CreateOptions = BitmapCreateOptions.IgnoreImageCache;
                full.UriSource = new Uri(t.Picture.Path);
                full.EndInit();
                Clipboard.SetImage(full);
                _host.Status(Texts.Of("Picture copied."));
            });
        }

        private void UseInProject()
        {
            if (!(Selected is Tile t)) return;
            if ((string.IsNullOrEmpty(_settings.Project) || !Directory.Exists(_settings.Project)) && !PickProject()) return;
            Run(() =>
            {
                string to = PictureFiles.FreeName(_settings.Project, Path.GetFileName(t.Picture.Path), File.Exists);
                File.Copy(t.Picture.Path, to);
                _host.Status(Texts.Of("Copied to {0}", to));
            });
        }

        private bool PickProject()
        {
            var d = new OpenFolderDialog { Title = Texts.Of("Copy pictures to this project folder") };
            if (d.ShowDialog(Window.GetWindow(this)) != true) return false;
            _settings.Project = d.FolderName;
            Save();
            _host.Status(Texts.Of("Project folder: {0}", d.FolderName));
            return true;
        }

        private void OpenIt()
        {
            if (Selected is Tile t) Run(() => Process.Start(new ProcessStartInfo(t.Picture.Path) { UseShellExecute = true }));
        }

        private void Drag(MouseEventArgs e, Picture p)
        {
            if (e.LeftButton != MouseButtonState.Pressed) { _dragFrom = null; return; }
            if (_dragFrom is not Point from || p == null) return;
            Vector moved = e.GetPosition(this) - from;
            if (Math.Abs(moved.X) < SystemParameters.MinimumHorizontalDragDistance && Math.Abs(moved.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            _dragFrom = null;
            var data = new DataObject();
            data.SetFileDropList(new StringCollection { p.Path }); // dropped on a console this types the path
            DragDrop.DoDragDrop(this, data, DragDropEffects.Copy);
        }

        private void FoldersMenu(Button at)
        {
            var menu = new ContextMenu { PlacementTarget = at, Placement = PlacementMode.Bottom };
            MenuItem Item(string text, Action act)
            {
                // A TextBlock, so an underscore in a folder's name is not taken for a menu key.
                var i = new MenuItem { Header = new TextBlock { Text = text } };
                if (act != null) i.Click += (s, e) => act();
                return i;
            }
            menu.Items.Add(Item(Texts.Of("Open {0}", _settings.Inbox), () => Run(() => { Directory.CreateDirectory(_settings.Inbox); Process.Start("explorer.exe", $"\"{_settings.Inbox}\""); })));
            foreach (WatchedFolder f in _settings.Folders.ToList())
            {
                MenuItem sub = Item(f.OnlyAfterUtc != null ? Texts.Of("{0}  (new pictures only)", f.Path) : f.Subfolders ? Texts.Of("{0}  (with subfolders)", f.Path) : f.Path, null);
                sub.Items.Add(Item(Texts.Of("Stop watching"), () => { _settings.Folders.Remove(f); Save(); Watch(); }));
                menu.Items.Add(sub);
            }
            menu.Items.Add(new Separator());
            menu.Items.Add(Item(Texts.Of("Watch another folder..."), () =>
            {
                var d = new OpenFolderDialog { Title = Texts.Of("Watch this folder and its subfolders for pictures") };
                if (d.ShowDialog(Window.GetWindow(this)) != true) return;
                if (_settings.Folders.Any(x => string.Equals(x.Path, d.FolderName, StringComparison.OrdinalIgnoreCase))) return;
                _settings.Folders.Add(new WatchedFolder { Path = d.FolderName, Subfolders = true });
                Save();
                Watch();
            }));
            menu.Items.Add(Item(string.IsNullOrEmpty(_settings.Project) ? Texts.Of("Choose project folder...") : Texts.Of("Project folder: {0}...", _settings.Project), () => PickProject()));
            menu.IsOpen = true;
        }

        private void Save() => Run(() => _host.SaveSettings(_id, _settings));

        /// <summary>The clipboard or a file can be busy or gone; say so on the status line.</summary>
        private void Run(Action act)
        {
            try { act(); }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is ExternalException
                || ex is NotSupportedException || ex is InvalidOperationException) { _host.Status(Texts.Of("Something went wrong: {0}", ex.Message)); }
        }
    }
}
