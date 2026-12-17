// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.IO.Enumeration;
using System.Linq;
using System.Threading;

namespace Struo.Core
{
    public sealed class WatchedFolder
    {
        public string Path { get; set; }
        public bool Subfolders { get; set; }
        /// <summary>Set for a folder full of other things (Downloads): pictures already there before this are left out.</summary>
        public DateTime? OnlyAfterUtc { get; set; }
    }

    public sealed record Picture(string Path, DateTime WhenUtc, long Size);

    /// <summary>
    /// Watches folders for pictures. A picture is reported once it is fully written: its size and time have stayed the
    /// same between two looks and no program is still writing it. A folder that does not exist yet, or goes away, is
    /// picked up when it is there. Events come on a background thread.
    /// </summary>
    public sealed class PictureWatcher : IDisposable
    {
        public const int MostPerFolder = 300;
        private static readonly TimeSpan GiveUp = TimeSpan.FromMinutes(5);

        private sealed class Pending { public long Size = -1; public DateTime Time; public DateTime Since = DateTime.UtcNow; }

        private sealed class Watch
        {
            public WatchedFolder Folder;
            public FileSystemWatcher Watcher;
            public DateTime NextTry;
        }

        private readonly List<Watch> _watches;
        private readonly ConcurrentDictionary<string, Pending> _pending = new ConcurrentDictionary<string, Pending>(StringComparer.OrdinalIgnoreCase);
        private readonly ConcurrentDictionary<string, Picture> _known = new ConcurrentDictionary<string, Picture>(StringComparer.OrdinalIgnoreCase);
        private readonly Timer _timer;
        private readonly object _tick = new object();
        private volatile bool _disposed;

        /// <summary>A new picture, or one whose contents changed.</summary>
        public event Action<Picture> Found;
        public event Action<string> Gone;

        public PictureWatcher(IEnumerable<WatchedFolder> folders)
        {
            _watches = folders.Select(f => new Watch { Folder = f }).ToList();
            _timer = new Timer(_ => Tick());
        }

        public void Start() => _timer.Change(0, Timeout.Infinite);

        private void Tick()
        {
            if (!Monitor.TryEnter(_tick)) return;
            try
            {
                if (_disposed) return;
                foreach (Watch w in _watches)
                {
                    if (w.Watcher != null && !Directory.Exists(w.Folder.Path)) Stop(w);
                    if (w.Watcher == null && DateTime.UtcNow >= w.NextTry) Open(w);
                }
                foreach (var p in _pending) Look(p.Key, p.Value);
                // Look every 300 ms only while a picture is still being written; otherwise wake rarely.
                _timer.Change(_pending.IsEmpty ? 2000 : 300, Timeout.Infinite);
            }
            finally { Monitor.Exit(_tick); }
        }

        private static void Stop(Watch w)
        {
            w.Watcher?.Dispose();
            w.Watcher = null;
            w.NextTry = DateTime.UtcNow.AddSeconds(2);
        }

        private void Open(Watch w)
        {
            try
            {
                if (!Directory.Exists(w.Folder.Path)) { w.NextTry = DateTime.UtcNow.AddSeconds(2); return; }
                var f = new FileSystemWatcher(w.Folder.Path)
                {
                    IncludeSubdirectories = w.Folder.Subfolders,
                    InternalBufferSize = 64 * 1024,
                    NotifyFilter = NotifyFilters.FileName | NotifyFilters.DirectoryName | NotifyFilters.LastWrite | NotifyFilters.Size,
                };
                f.Created += (s, e) => Seen(w, e.FullPath, true);
                f.Changed += (s, e) => Seen(w, e.FullPath, false);
                f.Renamed += (s, e) => { Lost(e.OldFullPath); Seen(w, e.FullPath, true); };
                f.Deleted += (s, e) => Lost(e.FullPath);
                // Too many changes at once, or the folder went away: open it again, which also reads it again.
                f.Error += (s, e) => { lock (_tick) { if (w.Watcher == f) Stop(w); } };
                f.EnableRaisingEvents = true;
                w.Watcher = f;
                foreach (string p in Scan(w.Folder, w.Folder.Path).OrderByDescending(When).Take(MostPerFolder))
                    _pending.TryAdd(p, new Pending());
                foreach (string p in _known.Keys.Where(p => Under(w.Folder.Path, p) && !File.Exists(p))) Lost(p);
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException || ex is ArgumentException) { Stop(w); }
        }

        private static IEnumerable<string> Scan(WatchedFolder folder, string start)
        {
            var options = new EnumerationOptions { RecurseSubdirectories = folder.Subfolders, IgnoreInaccessible = true, AttributesToSkip = FileAttributes.System | FileAttributes.ReparsePoint };
            return new FileSystemEnumerable<string>(start, (ref FileSystemEntry e) => e.ToFullPath(), options)
            {
                ShouldIncludePredicate = (ref FileSystemEntry e) => !e.IsDirectory && PictureFiles.IsPicture(e.FileName.ToString()),
                ShouldRecursePredicate = (ref FileSystemEntry e) => !PictureFiles.IsSkipped(e.FileName.ToString()),
            }.Where(p => folder.OnlyAfterUtc == null || When(p) >= folder.OnlyAfterUtc);
        }

        private static DateTime When(string path)
        {
            DateTime made = File.GetCreationTimeUtc(path), written = File.GetLastWriteTimeUtc(path);
            return made > written ? made : written;
        }

        private void Seen(Watch w, string path, bool isNew)
        {
            if (PictureFiles.InSkipped(w.Folder.Path, path)) return;
            if (PictureFiles.IsPicture(path)) { _pending.TryAdd(path, new Pending()); return; }
            // A folder moved in with pictures inside gives one event, for the folder itself.
            if (isNew && w.Folder.Subfolders && Directory.Exists(path) && !PictureFiles.IsSkipped(Path.GetFileName(path)))
            {
                try { foreach (string p in Scan(w.Folder, path).Take(MostPerFolder)) _pending.TryAdd(p, new Pending()); }
                catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { }
            }
        }

        private void Lost(string path)
        {
            _pending.TryRemove(path, out _);
            if (_known.TryRemove(path, out _)) { Gone?.Invoke(path); return; }
            if (PictureFiles.IsPicture(path)) return;
            foreach (string p in _known.Keys.Where(p => Under(path, p)))
                if (_known.TryRemove(p, out _)) Gone?.Invoke(p);
        }

        private static bool Under(string folder, string path) =>
            path.StartsWith(Path.TrimEndingDirectorySeparator(folder) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase);

        private void Look(string path, Pending p)
        {
            try
            {
                var info = new FileInfo(path);
                if (!info.Exists || DateTime.UtcNow - p.Since > GiveUp) { _pending.TryRemove(path, out _); return; }
                bool same = info.Length == p.Size && info.LastWriteTimeUtc == p.Time;
                p.Size = info.Length;
                p.Time = info.LastWriteTimeUtc;
                if (!same || info.Length == 0) return;
                using (new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read)) { } // fails while it is being written
                _pending.TryRemove(path, out _);
                var picture = new Picture(path, When(path), info.Length);
                if (_known.TryGetValue(path, out Picture old) && old == picture) return;
                _known[path] = picture;
                if (!_disposed) Found?.Invoke(picture);
            }
            catch (Exception ex) when (ex is IOException || ex is UnauthorizedAccessException) { } // next tick
        }

        public void Dispose()
        {
            lock (_tick)
            {
                _disposed = true;
                _timer.Dispose();
                foreach (Watch w in _watches) Stop(w);
            }
        }
    }
}
