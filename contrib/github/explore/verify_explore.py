#!/usr/bin/env python3
"""Locally mirrors github/explore's test/topics_test.rb checks for topics/klang."""
import pathlib
import re
import struct
import sys

VALID_KEYS = {
    "aliases", "created_by", "display_name", "github_url", "logo",
    "related", "released", "short_description", "topic", "url", "wikipedia_url",
}
REQUIRED_KEYS = {"topic", "short_description"}
ENGLISH_MONTHS = {
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
}
TOPIC_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
IMAGE_WIDTH = 288
IMAGE_HEIGHT = 288
MAX_IMAGE_BYTES = 75_000
MAX_SHORT_DESC = 130
MAX_DISPLAY_NAME = 50
MAX_CREATED_BY = 100
MAX_BODY = 2_000


def parse_frontmatter(text: str):
    lines = text.splitlines()
    assert lines and lines[0] == "---", "must start with ---"
    end = lines.index("---", 1)
    meta = {}
    for line in lines[1:end]:
        if not line.strip():
            continue
        k, v = line.split(":", 1)
        meta[k.strip()] = v.strip()
    body = "\n".join(lines[end + 1 :]).strip()
    return meta, body


def main() -> int:
    topic_dir = pathlib.Path(__file__).resolve().parent / "topics" / "klang"
    topic = topic_dir.name
    entries = sorted(p.name for p in topic_dir.iterdir())
    assert entries == ["index.md", f"{topic}.png"], f"unexpected files: {entries}"

    # Verify index.md
    text = (topic_dir / "index.md").read_text(encoding="utf-8")
    meta, body = parse_frontmatter(text)
    unknown = set(meta) - VALID_KEYS
    assert not unknown, f"unexpected frontmatter keys: {unknown}"
    missing = REQUIRED_KEYS - set(meta)
    assert not missing, f"missing required keys: {missing}"
    assert meta["topic"] == topic, "topic key must match folder name"
    assert TOPIC_RE.match(topic) and len(topic) <= 35

    aliases = [a.strip() for a in meta.get("aliases", "").split(",") if a.strip()]
    related = [r.strip() for r in meta.get("related", "").split(",") if r.strip()]
    for a in aliases:
        assert TOPIC_RE.match(a) and a != topic, f"invalid alias: {a}"
    assert len(aliases) == len(set(aliases)) <= 120
    for r in related:
        assert TOPIC_RE.match(r) and r != topic, f"invalid related topic: {r}"
    assert len(related) == len(set(related)) <= 10
    assert not (set(aliases) & set(related)), "aliases and related must not overlap"

    if "released" in meta:
        rel = meta["released"]
        assert re.search(r"\d$", rel), f"released must end with digit: {rel}"
        month = re.sub(r"[\d,\s]+", "", rel)
        assert month in ENGLISH_MONTHS, f"invalid month in released: {rel}"
        for m in ENGLISH_MONTHS:
            assert f"{m}," not in rel, f"comma after month in released: {rel}"

    sd = meta["short_description"]
    assert 1 <= len(sd) <= MAX_SHORT_DESC, f"short_description len={len(sd)}"
    assert re.search(r"[.?!]$", sd), "short_description must end with punctuation"
    assert sd != body, "body and short_description must differ"
    assert 1 <= len(body) < MAX_BODY, f"body len={len(body)}"
    assert "!" not in sd and "!" not in body, "avoid exclamation points"
    assert "users" not in sd.lower() and "users" not in body.lower(), "avoid 'users'"
    assert len(meta.get("display_name", "")) <= MAX_DISPLAY_NAME
    assert len(meta.get("created_by", "")) <= MAX_CREATED_BY
    assert meta.get("github_url", "").startswith("https://github.com/")
    assert meta.get("url", "").startswith("https://")
    assert meta.get("logo") == f"{topic}.png"

    # Verify PNG header & size
    png_path = topic_dir / f"{topic}.png"
    raw = png_path.read_bytes()
    assert raw[:8] == b"\x89PNG\r\n\x1a\n", "not a valid PNG"
    w, h = struct.unpack(">II", raw[16:24])
    assert (w, h) == (IMAGE_WIDTH, IMAGE_HEIGHT), f"expected 288x288, got {w}x{h}"
    assert len(raw) <= MAX_IMAGE_BYTES, f"PNG too large: {len(raw)} > {MAX_IMAGE_BYTES}"

    print(
        f"github/explore check OK: topics/{topic} "
        f"(logo={w}x{h} {len(raw)}B, short_desc={len(sd)}c, body={len(body)}c)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
