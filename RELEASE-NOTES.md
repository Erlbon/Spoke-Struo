New in 0.1.4: fixes, most of them for jobs in the background. Update if you use those jobs.

- A job runs in the folder that you chose, also when its name has `[` or `]` in it. Before, a job for `Proj[1]` could run in `Proj1`.
- A job for an AI without a work folder gets an empty folder of its own.
- For a job that reads web pages, Struo looks up where a name leads, and refuses more addresses on your own network. It checks again after a page has opened. The [README](https://github.com/Erlbon/Spoke-Struo#web-pages-in-a-job) tells what Struo cannot stop, and why you must take care with web pages together with "approve everything".
- Long web pages are read to the end with the Hamam browser.
- The time limit also stops the helper programs that a job started. Fewer answers and jobs are lost, and a browser that hangs no longer holds up the other jobs.
- If you drag a picture to PowerShell, a command in the name of the picture does not run.

Struo shows the pictures that your AI tools make, and opens AI tools in terminals.

- **Pictures:** a new picture shows as soon as it is saved. Buttons copy a request for a new picture, a change or another version. You can copy a picture into your project.
- **Terminal:** open Claude Code, the Antigravity CLI (`agy`) or PowerShell, side by side or one above the other.
- **Jobs in the background:** give a job to Claude Code or `agy` in Roda's Code room. It does not start until you allow it. This part works only together with [Roda](https://github.com/Erlbon/Roda), and needs [PowerShell 7](https://aka.ms/powershell), version 7.5 or newer.
- **Norwegian and English:** the window follows the language of Windows.

> [!WARNING]
> Use the AI tools only in a folder that you have a copy of. They can change and delete files and run commands. Struo does not check what they do, and it cannot undo it.

## Start

1. Install the [.NET 10 Desktop Runtime](https://dotnet.microsoft.com/download/dotnet/10.0) (x64).
2. Download `Spoke-Struo-0.1.4-win-x64.zip`, and unpack it.
3. Double-click `Struo.exe`.

You install the AI tools and sign in to them yourself.

## Things to know

- This is an early version.
- If you close Struo, the programs in its terminals end. Struo asks first when a program is still running.
- Before each release, GitHub opens the window on Windows. The AI tools are not tested there.
- The files are not signed, so Windows can show a warning the first time. `SHA256SUMS` holds the checksum.
