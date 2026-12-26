New in 0.1.3: a job in the background can read public web pages, if you allow it. It gets the text only, which costs less of your usage limit. If a page checks that you are a human, the job waits for you. The [README](https://github.com/Erlbon/Spoke-Struo#web-pages-in-a-job) tells which browser you need.

Struo shows the pictures that your AI tools make, and opens AI tools in terminals.

- **Pictures:** a new picture shows as soon as it is saved. Buttons copy a request for a new picture, a change or another version. You can copy a picture into your project.
- **Terminal:** open Claude Code, the Antigravity CLI (`agy`) or PowerShell, side by side or one above the other.
- **Jobs in the background:** give a job to Claude Code or `agy` in Roda's Code room. It does not start until you allow it. This part works only together with [Roda](https://github.com/Erlbon/Roda), and needs [PowerShell 7](https://aka.ms/powershell), version 7.5 or newer.
- **Norwegian and English:** the window follows the language of Windows.

> [!WARNING]
> Use the AI tools only in a folder that you have a copy of. They can change and delete files and run commands. Struo does not check what they do, and it cannot undo it.

## Start

1. Install the [.NET 10 Desktop Runtime](https://dotnet.microsoft.com/download/dotnet/10.0) (x64).
2. Download `Spoke-Struo-0.1.3-win-x64.zip`, and unpack it.
3. Double-click `Struo.exe`.

You install the AI tools and sign in to them yourself.

## Things to know

- This is an early version.
- If you close Struo, the programs in its terminals end. Struo asks first when a program is still running.
- Before each release, GitHub opens the window on Windows. The AI tools are not tested there.
- The files are not signed, so Windows can show a warning the first time. `SHA256SUMS` holds the checksum.
