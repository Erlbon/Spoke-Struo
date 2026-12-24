// Spoke-Struo. Licensed under the Apache License 2.0.
using Struo.Core;

namespace Struo.Terminal;

public sealed class TerminalSettings
{
    public string WorkingDirectory { get; set; } = string.Empty;
    public double FontSize { get; set; } = 13.5;
}

public sealed class TerminalModule : IStruoModule
{
    public string Id => "terminal";
    public string Title => Texts.Of("Terminal");

    public object CreateView(IStruoHost host) => new TerminalWorkspaceView(host);
}
