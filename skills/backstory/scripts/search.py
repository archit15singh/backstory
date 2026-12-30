"""Search local Claude Code and Codex history or find supporting files."""
import argparse
from collections import deque
import json
import os
from pathlib import Path
import re
import sys


def message(raw, user_only=False):
    try:
        row = json.loads(raw)
    except (ValueError, UnicodeError):
        return
    if not isinstance(row, dict) or row.get("isMeta") or row.get("isSidechain"):
        return
    kind = row.get("type")
    if kind == "response_item":
        item = row.get("payload", {})
        if not isinstance(item, dict) or item.get("type") != "message":
            return
    elif kind in ("user", "assistant"):
        item = row.get("message", {})
    else:
        return
    if not isinstance(item, dict):
        return
    role = item.get("role")
    if role not in ("user", "assistant"):
        return
    if user_only and role != "user":
        return
    body = item.get("content", "")
    if isinstance(body, list):
        body = " ".join(part["text"] for part in body if isinstance(part, dict)
                        and part.get("type") in ("input_text", "output_text", "text")
                        and isinstance(part.get("text"), str))
    if not isinstance(body, str):
        return
    if role == "user" and body.startswith("<send_user_message_question_reply>"):
        payload = body.partition(">")[2].partition("</send_user_message_question_reply>")[0]
        try:
            pairs = json.loads(payload)
            body = " ".join(pair["answer"] if user_only else
                            f"Agent asked: {pair['question']} User answered: {pair['answer']}"
                            for pair in pairs)
        except (ValueError, KeyError, TypeError):
            return
        role = "answer" if user_only else "Q&A"
    body = " ".join(body.split())
    # Keep user-set goals and ordinary messages that quote these tags.
    if role == "user" and (
        (body.startswith("<hook_prompt ") and body.endswith("</hook_prompt>"))
        or (body.startswith("<skill>") and body.endswith("</skill>"))
        or (body.startswith('<codex_internal_context source="goal">')
            and body.endswith("</codex_internal_context>"))
    ):
        return
    if not body or body.startswith(("# AGENTS.md instructions", "<environment_context>",
                                    "<turn_aborted>", "<permissions instructions>")):
        return
    return str(row.get("timestamp") or ""), role, body


def roots():
    home = Path.home()
    codex = home / ".codex"
    claude = home / ".claude"
    return [p for p in (codex / "sessions", codex / "archived_sessions",
                        claude / "projects") if p.is_dir()]


def search(terms, stream, user_only=False):
    unique = {}
    for line in stream:
        path, _, rest = line.partition(b"\0")
        number, _, raw = rest.partition(b":")
        msg = message(raw, user_only)
        if not msg:
            continue
        stamp, role, body = msg
        lower = body.lower()
        positions = [lower.find(t) for t in terms if t in lower]
        if not positions:
            continue
        score = len(positions) * 10 + 5 * (role in ("user", "Q&A", "answer"))
        score += 2 * bool(re.search(r"\b(because|instead|decided|prefer|avoid|keep|chose|stick with)\b", lower))
        start = max(0, min(positions) - 150) if len(body) > 480 else 0
        excerpt = body[start:start + 480]
        hit = (score, stamp, os.fsdecode(path), int(number), role, excerpt)
        # Forks can replay earlier turns. Prefer the earliest copy at equal score.
        key = (role, excerpt)
        previous = unique.get(key)
        if previous is None or (-score, stamp, hit[2:4]) < (-previous[0], previous[1], previous[2:4]):
            unique[key] = hit
    return sorted(unique.values(), reverse=True)


def around(source, folders):
    path, _, number = source.rpartition(":")
    path = Path(path).resolve()
    if not number.isdigit() or not path.name.endswith((".jsonl", ".jsonl.zst")) or not path.is_file() or not any(
            folder.resolve() in path.parents for folder in folders):
        raise SystemExit("Use a local session path:line from search results.")
    for index, turn in window(path, {int(number)}, 1200).items():
        print(index, turn)


def open_log(path):
    if path.suffix == ".zst":
        try:
            from compression import zstd
        except ImportError:
            raise SystemExit("Compressed context requires Python 3.14+ with Zstandard support.")
        return zstd.open(path, "rb")
    return path.open("rb")


def window(path, targets, limit):
    """Collect overlapping three-turn windows in a single pass per file."""
    before = deque(maxlen=3)
    turns = {}
    remaining = 0
    last = max(targets)
    with open_log(path) as stream:
        for index, raw in enumerate(stream, 1):
            if index > last and not remaining:
                break
            if b'"role"' not in raw:
                continue
            msg = message(raw)
            if not msg:
                continue
            stamp, role, body = msg
            turn = f"[{stamp} {role}] {body[:limit]}"
            if index in targets:
                turns.update(before)
                turns[index] = turn
                remaining = 3
            elif remaining:
                turns[index] = turn
                remaining -= 1
            before.append((index, turn))
    if not targets.issubset(turns):
        raise SystemExit("No conversation message at this line.")
    return turns


def context(hits):
    groups = {}
    for _, _, path, line, _, _ in hits:
        groups.setdefault(path, set()).add(line)
    for path, lines in groups.items():
        print(f"Context for {path}")
        for index, turn in window(Path(path), lines, 240).items():
            if index not in lines:
                print(index, turn)


def local_files(stream):
    """Rank file leads without emitting file contents."""
    hits = {}
    for row in stream:
        path, sep, rest = row.partition(b"\0")
        number, _, match = rest.partition(b":")
        if sep and number.isdigit():
            _, found = hits.setdefault(os.fsdecode(path), (int(number), set()))
            found.add(match.rstrip().lower())
    for path in sorted(hits, key=lambda p: (-len(hits[p][1]), p.count(os.sep), p))[:5]:
        print(f"{path}:{hits[path][0]}")
    if not hits:
        print("No matching local files.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("terms", nargs="*", help="literal words or quoted phrases")
    parser.add_argument("--files", metavar="DIR", help="recursively find supporting files under DIR")
    parser.add_argument("--around", metavar="PATH:LINE", help="show nearby messages")
    parser.add_argument("--user-only", action="store_true", help="match user text and answers only")
    parser.add_argument("--context", action="store_true", help="include nearby turns from both speakers")
    args = parser.parse_args()
    if args.files is not None and (args.around or args.user_only or args.context):
        parser.error("--files is a separate search. Omit session flags.")
    if args.around:
        return around(args.around, roots())
    terms = sorted({t.lower().strip() for t in args.terms if t.strip()})
    if not terms:
        parser.error("Supply nonempty search terms.")
    if args.files is not None:
        return local_files(sys.stdin.buffer)
    hits = search(terms, sys.stdin.buffer, args.user_only)[:5]
    for _, stamp, path, line, role, body in hits:
        print(f"{path}:{line} [{stamp} {role}] {body}")
    if args.context:
        context(hits)
    if not hits:
        print("No matching conversation messages.")


if __name__ == "__main__":
    main()
