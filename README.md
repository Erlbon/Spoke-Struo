# Spoke-Struo

Struo shows the pictures that your AI tools make, as soon as they are saved. It also opens AI tools in terminals, and runs AI jobs in the background for [Roda](https://github.com/Erlbon/Roda).

*Struo* is Latin for "I build, I arrange".

## Download

1. Install the [.NET 10 Desktop Runtime](https://dotnet.microsoft.com/download/dotnet/10.0) (x64).
2. Download the zip from the [latest release](https://github.com/Erlbon/Spoke-Struo/releases/latest).
3. Unpack it, and double-click `Struo.exe`.

The files are not signed, so Windows can show a warning the first time.

The [jobs in the background](#jobs-in-the-background) work only together with Roda.

## Pictures

Struo watches these folders:

- `Pictures\Struo`. Ask your AI to save its pictures here.
- Your Downloads folder. Struo shows only new pictures from it.
- Any folder that you add under **Folders**.

| Button | What it does |
|---|---|
| **Copy request** | Copies a request for a new picture. Paste it into any AI |
| **Edit** | Copies a request to change the chosen picture |
| **Variation** | Copies a request for another version of the chosen picture |
| **Use in project** | Copies the picture into your project folder |
| **Copy picture** | Copies the picture itself |
| **Copy path** | Copies the path of the file |
| **Show in folder** | Opens the folder in File Explorer |

You can also drag a picture onto a terminal. This types its path. For a terminal in Struo, drag the picture over the **Terminal** tab first: the tab opens. Then drop the picture on the terminal.

The window is in Norwegian when Windows is in Norwegian. In all other languages it is in English.

## Terminal

Open Claude Code, the Antigravity CLI (`agy`) or PowerShell in a terminal, side by side or one above the other. You must install Claude Code and `agy` yourself.

If you close a terminal or Struo, the programs in it end. Struo asks first when a program is still running.

## Jobs in the background

In Roda's Code room, you can give a job to Claude Code or `agy`. It can start at once, at a time, when a file appears, or when your usage limit resets.

You need [PowerShell 7](https://aka.ms/powershell), version 7.5 or newer. Windows does not come with it.

- Struo checks for jobs once a minute, while you are signed in. It runs two jobs at most at the same time.
- A job for an AI does not start until you allow it.
- You can give a job a time limit. A Claude Code job without one stops after 120 minutes.
- Struo deletes finished jobs, with their answers and logs, after 30 days. Copy an answer if you want to keep it.

> [!WARNING]
> With "approve everything", `agy` does not ask before it changes files or runs commands. Use it only in a folder that you have a copy of.

## Privacy

Struo itself never goes online, and holds no account or key. The AI tools that you start with it do go online, with your own account.

Struo keeps its settings and jobs in `%USERPROFILE%\.spoke-struo`.

## For developers

See [docs/DEVELOPING.md](https://github.com/Erlbon/Spoke-Struo/blob/main/docs/DEVELOPING.md).

## Licence

Apache-2.0 (see `LICENSE`). Third-party parts: `THIRD-PARTY-NOTICES.md`.
