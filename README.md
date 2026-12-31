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

The window is in Norwegian when Roda is in Norwegian. Without Roda, it follows Windows. In all other languages it is in English.

## Terminal

Open Claude Code, the Antigravity CLI (`agy`) or PowerShell in a terminal, side by side or one above the other. You must install Claude Code and `agy` yourself.

If you close a terminal or Struo, the programs in it end. Struo asks first when a program is still running.

## Jobs in the background

In Roda's Code room, you can give a job to Claude Code or `agy`. It can start at once, at a time, when a file appears, or when your usage limit resets.

You need [PowerShell 7](https://aka.ms/powershell), version 7.5 or newer. Windows does not come with it.

- Struo checks for jobs once a minute, while you are signed in. It runs two jobs at most at the same time.
- A job for an AI does not start until you allow it. Struo knows such a job by its program, `claude` or `agy`. A plain command that starts one of them by itself, such as `cmd /c claude`, does not wait.
- You can give a job a time limit under **Stop after** in Roda. If you leave that empty, Struo never stops the job.
- An AI job without a work folder runs in an empty folder of its own, in `%USERPROFILE%\.spoke-struo\work`. Files that the AI tool makes there stay until you delete them.
- Struo deletes finished jobs, with their answers and logs, after 30 days. Copy an answer if you want to keep it.

> [!WARNING]
> With "approve everything", `agy` does not ask before it changes files or runs commands. Use it only in a folder that you have a copy of.

### Web pages in a job

You can let a job read public web pages. The AI tool then gets the text of a page, not the whole page, so it uses less of your usage limit.

- Some pages check if you are a human. Struo does not try to pass such a check. It opens the page in a window, and the job waits for you. When you have finished the check, the job goes on.
- If nobody finishes the check in 25 minutes, the job goes on without the page. Struo then leaves that site alone for 10 minutes.
- Struo gives the AI tool text from public pages only, not from your own network. A public page can still send the browser to an address on your network. Struo then does not give that page to the AI tool, but the request is made.
- The text of a web page can hold instructions for the AI tool. Struo tells the tool not to follow them, but cannot make sure of it.

> [!WARNING]
> `agy` can read web pages only with "approve everything". A web page can then try to make it change files, run commands or send out what it has read. Use this only in a folder without private files, and that you have a copy of.

Struo uses a browser that you install yourself. It works without one too, but then many pages do not show their text.

| Browser | How to install it |
|---|---|
| [Hamam](https://github.com/ecfc2015/hamam-browser-dev-docs) | Download the portable zip, and unpack it into `%USERPROFILE%\.spoke-struo\browsers\hamam` |
| [agent-browser](https://github.com/vercel-labs/agent-browser) | Install [Node.js](https://nodejs.org), and then run `npm install -g agent-browser`. It uses the Edge browser in Windows |
| [Playwright CLI](https://github.com/microsoft/playwright-cli) | Install [Node.js](https://nodejs.org), and then run `npm install -g @playwright/cli`. It uses the Edge browser in Windows |

If more than one is there, Struo uses the first one in this table. The browser has a profile of its own, without your accounts.

## Privacy

Struo's window never goes online, and Struo holds no account or key. The AI tools that you start with it do go online, with your own account. A job that may read web pages opens the pages that the AI tool asks for.

Struo keeps its settings and jobs in `%USERPROFILE%\.spoke-struo`.

## For developers

See [docs/DEVELOPING.md](https://github.com/Erlbon/Spoke-Struo/blob/main/docs/DEVELOPING.md).

## Licence

Apache-2.0 (see `LICENSE`). Third-party parts: `THIRD-PARTY-NOTICES.md`.
