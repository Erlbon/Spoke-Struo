# Spoke-Struo

The Code room's engine for [Roda](https://github.com/Erlbon/Roda): the part that runs AI agents and other jobs in the
background. *Struo* is Latin for "I build, I arrange". Like every Roda Spoke, it has a repository and a licence of its
own: Apache 2.0.

**State (13 Dec 2026):** the dispatcher is a set of PowerShell scripts run by Task Scheduler (Erlend chose on 13 Dec to keep
it that way, not to replace it with a program). It has the **Claude Code adapter** (start a prompt job, read its answer,
read the quota from a status-line feed; [docs/ADAPTER-CLAUDE-CODE.md](docs/ADAPTER-CLAUDE-CODE.md)), the **Antigravity CLI
(`agy`) adapter** (prompt on standard input, answer from its event stream, quota from `agy usage --json`;
[docs/ADAPTER-AGY.md](docs/ADAPTER-AGY.md)), a time limit per job, a clean-up of old jobs, and it carries on past an
unreadable job file. Roda's Code room has the queue panel and the quota strip.
The design and what is decided is in [docs/DESIGN.md](docs/DESIGN.md).

## What it is for

- A **dispatcher**: its own process, started by Windows Task Scheduler while the user is logged on. It runs *jobs*. A job
  is a condition ("after 14:00", "when this file exists", "when that process has ended") plus a command line. Claude Code,
  `agy` or a plain script differ only in the command line. A job outlives the tick that started it.
- **Adapters**, one small file per agent: how to start it without a window, where its answer is, where its quota comes
  from. Claude Code and `agy` have one; other agents run as plain commands until an adapter is asked for.
- **The Code room in Roda** only shows the queue, the log and the results, and adds, allows or cancels jobs. Roda works
  without the dispatcher, and the dispatcher works without Roda.
- **A quota strip**: the 5-hour and weekly limits, with the age of the numbers. Never a guessed number: "unknown" when
  no source is known.

## The dispatcher (`dispatcher/`)

Windows PowerShell 5.1, a per-user scheduled task (no administrator rights), Windows 11 x64.

| File | What it does |
|---|---|
| `install.ps1` | Registers the task `Spoke-Struo dispatcher` (every minute, hidden); removes the earlier `AgentDispatcherTest` |
| `dispatcher.ps1` | One tick: starts due jobs, at most two at once; writes a heartbeat and a log line; moves an unreadable job file to `done\` as failed; deletes finished jobs older than 30 days |
| `runjob.ps1` | Runs one job and writes its result; stops it after its time limit (`timeLimitMinutes`; a Claude Code prompt gets 120 when it has none, a script none) |
| `enqueue.ps1` | Adds a job: `-After <time>`, `-FileExists <path>`, `-ProcessExited <pid>`, or none; `-TimeLimitMinutes` |
| `uninstall.ps1` | Removes the task |
| `statusline-dump.ps1` | A Claude Code status-line script: writes the JSON it receives, with the plan limits, to a file |
| `adapters/claude-code.ps1` | The Claude Code adapter's functions: command line, answer, quota |
| `adapters/claude-statusline.ps1` | The status-line script that feeds the quota file |
| `adapters/agy.ps1`, `enqueue-agy.ps1` | The Antigravity CLI adapter's functions, and queueing an `agy` prompt job (`-Mode`, `-ApproveEverything`, `-QuotaGroup`, the same quota limits and time limit) |
| `enqueue-claude.ps1`, `allow-job.ps1`, `cancel-job.ps1` | Queue a Claude Code prompt job (`-MaxFiveHourPercent`, `-MaxWeekPercent`, `-WaitForFiveHourReset` set a quota limit); allow it to start (it never starts without Allow); cancel a job that has not started |
| `common.ps1` | The data folder and the job file functions the scripts share |
| `quota-limit.ps1` | A job's quota limit: held until the 5-hour or weekly limit is met on a fresh reading, or the 5-hour window has reset |
| `tests/adapter-tests.ps1` | 110 checks of both adapters (with stand-ins for `claude` and `agy`), the Allow gate, Cancel, the quota limits, an unreadable job file, the time limit and the clean-up; no quota spent |

**Where the queue lives (since 12 Dec 2026):** `%USERPROFILE%\.spoke-struo\dispatcher\` (`STRUO_HOME` replaces
`%USERPROFILE%\.spoke-struo`) with `queue\`, `running\`, `done\`, `logs\`, `heartbeat.txt`, `dispatcher.log` and `dispatcher.lock`. It is no
longer next to the scripts, so Roda's Code room (its Jobs list: Allow, Cancel) and the dispatcher find the same folder wherever the
scripts are. Allow sets `allowedAt` in the job's file; Cancel moves a queued job to `done\` with state `cancelled`.
| `tests/` (the others) | Scripts for what was measured on 11 and 12 Dec 2026 (a job outliving its tick, parentage, the closed-app proof) |

What was measured with it is in Roda's `docs/code-room-dispatcher-handover.md`.

## The Pictures panel (`src/`)

A window that shows a picture as soon as any AI, or a browser, saves one: in `Pictures\Struo` (the folder Struo asks the
AI to save in) and in Downloads (new pictures only), plus any folder added under **Folders**. It holds no account or API
key and sends nothing to an AI: **Copy request**, **Edit** and **Variation** copy a one-line request to paste into any
AI, and a picture dragged onto a console types its path. **Use in project** copies the file into a chosen project folder.

- Build: `dotnet publish src\Struo -c Release -o publish`, then run `publish\Struo.exe` (.NET 10 Desktop Runtime)
- Test: `dotnet test src\Struo.Core.Tests`
- Settings: `settings.json` in the same data folder as the dispatcher (`STRUO_HOME`, else `%USERPROFILE%\.spoke-struo`)
- About and the icons follow Spoke-Sincere's template (its `docs/SPOKE-TEMPLATE.md`): a dark and a light icon that follow
  Windows' settings, drawn by `art/make-icon.py` and `art/make-light-icon.py` (`python art/make-icon.py src/Struo/Struo.ico`,
  then `python art/make-light-icon.py src/Struo/Struo.ico src/Struo/Struo-light.ico`)
- Roda's AI room places its window once `roda\struo.json` is copied to Roda's `AiClients` folder (not tried yet)

Struo is a shell of modules: Pictures is the first, and a later one (local models) implements `IStruoModule`
(`src\Struo.Core\Module.cs`) and is added to the list in `src\Struo\App.cs`. It gets its own section of the
settings file and the status line; with more than one module the window shows tabs.

## Not done yet

See [docs/DESIGN.md](docs/DESIGN.md), section "Not built".
