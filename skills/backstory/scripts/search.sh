#!/usr/bin/env bash
set -eo pipefail
script="$(dirname "$0")/search.py"
if [[ ${1-} == --around || ${1-} == --help || $# == 0 ]]; then
    exec python3 "$script" "$@"
fi
opts=()
while [[ ${1-} == --user-only || ${1-} == --context ]]; do
    opts+=("$1")
    shift
done
if [[ ${1-} == -- ]]; then shift; fi
if [[ $# == 0 ]]; then echo "Supply search terms" >&2; exit 2; fi
roots=()
for dir in "$HOME/.codex/sessions" "$HOME/.codex/archived_sessions" "$HOME/.claude/projects"; do
    if [[ -d "$dir" ]]; then roots+=("$dir"); fi
done
if [[ ${#roots[@]} == 0 ]]; then echo "No session folders found." >&2; exit 2; fi
patterns=()
for term in "$@"; do
    if [[ -z "${term//[[:space:]]/}" ]]; then echo "Empty search term" >&2; exit 2; fi
    patterns+=(-e "$term")
done
{ rg --no-config --no-ignore --hidden --color=never -H -n -0 -i -F -g '*.jsonl' "${patterns[@]}" -- "${roots[@]}" || test "$?" = 1; } |
    python3 "$script" "${opts[@]}" -- "$@"
