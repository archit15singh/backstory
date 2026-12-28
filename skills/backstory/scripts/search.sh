#!/usr/bin/env bash
set -eo pipefail
script="$(dirname "$0")/search.py"
if [[ ${1-} == --around || ${1-} == --help || $# == 0 ]]; then
    exec python3 "$script" "$@"
fi
files=""
if [[ $1 == --files ]]; then
    if [[ ! -d ${2-} ]]; then echo "Supply a search directory." >&2; exit 2; fi
    files=$2
    [[ $files == /* ]] || files="$PWD/$files"
    shift 2
fi
opts=()
while [[ ${1-} == --user-only || ${1-} == --context ]]; do
    opts+=("$1")
    shift
done
if [[ ${1-} == -- ]]; then shift; fi
if [[ $# == 0 ]]; then echo "Supply search terms" >&2; exit 2; fi
patterns=()
for term in "$@"; do
    if [[ -z "${term//[[:space:]]/}" ]]; then echo "Empty search term" >&2; exit 2; fi
    patterns+=(-e "$term")
done
if [[ -n $files ]]; then
    if [[ ${#opts[@]} != 0 ]]; then echo "Omit session flags with --files." >&2; exit 2; fi
    { rg --no-config --hidden --one-file-system --max-filesize 2M -H -n -0 -i -F -o -m 20 \
        -g '!{.git,node_modules,.venv,.cache,__pycache__,.ssh,.gnupg,.aws}' \
        -g '!{*.jsonl,*.jsonl.zst,.env*,*.pem,*.key,*credentials*,*secret*,*history}' \
        "${patterns[@]}" -- "$files" || test "$?" = 1; } |
        python3 "$script" --files "$files" -- "$@"
    exit
fi
roots=()
for dir in "$HOME/.codex/sessions" "$HOME/.codex/archived_sessions" "$HOME/.claude/projects"; do
    if [[ -d "$dir" ]]; then roots+=("$dir"); fi
done
if [[ ${#roots[@]} == 0 ]]; then echo "No session folders found." >&2; exit 2; fi
archives=()
if command -v zstd >/dev/null; then
    archives=(-z -g '*.jsonl.zst')
else
    echo "zstd unavailable. Skipping compressed session logs." >&2
fi
{ rg --no-config --no-ignore --hidden --color=never -H -n -0 -i -F -g '*.jsonl' "${archives[@]}" "${patterns[@]}" -- "${roots[@]}" || test "$?" = 1; } |
    python3 "$script" "${opts[@]}" -- "$@"
