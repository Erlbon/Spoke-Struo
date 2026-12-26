# The Antigravity CLI (`agy`) adapter (cards 3004A-3007A)

Files: `dispatcher/adapters/agy.ps1` (functions), `dispatcher/enqueue-agy.ps1`. Tests: `dispatcher/tests/adapter-tests.ps1`
(a stand-in plays `agy`; no quota is spent). Everything below was read from `agy` 1.5.30 on 13 Dec 2026, not only from the docs
(antigravity.google/docs/cli).

## Starting it

`agy --input-format stream-json --output-format stream-json [--model <slug>] [--mode accept-edits|auto|plan | --dangerously-skip-permissions]`

- **The prompt goes on standard input** as one JSON line, `{"event":"user","message":{"content":"<prompt>"}}`. `agy -p -` does
  not read standard input (it answers the text "-"), and `-p <prompt>` puts the prompt on the command line, where its length
  and quoting go wrong. A job file keeps the plain prompt in `action.stdin`; `runjob.ps1` wraps it (`ConvertTo-AgyInput`).
  Quotes, a line break and the letters ae, o-slash and a-ring came through unchanged.
- Closing standard input ends the session after the turn; the exit code is 0.
- `--mode` takes `accept-edits`, `auto` or `plan` (not `default`). `--dangerously-skip-permissions` wins over `--mode`.
- With no mode, on this PC, an edit in the work folder, a write outside it and a harmless shell command all ran unattended.
  Nothing destructive was tried, so what a refusal looks like in an unattended run is **not seen**.
- The program is found on the PATH, else in `%LOCALAPPDATA%\agy\bin\agy.exe`: a scheduled task that started before the install
  has the old PATH.

## Its answer

The last event of the output is `{"event":"result","result":{"conversation_id","status","response","duration_seconds","num_turns","usage"}}`.
`status` is `SUCCESS` or `ERROR` (an unknown model gives `ERROR` with an `error` text and exit 1). `Read-AgyResult` returns the same
shape as the Claude Code reader; the job's `result` holds `sessionId` (the conversation id), `folder`, `numTurns`, `durationMs`, `subtype`
(the status) and the answer file. `costUsd` is always empty: agy reports tokens, not money.

## Its quota

`agy usage --json` prints per model group (`Gemini Models`, `Claude and GPT models`) two buckets, `weekly` and `5h`, each with
`remaining_fraction` and an optional `reset_time` (UTC). `ConvertFrom-AgyUsage` turns what is left into what is used and writes one
file per group in the Claude quota file's format: `quota\agy-gemini.json` and `quota\agy-claude.json`. A job's `quotaLimit.source`
names one; a `claude-*` model uses `agy-claude`, anything else (and agy's own default model, assumed Gemini) `agy-gemini`.
The tick asks at most every 5 minutes, and only while an agy job waits or runs. The command does not work when agy is signed in
with a Gemini API key; then there is no file and a limited job is held as "unknown".

## Not checked

Through Task Scheduler (only through the scripts in a shell); a refused action in an unattended run; the exact `agy usage --json`
shape for an account without a weekly limit.
