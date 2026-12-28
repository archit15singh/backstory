# Backstory

**Ask why you made a decision, even if you never wrote it down.**

Backstory searches past Codex and Claude Code conversations on your machine. Your coding agent reads the relevant turns, reconstructs what you decided, and cites the evidence.

> Why did we keep the cache local?

An illustrative answer might look like this:

> You needed the app to work offline. A server cache came up again after launch, but I found no approval to switch.
>
> March 4 · Codex · `session-a.jsonl:42`
> May 12 · Claude Code · `session-b.jsonl:18`

If the conversation only records the choice, the agent should say the reason is unknown.

## Install

Requires Bash, Python 3.9+ and [ripgrep](https://github.com/BurntSushi/ripgrep). Searching `.jsonl.zst` sessions also requires `zstd`. Reading their context requires Python 3.14+ with Zstandard support. From this repository, copy the skill into the directory for your agent. Use a fresh destination.

```sh
# Codex
mkdir -p ~/.codex/skills
cp -R skills/backstory ~/.codex/skills/

# Claude Code
mkdir -p ~/.claude/skills
cp -R skills/backstory ~/.claude/skills/
```

Start a fresh session. Try `$backstory Why did we drop background sync?` in Codex or `/backstory Why did we drop background sync?` in Claude Code.

For proactive recall, optionally add this line to your personal agent instructions:

> For questions about my past choices, reasons or approvals, run Backstory’s bundled search and cite the original conversation. Skip routine edits and general explanations.

## How it works

1. The agent picks distinctive terms. Ripgrep searches local JSONL files under `~/.codex/sessions`, `~/.codex/archived_sessions`, and `~/.claude/projects`.
2. Python selects conversation text, collapses duplicate excerpts and returns five matches. More matching terms rank higher. User messages and decision language get extra weight.
3. The agent checks nearby turns and looks for later changes before answering. A suggestion from an assistant alone is insufficient evidence of your decision.
4. If the evidence is incomplete or implementation matters, the agent follows paths from the conversation, checks CLI locations and explores the local directory tree. Install `tree` for branch previews or use `ls`. No project registry is required.

Search is literal and spans projects. Use a project name or a distinctive phrase to narrow results. Missing logs, different wording and truncated excerpts can leave gaps.

### Supporting files

```sh
tree -ad -x -L 1 --noreport / "$HOME"
bash skills/backstory/scripts/search.sh --files "$PWD" "offline mode" cache
```

Use any relevant local directory in place of `$PWD`. The file search returns up to five paths with the first matching line number, separate from session results. It ranks by distinct terms in the first 20 matching lines per file, then favors shallower paths. It includes hidden files, honors ripgrep ignore rules and skips symlink traversal, other filesystems, files over 2 MiB, JSONL histories and common dependency, cache and credential paths. Choose another local root to search a separate volume. These filters cannot guarantee that files are safe to share.

## Privacy

The scripts read local files and print excerpts. They have no network calls, telemetry, database, or Git dependency. **Excerpts enter your agent's context.** If you use a hosted model, its provider can receive them. For fully offline use, run the search directly in a local terminal.

```sh
bash skills/backstory/scripts/search.sh "offline mode" cache
bash skills/backstory/scripts/search.sh --context "offline mode" cache
bash skills/backstory/scripts/search.sh --user-only --context "airplane mode" sync
bash skills/backstory/scripts/search.sh --around "/path/from/result.jsonl:42"
```

`--user-only` limits matches to user messages and answers to structured questions. If the first search misses, try a phrase from the original discussion. `--context` adds up to three turns on either side of each hit, including both speakers. Overlapping windows share lines. Nearby excerpts are capped at 240 characters each. Use `--around` for a longer view of one result.

Keep results private. They may contain sensitive text or local paths.

## Test

Run `bash test.sh` from the repository root. It uses synthetic conversations and local files in a temporary home directory.
