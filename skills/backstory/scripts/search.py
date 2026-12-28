"""Find conversation evidence in local Claude Code and Codex JSONL."""
import argparse
from collections import deque
import json
import os
from pathlib import Path
import re
import sys


def message(raw):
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
            body = " ".join(f"Agent asked: {pair['question']} User answered: {pair['answer']}"
                            for pair in pairs)
        except (ValueError, KeyError, TypeError):
            return
        role = "Q&A"
    body = " ".join(body.split())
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


def search(terms, stream):
    unique = {}
    for line in stream:
        path, _, rest = line.partition(b"\0")
        number, _, raw = rest.partition(b":")
        msg = message(raw)
        if not msg:
            continue
        stamp, role, body = msg
        lower = body.lower()
        positions = [lower.find(t) for t in terms if t in lower]
        if not positions:
            continue
        score = len(positions) * 10 + 5 * (role in ("user", "Q&A"))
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
    if not number.isdigit() or path.suffix != ".jsonl" or not path.is_file() or not any(
            folder.resolve() in path.parents for folder in folders):
        raise SystemExit("Use a local session path:line from search results.")
    target = int(number)
    before = deque(maxlen=3)
    found = False
    after = 0
    with path.open("rb") as stream:
        for index, raw in enumerate(stream, 1):
            if index > target and not found:
                break
            if b'"role"' not in raw:
                continue
            msg = message(raw)
            if not msg:
                continue
            stamp, role, body = msg
            turn = f"{index} [{stamp} {role}] {body[:1200]}"
            if index < target:
                before.append(turn)
            elif index == target:
                found = True
                print(*before, turn, sep="\n")
            else:
                print(turn)
                after += 1
                if after == 3:
                    break

    if not found:
        raise SystemExit("No conversation message at this line.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("terms", nargs="*", help="literal words or quoted phrases")
    parser.add_argument("--around", metavar="PATH:LINE", help="show nearby messages")
    args = parser.parse_args()
    if args.around:
        return around(args.around, roots())
    terms = sorted({t.lower().strip() for t in args.terms if t.strip()})
    if not terms:
        parser.error("Supply nonempty search terms.")
    hits = search(terms, sys.stdin.buffer)
    for _, stamp, path, line, role, body in hits[:5]:
        print(f"{path}:{line} [{stamp} {role}] {body}")
    if not hits:
        print("No matching conversation messages.")


if __name__ == "__main__":
    main()
