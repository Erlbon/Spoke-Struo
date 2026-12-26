# The Claude Code adapter (card 2753A)

Files: `dispatcher/adapters/claude-code.ps1` (functions), `dispatcher/adapters/claude-statusline.ps1` (the status-line
script), `dispatcher/enqueue-claude.ps1` and `dispatcher/allow-job.ps1`. Tests: `dispatcher/tests/adapter-tests.ps1`.
Measured with Windows PowerShell 5.1, Windows 11 x64, Claude Code 2.1.303. The scripts now run in PowerShell 7.

An adapter tells the dispatcher three things about one agent. Claude Code's are:

## 1. How to start it

`Get-ClaudeCodeCommand` builds `claude -p --output-format json` plus the options asked for (`--model`, `--max-turns`,
`--permission-mode`, `--allowedTools`, `--max-budget-usd`). **The prompt is not on the command line**: it is the job's
`action.stdin`, and `runjob.ps1` writes it to a file and feeds that to the process as standard input. A long prompt is
not cut by the command line's length limit, and quotes or letters like the Norwegian ones go through untouched (the test
checks this). A headless run cannot ask for permission, so what it may do is set by `-PermissionMode` and
`-AllowedTools`; anything else is refused.

`enqueue-claude.ps1 -Name <n> -Prompt <text> [-WorkDir <folder>] [-Model ...] [-After <time> | -FileExists <path> | -ProcessExited <pid>]`
queues the job. **It waits for Allow (card 2754B):** the job has `needsAllow = true`, and the dispatcher's tick skips it
until `allow-job.ps1 -Id <id>` has set `allowedAt` (the Code room's Allow button does the same). A real prompt costs
quota, so it never starts on its own. That also holds for a job whose file does not say `needsAllow`, when its agent or its
command is `claude` or `agy`. Plain script jobs start by themselves.

## 2. Where its answer is

`runjob.ps1` keeps the process's output in `logs\<id>.out.txt`. For an agent `claude-code`, `Read-ClaudeCodeResult`
reads it (the single JSON object `--output-format json` prints, or the `result` event in a list of events). The answer
text goes to `logs\<id>.result.txt`; the job's record in `done\` gets `result` with `isError`, `sessionId`, `folder`
(where it ran: Claude Code can continue the session only from there), `costUsd`, `numTurns`, `durationMs`, `subtype` and the result file's name. A run that prints no usable JSON, or reports an error,
is marked `failed` with a note.

## 3. Where its quota comes from

A Claude Code **status-line script** receives the plan limits on standard input, but only in an interactive terminal
`claude` session (measured 12 Dec 2026; not in print mode, not in a Code-tab session). `claude-statusline.ps1` is that
script: it converts the JSON (`ConvertFrom-ClaudeStatusLine`) and writes the quota file
`%USERPROFILE%\.spoke-struo\quota\claude-code-cli.json` (override the folder with `STRUO_HOME`), all at once, and prints
nothing. It never fails: a status line that breaks would show an error in every terminal.

To turn it on, add to the user settings (`~/.claude/settings.json`; nothing here changes them for you):

```json
"statusLine": { "type": "command", "command": "pwsh -NoProfile -ExecutionPolicy Bypass -File \"<this repo>/dispatcher/adapters/claude-statusline.ps1\"" }
```

An older setting that says `powershell` keeps working.

The file:

```json
{ "schema": 1, "source": "claude-code-cli", "label": "Claude Code CLI (Max)", "plan": "Max",
  "writtenAt": "2026-12-12T00:07:03+01:00", "planCheckedAt": "2026-12-12T00:07:03+01:00",
  "fiveHour": { "usedPercent": 45, "resetsAt": "2026-12-12T01:40:00+01:00" },
  "sevenDay": { "usedPercent": 27, "resetsAt": "2026-12-17T23:00:00+01:00" } }
```

`Get-ClaudeQuota` is what the Code room's strip reads. It never guesses:

| State | Meaning |
|---|---|
| `unknown` | No file yet (no terminal session has run the status line), or the file cannot be read |
| `ok` | The numbers, with `ageSeconds` for how old they are |
| a window with `resetPassed` | Its reset time has passed since the file was written: `usedPercent` is null, the old number says nothing about the new window |

The **label** ("Claude Code CLI (Max)") comes from the plan, which `Get-ClaudePlan` reads from `claude auth status --json`:
only its `subscriptionType` field, at most once a day. The e-mail address and the organisation in that output are never
read or kept. No plan found: the label is "Claude Code CLI".

No per-model weekly figure on this route. The Claude app can use another account, which is not covered here.

## Verified with a real run

On 12 Dec 2026 (Windows 11 x64, Claude Code 2.1.303, the terminal account): one job through
`enqueue-claude.ps1`, `allow-job.ps1` and a dispatcher tick, prompt "Reply with the single word ok.", `-Model haiku
-MaxTurns 1`. It ended in about 11 seconds with state `done`, exit code 0; `Read-ClaudeCodeResult` read the real output
(a single JSON object with `result`, `is_error`, `session_id`, `total_cost_usd`, `num_turns`, `duration_ms`, `subtype`),
and `logs\<id>.result.txt` held "ok". The list price shown for the run was about 0.006 US dollars. The run started from a
tick launched by hand, not from Task Scheduler. The run leaves a normal Claude Code session in the user's history for its
work folder (`--no-session-persistence` would avoid that; the adapter does not set it).

**From Task Scheduler (12 Dec 2026, 20:26 to 20:29):** `install.ps1` registered the task
`AgentDispatcherTest`; one job (`-Name schedtest`, Haiku, one turn, same prompt) was queued and waited for Allow through the
scheduler's first tick (heartbeat 20:27:32); after `allow-job.ps1` (20:27:42) the next tick started it (20:28:33), and it
ended at 20:28:42 with state `done`, exit 0, answer "ok", cost about 0.0055 US dollars. The scheduled `claude` found its
path and its login. The queue lived in the user-profile data folder (`%USERPROFILE%\.spoke-struo\dispatcher`). Not yet
seen: the same job through Roda's Jobs list (Allow pressed there), which needs a Roda build with the list.

## Not verified

- The status line feeding the file from a live terminal session. The same script's earlier version (a plain dump) was
  seen running in one on 12 Dec 2026; this version was tested only with made-up input.
- Sleep and reboot (a job across them), and a job that runs longer than the scheduler's 10-minute limit for one tick
  (the job's own process should outlive the tick, as measured on 11 Dec 2026, but a long `claude` run is untested).
