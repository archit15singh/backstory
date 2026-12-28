#!/usr/bin/env bash
# Isolated synthetic histories only.
set -euo pipefail
HOME="$(mktemp -d)"
export HOME
trap 'rm -rf "$HOME"' EXIT
cd "$(dirname "$0")"
search() { bash skills/backstory/scripts/search.sh "$@"; }
mkdir -p "$HOME/.codex/archived_sessions" "$HOME/.claude/projects/test app"
log="$HOME/.codex/archived_sessions/a.jsonl"
cat > "$log" <<'DATA'
{"type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Consider a server cache."}]}}
{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Keep the cache local because we need offline access."}]}}
{"type":"response_item","payload":{"type":"function_call_output","output":"cache hidden"}}
{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"# AGENTS.md instructions cache hidden"}]}}
{"type":"broken"
DATA
cp "$log" "$HOME/.codex/archived_sessions/b.jsonl"
cat > "$HOME/.claude/projects/test app/c.jsonl" <<'DATA'
{"type":"user","message":{"role":"user","content":"Revisit the cache after launch."}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"cache hidden"}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Later proposal."}]}}
DATA
hits=$(search CACHE offline)
[[ "$hits" == "$log:2 "* && "$hits" != *hidden* && "$hits" != *b.jsonl* ]]
[[ "$hits" == *"Revisit"* ]]
[[ "$(search --around "$log:2")" == *"Consider"* ]]
[[ "$(search --around "$HOME/.claude/projects/test app/c.jsonl:1")" == *"Later proposal"* ]]
[[ "$(search '.*')" == "No matching conversation messages." ]]
cp "$log" "$HOME/outside.jsonl"
if search --around "$HOME/outside.jsonl:1" 2>/dev/null; then exit 1; fi
echo "Passed"
