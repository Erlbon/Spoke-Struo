// Spoke-Struo. Licensed under the Apache License 2.0.
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Text.RegularExpressions;
using Struo.Core;
using Xunit;

namespace Struo.Core.Tests
{
    public class TextsTests
    {
        private static readonly Regex Used = new Regex("Texts\\.Of\\(\\s*\"((?:[^\"\\\\]|\\\\.)*)\"");

        private static HashSet<string> UsedInTheCode([CallerFilePath] string here = "")
        {
            string src = Path.GetDirectoryName(Path.GetDirectoryName(here));
            return new[] { "Struo", "Struo.Pictures", "Struo.Terminal" }
                .SelectMany(p => Directory.GetFiles(Path.Combine(src, p), "*.cs"))
                .SelectMany(f => Used.Matches(File.ReadAllText(f)).Select(m => m.Groups[1].Value.Replace("\\n", "\n")))
                .ToHashSet();
        }

        [Fact]
        public void EveryTextInTheCodeHasNorwegianAndNoneIsLeftOver()
        {
            HashSet<string> used = UsedInTheCode();
            Assert.True(used.Count > 60, "only " + used.Count + " texts found in the code");
            Assert.Empty(used.Except(Texts.Norwegian.Keys));
            Assert.Empty(Texts.Norwegian.Keys.Except(used));
        }

        [Fact]
        public void NorwegianHasTheSamePlacesForValues()
        {
            static string Places(string s) => string.Join(" ", Regex.Matches(s, @"\{\d\}").Select(m => m.Value).Order());
            Assert.All(Texts.Norwegian, t => Assert.Equal(Places(t.Key), Places(t.Value)));
        }

        [Theory]
        [InlineData(null, null, "nb-NO", true)]
        [InlineData(null, null, "nn-NO", true)]
        [InlineData("", null, "en-US", false)]
        [InlineData(null, null, "sv-SE", false)]
        [InlineData(null, "", "nb-NO", false)]
        [InlineData(null, "nb_NO", "en-US", true)]
        [InlineData(null, "en_US", "nb-NO", false)]
        [InlineData("nb", "en_US", "en-US", true)]
        [InlineData("en", "nb_NO", "nb-NO", false)]
        public void FollowsRodaThenWindowsUnlessAnotherLanguageIsAskedFor(string asked, string roda, string windows, bool norwegian) =>
            Assert.Equal(norwegian, Texts.Choose(asked, roda, new CultureInfo(windows)));

        [Fact]
        public void PutsTheValuesIn()
        {
            Assert.Equal("Nytt bilde: a{0}.png", Texts.In(true, "New picture: {0}", "a{0}.png"));
            Assert.Equal("New picture: a.png", Texts.In(false, "New picture: {0}", "a.png"));
            Assert.Equal("Not in the list", Texts.In(true, "Not in the list"));
        }
    }
}
