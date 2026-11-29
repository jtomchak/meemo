#!/usr/bin/env python3
"""Generate Sources/MeemoCore/resources/emoji.json from official Unicode data.

Inputs (in ./data):
  - emoji-test.txt  : https://unicode.org/Public/emoji/latest/emoji-test.txt
  - cldr-en.json    : CLDR en annotations (names + keywords)

Output: a compact dataset with group ordering and true skin-tone variant
codepoints (Rocket computed variants in SQL at query time; we precompute them
from the standard, which is both simpler and correct).
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
OUT = ROOT / "Sources" / "MeemoCore" / "resources" / "emoji.json"

SKIN_TONES = ["1F3FB", "1F3FC", "1F3FD", "1F3FE", "1F3FF"]  # light -> dark
SKIN_SET = set(SKIN_TONES)

ENTRY_RE = re.compile(r"^([0-9A-F ]+?)\s*;\s*([\w-]+)\s*#\s*(\S+)\s+(.*)$")
VERSION_RE = re.compile(r"^E(\d+\.\d+)\s+(.*)$")


def main() -> None:
    cldr = json.loads((DATA / "cldr-en.json").read_text(encoding="utf-8"))
    annotations = cldr["annotations"]["annotations"]

    groups: list[str] = []
    group_index: dict[str, int] = {}
    current_group: str | None = None
    pending_group: str | None = None
    by_codes: dict[str, dict] = {}
    entries: list[dict] = []

    def group_id() -> int:
        """Register the current group on first kept entry (skips e.g. 'Component')."""
        nonlocal pending_group
        assert current_group is not None
        if pending_group is not None:
            group_index[pending_group] = len(groups)
            groups.append(pending_group)
            pending_group = None
        return group_index[current_group]

    for line in (DATA / "emoji-test.txt").read_text(encoding="utf-8").splitlines():
        if line.startswith("# group:"):
            name = line.split(":", 1)[1].strip()
            current_group = name
            pending_group = name
            continue
        if line.startswith("#") or not line.strip():
            continue
        m = ENTRY_RE.match(line)
        if not m:
            continue
        codes, status, emoji_char, rest = m.groups()
        if status != "fully-qualified":
            continue  # skip unqualified/minimally-qualified/component rows

        vm = VERSION_RE.match(rest)
        version = vm.group(1) if vm else None
        test_name = (vm.group(2) if vm else rest).strip()

        ann = annotations.get(emoji_char)
        name = (ann["tts"][0] if ann and ann.get("tts") else test_name)
        keywords = list(ann["default"]) if ann and ann.get("default") else []
        short = re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")

        rec = {
            "c": emoji_char,
            "n": name,
            "s": short,
            "k": keywords,
            "g": group_id(),
            "o": len(entries),
            "v": version,
            "t": [],
        }
        entries.append(rec)
        by_codes[codes] = rec

    # Map skin-tone bases to their real variant codepoints.
    with (DATA / "emoji-test.txt").open(encoding="utf-8") as fh:
        for line in fh:
            m = ENTRY_RE.match(line)
            if not m:
                continue
            codes, status, emoji_char, _ = m.groups()
            if status != "fully-qualified":
                continue
            code_list = codes.split()
            if not (SKIN_SET & set(code_list)):
                continue
            base_codes = [c for c in code_list if c not in SKIN_SET]
            base = by_codes.get(" ".join(base_codes))
            if base is None:
                continue
            tone_rank = min(SKIN_TONES.index(c) for c in code_list if c in SKIN_SET)
            base["t"].append((tone_rank, emoji_char))

    for rec in entries:
        if rec["t"]:
            rec["t"] = [emoji for _, emoji in sorted(rec["t"])]
        else:
            rec["t"] = None

    OUT.parent.mkdir(parents=True, exist_ok=True)
    dataset = {"groups": groups, "emoji": entries}
    OUT.write_text(json.dumps(dataset, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    tone_bases = sum(1 for r in entries if r["t"])
    print(f"groups: {len(groups)} -> {groups}")
    print(f"emoji: {len(entries)} ({tone_bases} skin-tone bases)")
    if len(entries) < 1800:
        sys.exit("dataset suspiciously small; refusing to write garbage")
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
