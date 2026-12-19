"""Rebuild the Russian gettext catalogue using source text and stable ItemDef IDs."""
from pathlib import Path
import json
import os
import re

ROOT = Path(__file__).resolve().parents[1]
STRING = re.compile(r'"(?:[^"\\\n]|\\.)*"')
CYRILLIC = re.compile("[А-Яа-яЁё]")
EXPLICIT = re.compile(r'\b_?tr\(\s*(' + STRING.pattern + r')\s*\)')


def sources():
    for folder in ("scripts", "data", "scenes"):
        for directory, children, names in os.walk(ROOT / folder):
            children[:] = [child for child in children if not child.startswith(".")]
            if Path(directory) == ROOT / "data/items":
                continue
            for name in names:
                if not name.startswith(".") and name.endswith((".gd", ".tres", ".tscn")):
                    yield Path(directory) / name


def catalogue():
    entries = {}
    for source in sources():
        contents = source.read_text(encoding="utf-8-sig")
        literals = set(EXPLICIT.findall(contents)) if source.suffix == ".gd" else set()
        if CYRILLIC.search(contents):
            literals.update(literal for literal in STRING.findall(contents) if CYRILLIC.search(literal))
        for literal in literals:
            text = json.loads(literal)
            if text:
                entries[text] = text
    for item in (ROOT / "data/items").glob("*.tres"):
        fields = dict(re.findall(r'^(label_key|label) = (".*")$', item.read_text(encoding="utf-8"), re.M))
        key, label = (json.loads(fields[name]) for name in ("label_key", "label"))
        if not key or not label or key in entries:
            raise ValueError(f"Missing or duplicate translation for {item}")
        entries[key] = label
    return entries


def main():
    output = ROOT / "data/i18n/ru.po"
    output.parent.mkdir(exist_ok=True)
    lines = ['msgid ""', 'msgstr ""', '"Language: ru\\n"', '"Content-Type: text/plain; charset=UTF-8\\n"']
    for key, value in sorted(catalogue().items()):
        lines.extend(["", "msgid " + json.dumps(key, ensure_ascii=False),
                      "msgstr " + json.dumps(value, ensure_ascii=False)])
    output.write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
