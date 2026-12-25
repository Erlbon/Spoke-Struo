using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using Struo.Core;
using Xunit;

namespace Struo.Core.Tests
{
    public sealed class WatcherTests : IDisposable
    {
        private readonly string _dir = Directory.CreateTempSubdirectory("struo-test").FullName;
        private readonly List<Picture> _found = new List<Picture>();
        private readonly List<string> _gone = new List<string>();
        private PictureWatcher _w;

        public void Dispose() { _w?.Dispose(); Directory.Delete(_dir, true); }

        private void Start(bool sub = false, DateTime? after = null, string folder = null)
        {
            _w = new PictureWatcher(new[] { new WatchedFolder { Path = folder ?? _dir, Subfolders = sub, OnlyAfterUtc = after } });
            _w.Found += p => { lock (_found) _found.Add(p); };
            _w.Gone += p => { lock (_found) _gone.Add(p); };
            _w.Start();
        }
        private string Put(string name)
        {
            string p = Path.Combine(_dir, name);
            Directory.CreateDirectory(Path.GetDirectoryName(p));
            File.WriteAllBytes(p, new byte[] { 1, 2, 3 });
            return p;
        }
        private bool Has(string path) { lock (_found) return _found.Any(f => f.Path == path); }
        private static void Until(Func<bool> ok) => Assert.True(SpinWait.SpinUntil(ok, 8000));

        [Fact]
        public void FindsOldAndNewPicturesOnlyOnce()
        {
            string a = Put("old.png"); Start();
            Until(() => Has(a));
            string b = Put("new.jpg"); Put("notes.txt");
            Until(() => Has(b));
            Thread.Sleep(1000);
            Assert.Equal(2, _found.Count);
        }

        [Fact]
        public void WaitsUntilAPictureIsFullyWritten()
        {
            Start(); Thread.Sleep(500);
            string p = Path.Combine(_dir, "slow.png");
            using (var s = new FileStream(p, FileMode.Create, FileAccess.Write, FileShare.ReadWrite))
            {
                for (int i = 0; i < 4; i++) { s.WriteByte(1); s.Flush(true); Thread.Sleep(400); }
                Thread.Sleep(1000);
                Assert.False(Has(p));
            }
            Until(() => Has(p));
            Assert.Equal(4, _found.Single().Size);
        }

        [Fact]
        public void ABrowserDownloadIsFoundWhenItGetsItsName()
        {
            string part = Put("x.crdownload"); Start(); Thread.Sleep(500);
            string done = Path.Combine(_dir, "x.png");
            File.Move(part, done);
            Until(() => Has(done));
        }

        [Fact]
        public void OldPicturesInDownloadsAreLeftOut()
        {
            string old = Put("old.png");
            Start(after: DateTime.UtcNow.AddMinutes(1)); Thread.Sleep(1200);
            string b = Put("new.png");
            Until(() => Has(b));
            Assert.False(Has(old));
        }

        [Fact]
        public void AFolderMadeLaterIsPickedUp()
        {
            string later = Path.Combine(_dir, "later");
            Start(folder: later); Thread.Sleep(700);
            string p = Put(@"later\a.png");
            Until(() => Has(p));
        }

        [Fact]
        public void PackagesAndBuildFoldersAreSkipped()
        {
            string no = Put(@"node_modules\a.png"), yes = Put(@"art\a.png");
            Start(sub: true);
            Until(() => Has(yes));
            string no2 = Put(@".git\b.png"), yes2 = Put(@"art\b.png");
            Until(() => Has(yes2));
            Assert.False(Has(no) || Has(no2));
        }

        [Fact]
        public void DeletedPicturesAndFoldersGo()
        {
            string a = Put("a.png"), b = Put(@"sub\b.png");
            Start(sub: true);
            Until(() => Has(a) && Has(b));
            File.Delete(a); Directory.Delete(Path.Combine(_dir, "sub"), true);
            Until(() => { lock (_found) return _gone.Contains(a) && _gone.Contains(b); });
        }

        [Fact]
        public void AnOverwrittenPictureIsReportedAgain()
        {
            string a = Put("a.png"); Start();
            Until(() => Has(a));
            File.WriteAllBytes(a, new byte[50]);
            Until(() => { lock (_found) return _found.Any(f => f.Size == 50); });
        }
    }

    public class RulesTests
    {
        [Fact]
        public void ACopyNeverReplacesAFile() =>
            Assert.Equal(@"C:\p\cat (3).png", PictureFiles.FreeName(@"C:\p", "cat.png", p => p.EndsWith("cat.png") || p.EndsWith("(2).png")));

        [Fact]
        public void FeedbackOpensAPublicPageWithoutThePcsName()
        {
            string link = Feedback.Link();
            Assert.StartsWith("https://github.com/Erlbon/Spoke-Struo/issues/new?body=", link);
            string body = Uri.UnescapeDataString(link.Substring(link.IndexOf("?body=") + "?body=".Length));
            Assert.Contains($"Struo: {Feedback.Version}", body);
            Assert.DoesNotContain(Environment.MachineName, body, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain(Environment.UserName, body, StringComparison.OrdinalIgnoreCase);
        }

        [Fact]
        public void SmallWheelMovementsAddUp()
        {
            var w = new WheelSteps();
            Assert.Equal(3, w.Lines(120));
            Assert.Equal(-6, w.Lines(-240));
            Assert.Equal(new[] { 0, 1, 0, 1 }, new[] { w.Lines(20), w.Lines(20), w.Lines(30), w.Lines(10) });
            Assert.Equal(0, w.Lines(30));
            Assert.Equal(-1, w.Lines(-40)); // turning back does not first use up the rest
        }

        [Fact]
        public void DroppedFilesAreTypedWithQuotesWhereNeeded() =>
            Assert.Equal("C:\\p\\a-1.png \"C:\\my pictures\\b&c.png\" ", PictureFiles.ForTerminal(new[] { @"C:\p\a-1.png", @"C:\my pictures\b&c.png" }));

        [Fact]
        public void PromptsAreOneLine()
        {
            string t = PictureFiles.AskToEdit(@"C:\a b.png", "bluer\r\nsky.", @"C:\in");
            Assert.DoesNotContain('\n', t);
            Assert.Contains("bluer sky. Leave", t);
        }

        [Fact]
        public void ModulesKeepTheirSettingsApart()
        {
            string dir = Directory.CreateTempSubdirectory("struo-test").FullName;
            try
            {
                new SettingsStore(dir).Save("pictures", new WatchedFolder { Path = "a" });
                new SettingsStore(dir).Save("models", new WatchedFolder { Path = "b" });
                Assert.Equal("a", new SettingsStore(dir).Load<WatchedFolder>("pictures").Path);
                File.WriteAllText(Path.Combine(dir, "settings.json"), "{broken");
                Assert.Null(new SettingsStore(dir).Load<WatchedFolder>("pictures").Path);
            }
            finally { Directory.Delete(dir, true); }
        }
    }
}
