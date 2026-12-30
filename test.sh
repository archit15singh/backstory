#!/usr/bin/env bash
# Isolated synthetic histories and files only.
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
if command -v zstd >/dev/null && python3 -c "from compression import zstd" 2>/dev/null; then
    zstd -q --rm "$log"
    batch=$(search --user-only --context private)
    [[ "$batch" == "$log.zst:6 "* && "$batch" == *"Consider"* ]] || exit 1
    [[ "$(search --around "$log.zst:2")" == *"Keep the cache local"* ]] || exit 1
    [[ "$(search --user-only offline | wc -l)" -eq 1 ]] || exit 1
fi
# Files are separate leads, even when session roots are missing.
root="$HOME/odd place"
mkdir -p "$root/.tools/deep" "$root/.git" "$root/node_modules" "$root/.ssh"
printf 'intro\nCache local-first\ncache\n' > "$root/.tools/deep/SKILL.md"
printf 'cache\n' > "$root/worker.py"
printf 'cache\n' > "$root/my-cli"
for name in .git/log node_modules/code.js .ssh/config .env.local copied.jsonl; do
    echo 'cache local-first' > "$root/$name"
done
echo 'Revisit' > "$HOME/.claude/linked.md"
ln -s "$HOME/.claude" "$root/link"
echo 'ignored.md' > "$root/.ignore"
echo 'Revisit' > "$root/ignored.md"
[[ "$(search --user-only local-first)" == "No matching conversation messages." ]] || exit 1
files=$(search --files "$root" cache LOCAL-FIRST)
[[ "$files" == "$root/.tools/deep/SKILL.md:2"* && "$files" == *"$root/my-cli:1"* && "$files" == *"$root/worker.py:1"* ]] || exit 1
[[ $(wc -l <<< "$files") -eq 3 && "$files" != *local-first* ]] || exit 1
[[ "$(search --files "$root" Revisit)" == "No matching local files." ]] || exit 1
if search --files "$root" 2>/dev/null; then exit 1; fi
if search --files "$root/missing" cache 2>/dev/null; then exit 1; fi
for i in {1..8}; do echo 'cache' > "$root/file$i"; done
[[ $(search --files "$root" cache | wc -l) -eq 5 ]] || exit 1
[[ "$(HOME="$root" search --files "$root" local-first)" == "$root/.tools/deep/SKILL.md:2" ]] || exit 1
# Standalone injected instructions must not displace decisions or enter context.
cat > "$HOME/.codex/archived_sessions/noise.jsonl" <<'DATA'
{"type":"user","message":{"role":"user","content":"<hook_prompt hook_run_id=\"stop\">injected</hook_prompt>"}}
{"type":"user","message":{"role":"user","content":"<skill>injected</skill>"}}
{"type":"user","message":{"role":"user","content":"<codex_internal_context source=\"goal\">injected</codex_internal_context>"}}
{"type":"user","message":{"role":"user","content":"<codex_internal_context source=\"user_goal\">Keep previews local</codex_internal_context>"}}
{"type":"user","message":{"role":"user","content":"Explain the <skill> tag."}}
DATA
[[ "$(search injected)" == "No matching conversation messages." ]] || exit 1
clean=$(search --user-only --context previews)
[[ "$clean" == *"Keep previews local"* && "$clean" == *"Explain the <skill>"* && "$clean" != *injected* ]] || exit 1
echo "Passed"
