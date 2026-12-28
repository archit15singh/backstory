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
[[ "$hits" == "$log:2 "* && "$hits" != *hidden* && "$hits" != *b.jsonl* ]] || { echo "Assertion failed at line $LINENO" >&2; exit 1; }
[[ "$hits" == *"Revisit"* ]] || { echo "Assertion failed at line $LINENO" >&2; exit 1; }
[[ "$(search --around "$log:2")" == *"Consider"* ]] || { echo "Assertion failed at line $LINENO" >&2; exit 1; }
[[ "$(search --around "$HOME/.claude/projects/test app/c.jsonl:1")" == *"Later proposal"* ]] || { echo "Assertion failed at line $LINENO" >&2; exit 1; }
[[ "$(search '.*')" == "No matching conversation messages." ]] || { echo "Assertion failed at line $LINENO" >&2; exit 1; }
cp "$log" "$HOME/outside.jsonl"
if search --around "$HOME/outside.jsonl:1" 2>/dev/null; then exit 1; fi
cat >> "$log" <<'DATA'
{"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "<send_user_message_question_reply>\n[{\"question\": \"Publish the preview?\", \"answer\": \"Keep it private.\"}]\n</send_user_message_question_reply>"}]}}
DATA
reply=$(search preview)
[[ "$reply" == *"Q&A] Agent asked: Publish the preview? User answered: Keep it private."* ]] || { echo "Assertion failed at line $LINENO" >&2; exit 1; }
[[ "$(search --around "$log:6")" == *"User answered: Keep it private."* ]] || { echo "Assertion failed at line $LINENO" >&2; exit 1; }
users=$(search --user-only cache)
[[ "$users" == *"Revisit"* && "$users" != *"Consider"* ]] || exit 1
[[ "$(search --user-only preview)" == "No matching conversation messages." ]] || exit 1
[[ "$(search --user-only private)" == *"answer] Keep it private."* ]] || exit 1
batch=$(search --context --user-only cache private)
[[ "$batch" == *"Consider"* && "$batch" == *"Later proposal"* && "$batch" != *hidden* ]] || exit 1
[[ "$(grep -c 'Consider' <<< "$batch")" == 1 ]] || exit 1
[[ "$(search --user-only --context private cache)" == "$batch" ]] || exit 1
[[ "$(search --context absent)" == "No matching conversation messages." ]] || exit 1
if search --user-only >/dev/null 2>&1; then exit 1; fi
echo "Passed"
