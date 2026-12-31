# Developing Spoke-Struo

Why it is made this way: [DESIGN.md](DESIGN.md). What was measured with each AI tool:
[ADAPTER-CLAUDE-CODE.md](ADAPTER-CLAUDE-CODE.md) and [ADAPTER-AGY.md](ADAPTER-AGY.md).

## The parts

| Folder | What it holds |
|---|---|
| `dispatcher` | The PowerShell scripts that run jobs in the background |
| `src/Struo` | The window, `Struo.exe` |
| `src/Struo.Core` | Settings, and the watcher that finds new pictures |
| `src/Struo.Pictures` | The Pictures tab |
| `src/Struo.Terminal` | The Terminal tab. The terminal itself is in Spoke-Quadrum |
| `roda/struo.json` | Tells Roda's AI room about Struo's window. Copy it to Roda's `AiClients` folder. This is not tried yet |

Each tab is a module (`IStruoModule` in `src/Struo.Core/Module.cs`). To add one, put it in the list in `src/Struo/App.cs`.
Each module has its own section in `settings.json`.

## Build

The terminal comes from [Spoke-Quadrum](https://github.com/Erlbon/Spoke-Quadrum). Quadrum, Compitum and Struo all use that one, so
fix it there. Put both repositories in the same folder, with these names:

```powershell
git clone https://github.com/Erlbon/Spoke-Quadrum.git
git clone https://github.com/Erlbon/Spoke-Struo.git
cd Spoke-Struo
dotnet build src/Struo/Struo.csproj
```

GitHub builds with a fixed commit of Spoke-Quadrum. After a change there, change its commit in `.github/workflows/release.yml`.

## The language

The code writes each text in English: `Texts.Of("New picture: {0}", name)`. `src/Struo.Core/Texts.cs` holds the Norwegian.
A test fails if a text has no Norwegian, or if a line there is not used.

The window follows the language of Roda, or without Roda the display language of Windows. The variable `STRUO_LANGUAGE` (`nb` or `en`) replaces it.

## The dispatcher

The dispatcher runs jobs. A job is a condition (a time, a file that appears, a process that ends, or none) and a command line.
Roda works without the dispatcher, and the dispatcher works without Roda.

It needs PowerShell 7.5 or newer on 64-bit Windows. It does not need administrator rights.

| File | What it does |
|---|---|
| `install.ps1` | Makes the scheduled task `Spoke-Struo dispatcher`, which runs every minute while the user is signed in |
| `uninstall.ps1` | Removes the task. It keeps the queue and the logs |
| `dispatcher.ps1` | Starts the jobs that are due, two at most at the same time. Moves a job file that it cannot read to `done\` as failed. **Deletes finished jobs, answers and logs that are older than 30 days** |
| `runjob.ps1` | Runs one job, stops it at its time limit, and writes its result |
| `enqueue.ps1` | Adds a job that is a plain command: `-After <time>`, `-FileExists <path>` or `-ProcessExited <pid>`, and `-TimeLimitMinutes` |
| `enqueue-claude.ps1` | Adds a Claude Code job. `-MaxFiveHourPercent`, `-MaxWeekPercent` and `-WaitForFiveHourReset` set a usage limit |
| `enqueue-agy.ps1` | Adds an `agy` job, with the same limits and `-Mode`, `-ApproveEverything` and `-QuotaGroup` |
| `allow-job.ps1` | Allows a job to start. A job for an AI (its `agent` or its program is Claude Code or `agy`) never starts without this. A plain command that starts one by itself, such as `cmd /c claude`, does not wait |
| `cancel-job.ps1` | Cancels a job that has not started |
| `quota-limit.ps1` | Holds a job until its usage limit is met. It needs a reading that is less than an hour old |
| `common.ps1` | The data folder and the job files, for all the scripts |
| `web.ps1` | Reads a web page as short text, for any AI tool: as a command, or as a tool server (MCP) with one tool. It stops at a check for robots and waits for you |
| `web-common.ps1` | Chooses the browser, gives a job the web tool, and ends a browser that has no work |
| `browsers/` | One file for each browser that `web.ps1` can use. The top of `web.ps1` says what a file must give |
| `statusline-dump.ps1` | Writes what Claude Code sends to its status line to a file |
| `adapters/` | For each AI tool: how to start it, and how to read its answer and its usage |

A Claude Code or `agy` job without `timeLimitMinutes` stops after 120 minutes. A plain command without it never stops. 0 means
never; Roda writes that when **Stop after** is empty.

If a usage figure has no known source, show "unknown". Never guess it.

### Where the queue is

`%USERPROFILE%\.spoke-struo\dispatcher\`. The variable `STRUO_HOME` replaces `%USERPROFILE%\.spoke-struo`.

| Name | What it holds |
|---|---|
| `queue\`, `running\`, `done\` | One JSON file for each job. Allow writes `allowedAt` in it. Cancel moves it to `done\` with the state `cancelled` |
| `logs\`, `dispatcher.log` | The logs |
| `heartbeat.txt` | When the dispatcher last ran |
| `dispatcher.lock` | Stops two dispatchers from running at the same time |

Roda's Code room reads and changes the same files, so do not change their form without a change in Roda.

## Build and test

You need the .NET 10 SDK, PowerShell 7.5 or newer, and Windows.

```powershell
dotnet publish src\Struo -c Release -o publish     # then run publish\Struo.exe
dotnet test src\Struo.Core.Tests
.\dispatcher\tests\adapter-tests.ps1               # the scripts, with stand-ins for claude and agy
.\tests\Start-Window.ps1 -Exe publish\Struo.exe -Pictures pictures   # opens the window in Norwegian and takes pictures
```

`dispatcher\tests\web-tests.ps1` tests the web tool with a stand-in browser. `browser-test.ps1` reads real pages through a real
browser; GitHub runs it for each browser when the web tool changes (`.github/workflows/browsers.yml`).

The scripts run in PowerShell 7. `install.ps1`, `uninstall.ps1`, `common.ps1`, the start of `dispatcher.ps1` and the status
line must also run in Windows PowerShell 5.1: Roda and older settings start them with it. Read every JSON file with
`ConvertFrom-JsonText` in `common.ps1`. PowerShell 7 by itself turns text into dates, and drops their time zone.

`dispatcher\tests\task-test.ps1` runs a job through the real scheduled task. It runs only on GitHub.

GitHub tests the scripts, builds, tests and opens the window on Windows for each pull request (`.github/workflows/release.yml`).

The other scripts in `dispatcher\tests` were made for measurements. They are not part of the tests.

## Release

`pack.ps1` makes the files of a release: a zip with the window and the background scripts. GitHub does this for each pull
request. It opens the packed window, and runs a job through the packed scripts. Roda's Spokes page puts the zip in
`<Roda folder>\Spokes\Struo`. To release a new version, in one pull request:

1. Change the version in `Directory.Build.props`.
2. Write the release notes in `RELEASE-NOTES.md`, and name the version there.

Merge the pull request when its checks pass. GitHub then publishes the release.

## Icons

The two icons are drawn by scripts:

```powershell
python art/make-icon.py src/Struo/Struo.ico
python art/make-light-icon.py src/Struo/Struo.ico src/Struo/Struo-light.ico
```
