// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.Globalization;
using System.Linq;
using System.Reflection;

namespace Struo.Core
{
    /// <summary>Feedback goes to the project's public issues. Struo only opens the page: the user reads it and sends it.</summary>
    public static class Feedback
    {
        public const string Project = "https://github.com/Erlbon/Spoke-Struo";
        public const string Erlbon = "https://erlbon.github.io/";
        public const string Roda = "https://github.com/Erlbon/Roda";

        public static string Version => typeof(Feedback).Assembly.GetName().Version is Version v ? v.ToString(v.Revision > 0 ? 4 : 3) : "";

        /// <summary>The day this program was built, such as "13 Dec 2026".</summary>
        public static string BuildDate => DateTime.TryParseExact(
            typeof(Feedback).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>().FirstOrDefault(a => a.Key == "BuildDate")?.Value,
            "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out DateTime d) ? d.ToString("d MMM yyyy", CultureInfo.InvariantCulture) : "";

        /// <summary>The issue page, with Struo's version and Windows' build. Never the PC's name or any address: the page is public.</summary>
        public static string Link() =>
            $"{Project}/issues/new?body=" + Uri.EscapeDataString(
                "**What happened, or what would you like?**\n\n\n\n---\nAbout this PC (take out anything you do not want to share; this page is public):\n\n"
                + $"- Struo: {Version}{(BuildDate.Length > 0 ? ", built " + BuildDate : "")}\n"
                + $"- Windows: build {Environment.OSVersion.Version.Build}\n");
    }
}
