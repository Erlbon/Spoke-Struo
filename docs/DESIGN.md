# Spoke-Struo: design and decisions

Decided on 11 and 12 Dec 2026 (Roda's `docs/ROADMAP.md`, section 3ah, cards 2750 to 2755; the measurements and
the background are in Roda's `docs/code-room-dispatcher-handover.md`). Platform of everything measured until 13 Dec 2026:
Windows 11 x64, Windows PowerShell 5.1, Claude Code 2.1.303. Since 24 Dec 2026 the scripts run in PowerShell 7.

## Decisions

| Card | Decision |
|---|---|
| 2750A | The dispatcher's code lives here, in Spoke-Struo: one repo for the Code room's engine, the dispatcher its first part. |
| 2751A | The quota numbers come from what a program outside the Claude app can read, measured first. Answer (12 Dec, about 00:10): the strip shows the account the terminal `claude` command uses, labelled "Claude Code CLI" with its plan, filled from a status-line file, with the file's age shown. The Claude app's own account can be added later. |
| 2752B | A job may carry a quota limit ("do not start while the 5-hour limit is above 80%", or "wait for the reset"). A job without a limit starts as today. |
| 2753A | Claude Code gets the first adapter. Other agents run as plain commands until they are installed and an adapter is asked for. |
| 2754B | A real agent prompt job waits in the queue until the user presses Allow in the Code room. Scripts (a build check, a VM test) start on their own. |
| 2755A | The scheduled task runs only while the user is logged on: no stored password, nothing runs at the sign-in screen. |
| 2982B | Each job carries its own time limit (Roda's New job form: "Stop after", default 120 minutes; empty = never). A Claude Code job with none is stopped after 120 minutes, a script job is never stopped. |
| 2983A | The dispatcher deletes finished jobs, their answers and logs after 30 days, and cuts `dispatcher.log` to its last 30 days. |
| 2984C | A lost or failed job gets a "Run again" button in Roda's Jobs list; an agent prompt waits for Allow again. |
| 2985A | The task is named "Spoke-Struo dispatcher" (was AgentDispatcherTest); `install.ps1` replaces the old one. |
| 2986C | Roda's Jobs list has a "Start it" button (runs `install.ps1`, after a question) and, when it runs, a "Remove" button (`uninstall.ps1`). |
| (26 Dec) | AI jobs may read web pages with Struo's own web tool, on the user's choice for each job (`allowWeb`). The browser behind it can be changed: Hamam, agent-browser or Playwright CLI, one small file for each. Struo does not build a browser. |
| (26 Dec) | A job that meets a check for robots waits for the user (`waitingFor` in its file while it runs), in the words that Roda uses for AI sessions. The tool does not answer until the check is finished, so the AI tool keeps its conversation and spends nothing while it waits. |
| (24 Dec) | PowerShell 7 is a requirement, as a separate download. The scripts need 7.5 or newer: the first version that can read a date in a JSON file without losing its time zone. |
| (13 Dec) | Gemini CLI is not used (largely deprecated). The second tool is the Antigravity CLI, `agy`. |
| 3004A | The Tool row of Roda's New job form is a drop-down (Claude Code CLI, Antigravity CLI (agy)); the Jobs list names the tool on each job; `enqueue-agy.ps1` queues one from the command line. |
| 3005C | An agy job has a Mode (`auto`, `accept-edits`, `plan`) and an "approve everything" tick box (`--dangerously-skip-permissions`), marked dangerous. An unattended mode without approve-everything is not unattended; decided 13 Dec 2026: Roda's form ticks it by default (ticked, it replaces the mode). `enqueue-agy.ps1` keeps it a switch, off unless given. |
| 3006A | agy's quota is read with `agy usage --json` while an agy job waits or runs (at most every 5 minutes), written as `quota\agy-gemini.json` and `quota\agy-claude.json`, shown in the strip, and usable in a job's quota limit. |
| 3007A | Built against the real program: `agy` 1.5.30, signed in; the shapes in `adapters/agy.ps1` were read from real runs. |

## Rules that follow

- **Agent-neutral jobs.** A job is a condition plus a command line; an adapter only helps with the start, the answer and
  the quota.
- **Its own process.** The dispatcher is not inside Roda (a shell can be restarted or killed). Task Scheduler starts it.
- **Storage in the normal user profile**, not under the Claude app's private AppData copy (a process the app starts
  writes to a private copy of `%LOCALAPPDATA%`). Nothing private goes into this public repository.
- **Guard rails.** At most two jobs at once, a clock-timed log line before each job starts, no network shares.
- **No guessed numbers.** A quota with no known source shows "unknown"; one from a file shows its age.

## What the quota measurement found (12 Dec 2026)

- `claude` has no usage command. The Claude app's `plan-usage-history.json` is sampled rarely and has no reset times.
- A Claude Code **status-line script** receives `rate_limits.five_hour` and `rate_limits.seven_day`, each with
  `used_percentage` and `resets_at` (Unix seconds); no per-model weekly figure. It runs only in an interactive terminal
  `claude` session: not in print mode (`claude -p`), and not in a Code-tab session. So the numbers are fresh only while
  such a session runs, and the strip must show their age.
- The terminal `claude` and the Claude app can be signed in to different accounts, with different numbers.
- Reading usage with the OAuth token from the credentials file is not documented and handles a credential: not done.

## The web tool (26 Dec 2026)

Compared on GitHub's Windows PCs, on four pages that both could open (characters / 4 as tokens): reading the text costs about the
same with Hamam 1.1.2 (7,000) and Playwright CLI 0.1.27 (6,500). The whole page structure costs about five times as much (33,000).
Neither passes the check of loc.gov, and a second try there can lead to a block of an hour. So the savings and the stops are in
`web.ps1`, not in the browser.

All three were run through `web.ps1` on GitHub's Windows PCs on the same pages. Each reads them, stops at the check and shows a
page in a window. Hamam is the fastest when it is running; agent-browser 0.45.1 starts the fastest. Lightpanda has no Windows
version, Obscura has no window to show, and ego lite shares the user's signed-in accounts by default.

- **Claude Code** gets the tool with `--mcp-config` and `--allowedTools mcp__struo__web` for that run only. Nothing is written to the
  user's settings.
- **`agy`** has no option to add a tool for one run. Its prompt tells it the command, which it can run only with "approve everything".
- Not tested: a real Claude Code or `agy` job that uses the web tool. Claude Code's own `claude mcp list` connects to the server.
- `web.ps1` looks up where a name leads, and refuses a page when any of its addresses is not public. It checks the address again
  after each read. A plain request checks each redirect before it follows it. The browsers follow redirects by themselves, so their
  request to an address at home is made, and only the answer is refused. The browser also looks the name up again by itself, so a
  site that changes its address between the two can still get through.
- A waiting job keeps one of the two places, and its time limit goes on.

## Not built

- A dispatcher that is a program (not PowerShell every minute): decided on 13 Dec 2026: keep the PowerShell scripts and finish them (cards 2982B, 2983A, 2985A below). Built 13 Dec 2026: a per-job time limit, deletion of finished jobs and logs after 30 days, an unreadable job file is moved to `done\` as failed instead of stopping the queue, the task is named `Spoke-Struo dispatcher`. Rerun and Start/Remove buttons (2984C, 2986C) are Roda's.
- Built 12 Dec 2026, run once with a real prompt (a Haiku "ok", see the adapter note): the Claude Code adapter (2753A), including the status-line file the
  quota strip reads, and the Allow gate in the dispatcher (the start of 2754B). See [ADAPTER-CLAUDE-CODE.md](ADAPTER-CLAUDE-CODE.md).
- Built 12 Dec 2026: the data folder moved to `%USERPROFILE%\.spoke-struo\dispatcher` and `cancel-job.ps1` (for the queue panel, 2754B). The panel itself, in Roda's Code room, is Roda's.
- Built 12 Dec 2026: quota limits on jobs (2752B), `dispatcher/quota-limit.ps1`. A job may carry `quotaLimit`
  (`fiveHourMaxPercent`, `weekMaxPercent`, or `waitForFiveHourReset`); `enqueue-claude.ps1 -MaxFiveHourPercent 80`,
  `-MaxWeekPercent 90`, `-WaitForFiveHourReset`. A limited job starts only on a fresh quota reading (not older than an
  hour, and the window not reset since it was written); no file, an old file or a reset window means the quota is
  unknown and the job is **held**, with the reason in its file (`quotaHold`) for the Jobs list. "Above 80%" means more
  than 80, so exactly 80 may start. A "wait for the reset" job keeps the reset time from the first fresh reading
  (`quotaResetAt`) and starts when it comes, needing no reading then. A job without a limit starts as before. The
  heartbeat's quota line is now the real numbers and their age. Only a terminal Claude Code session feeds the quota
  file, so a limited job waits until the status line has run (see the adapter note).
- Tested 12 Dec 2026, 20:26 to 20:29: a real Claude Code job through Task Scheduler (queued, held for Allow, allowed, started by the tick, answer "ok"); see [ADAPTER-CLAUDE-CODE.md](ADAPTER-CLAUDE-CODE.md).
- Tested 24 Dec 2026 on GitHub's Windows PC, for each pull request: a script job through the real scheduled task, in PowerShell 7,
  with the task made by `install.ps1` in Windows PowerShell 5.1 as Roda does.
- Not tested: the status line feeding the new quota file from a live terminal, the closed-app proof, sleep and reboot, `agy`
  through Task Scheduler, a real Claude Code job since the move to PowerShell 7.
- Not built: waking a running session when a job ends.
