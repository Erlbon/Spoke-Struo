// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using Struo.Core;

namespace Struo.Pictures
{
    public sealed class PicturesModule : IStruoModule
    {
        public string Id => "pictures";
        public string Title => Texts.Of("Pictures");
        public object CreateView(IStruoHost host) => new PicturesView(host, Id);
    }

    public sealed class PicturesSettings
    {
        /// <summary>The folder the AI is asked to save in.</summary>
        public string Inbox { get; set; }
        /// <summary>The other folders watched; null until Struo has run once.</summary>
        public List<WatchedFolder> Folders { get; set; }
        /// <summary>Where "Use in project" copies to.</summary>
        public string Project { get; set; }

        /// <summary>First run: the inbox in Pictures, and Downloads from now on. True when something was filled in.</summary>
        public bool FillIn()
        {
            bool changed = false;
            if (string.IsNullOrWhiteSpace(Inbox))
            {
                Inbox = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Struo");
                changed = true;
            }
            if (Folders == null)
            {
                Folders = new List<WatchedFolder> { new WatchedFolder
                {
                    Path = DownloadsFolder(),
                    OnlyAfterUtc = DateTime.UtcNow,
                } };
                changed = true;
            }
            return changed;
        }

        // Downloads has no Environment.SpecialFolder; it can be moved (OneDrive folder backup, another drive).
        private static string DownloadsFolder()
        {
            Guid downloads = new Guid("374DE290-123F-4565-9164-39C4925E467B");
            return SHGetKnownFolderPath(ref downloads, 0, IntPtr.Zero, out string path) == 0
                ? path
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
        }

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern int SHGetKnownFolderPath(ref Guid id, uint flags, IntPtr token, out string path);
    }
}
