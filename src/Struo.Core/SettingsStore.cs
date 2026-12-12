// Spoke-Struo. Licensed under the Apache License 2.0.
using System;
using System.IO;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Struo.Core
{
    /// <summary>settings.json in Struo's data folder: one section for each module.</summary>
    public sealed class SettingsStore
    {
        private static readonly JsonSerializerOptions Options = new JsonSerializerOptions { WriteIndented = true };
        private readonly string _file;

        public SettingsStore(string dataFolder) => _file = Path.Combine(dataFolder, "settings.json");

        /// <summary>The dispatcher's data folder rule (dispatcher\common.ps1): STRUO_HOME, or .spoke-struo in the user
        /// profile, not AppData, which a program the Claude app starts sees as a private copy.</summary>
        public static string DefaultFolder
        {
            get
            {
                string home = Environment.GetEnvironmentVariable("STRUO_HOME");
                return !string.IsNullOrWhiteSpace(home) ? home
                    : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".spoke-struo");
            }
        }

        public T Load<T>(string section) where T : class, new()
        {
            try { return Read()[section]?.Deserialize<T>() ?? new T(); }
            catch (JsonException) { return new T(); }
        }

        public void Save<T>(string section, T value) where T : class
        {
            JsonObject all = Read();
            all[section] = JsonSerializer.SerializeToNode(value);
            Directory.CreateDirectory(Path.GetDirectoryName(_file));
            string temp = _file + ".new";
            File.WriteAllText(temp, all.ToJsonString(Options));
            File.Move(temp, _file, true);
        }

        private JsonObject Read()
        {
            if (!File.Exists(_file)) return new JsonObject();
            try { return JsonNode.Parse(File.ReadAllText(_file)) as JsonObject ?? new JsonObject(); }
            catch (JsonException)
            {
                File.Copy(_file, _file + ".bad", true); // keep the unreadable file; the next save replaces the original
                return new JsonObject();
            }
        }
    }
}
