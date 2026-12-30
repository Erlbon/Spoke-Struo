// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace Struo.Core
{
    /// <summary>The rules for which files are pictures, and the texts put on the clipboard for an AI.</summary>
    public static class PictureFiles
    {
        private static readonly HashSet<string> Kinds = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            { ".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp" };
        private static readonly HashSet<string> SkippedFolders = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
            { "node_modules", "bin", "obj", "__pycache__", "$RECYCLE.BIN" };

        public static bool IsPicture(string path) => Kinds.Contains(Path.GetExtension(path));

        /// <summary>Build output, packages and dot folders (.git, .vs) are not searched.</summary>
        public static bool IsSkipped(string folderName) => folderName.StartsWith('.') || SkippedFolders.Contains(folderName);

        /// <summary>True when a file under root lies in a folder that is not searched.</summary>
        public static bool InSkipped(string root, string path) =>
            (Path.GetDirectoryName(Path.GetRelativePath(root, path)) ?? "")
                .Split(Path.DirectorySeparatorChar, StringSplitOptions.RemoveEmptyEntries).Any(IsSkipped);

        /// <summary>A free path for a copy: "cat.png", then "cat (2).png" and up.</summary>
        public static string FreeName(string folder, string fileName, Func<string, bool> exists)
        {
            string path = Path.Combine(folder, fileName);
            for (int n = 2; exists(path); n++)
                path = Path.Combine(folder, $"{Path.GetFileNameWithoutExtension(fileName)} ({n}){Path.GetExtension(fileName)}");
            return path;
        }

        /// <summary>Files dropped on a terminal, as text to type: a path with a space or another special character in quotes,
        /// and a space after each, so that you can go on typing. PowerShell runs a $(command) in double quotes, so it gets single
        /// ones, and it reads a curly single quote as a straight one.</summary>
        public static string ForTerminal(IEnumerable<string> paths, bool powerShell) =>
            string.Concat(paths.Select(p => (p.All(c => char.IsLetterOrDigit(c) || "\\:._-".Contains(c)) ? p
                : powerShell ? "'" + Regex.Replace(p, "['\u2018-\u201B]", "$0$0") + "'" : $"\"{p}\"") + " "));

        // One line each: a line break pasted into a console can send the text before it is finished.
        public static string AskFor(string what, string inbox) =>
            $"Make a picture: {OneLine(what)}. Save it as a new PNG file in \"{inbox}\".";
        public static string AskToEdit(string picture, string change, string inbox) =>
            $"Edit the picture \"{picture}\": {OneLine(change)}. Leave that file as it is and save the result as a new PNG file in \"{inbox}\".";
        public static string AskToVary(string picture, string change, string inbox) =>
            $"Make a variation of the picture \"{picture}\"{(string.IsNullOrWhiteSpace(change) ? "" : ": " + OneLine(change))}. Leave that file as it is and save the result as a new PNG file in \"{inbox}\".";

        private static string OneLine(string s) =>
            string.Join(" ", s.Split((char[])null, StringSplitOptions.RemoveEmptyEntries)).TrimEnd('.');
    }
}
