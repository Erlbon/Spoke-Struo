// Spoke-Struo. Licensed under the Apache License 2.0.
namespace Struo.Core
{
    /// <summary>One part of Struo (the pictures panel; local models later). The shell shows each module as a tab and
    /// gives it the same host: settings of its own and the status line. Add one to the list in App.cs.</summary>
    public interface IStruoModule
    {
        /// <summary>Lower-case; the module's key in the settings file.</summary>
        string Id { get; }
        string Title { get; }
        /// <summary>Makes the module's view (a WPF element). Called once, on the window's thread.</summary>
        object CreateView(IStruoHost host);
    }

    public interface IStruoHost
    {
        T LoadSettings<T>(string moduleId) where T : class, new();
        void SaveSettings<T>(string moduleId, T settings) where T : class;
        void Status(string text);
    }
}
