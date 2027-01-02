"""Assemble BREAKING-AND-BATHYMETRY.md from the hand-written text and the
generated tables, so no table number is ever retyped.

usage: build_report.py report_src.md out/tables.md OUT.md [figure-folder]

The text links figures as "figures/<name>.png", which is right for the
delivered copy. Pass a figure folder (e.g. "breaking/figures") to re-point
the links for a copy that sits somewhere else.
"""
import re
import sys
from pathlib import Path

# placeholder in the text -> start of the "## ..." heading in tables.md
SECTIONS = {
    "T1": "T1 ",
    "T2_DEC": "T2 Typical December",
    "T2_SOUTH": "T2 Typical April",
    "T2_STRONG": "T2 Strong",
    "T3": "T3 ",
    "T4": "T4 ",
    "T5": "T5 ",
    "T6": "T6 ",
}


def read_tables(path):
    """Return {heading text: table body} for every '## ' block."""
    blocks, head, lines = {}, None, []
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            if head is not None:
                blocks[head] = "\n".join(lines).strip()
            head, lines = line[3:].strip(), []
        elif head is not None:
            lines.append(line)
    if head is not None:
        blocks[head] = "\n".join(lines).strip()
    return blocks


def main(src, tables, out, figdir=None):
    text = Path(src).read_text(encoding="utf-8")
    blocks = read_tables(tables)
    for key, prefix in SECTIONS.items():
        hits = [h for h in blocks if h.startswith(prefix)]
        if len(hits) != 1:
            sys.exit(f"{key}: expected one table starting '{prefix}', found {hits}")
        token = "{{" + key + "}}"
        if text.count(token) != 1:
            sys.exit(f"{token}: expected exactly once in {src}, found {text.count(token)}")
        text = text.replace(token, blocks[hits[0]])
    left = re.findall(r"\{\{[A-Z0-9_]+\}\}", text)
    if left:
        sys.exit(f"unfilled placeholders: {left}")
    if figdir:
        text = text.replace("](figures/", f"]({figdir.rstrip('/')}/")
    Path(out).write_text(text, encoding="utf-8")
    print(f"wrote {out}: {len(text.splitlines())} lines, {len(SECTIONS)} tables")


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    main(*sys.argv[1:])
