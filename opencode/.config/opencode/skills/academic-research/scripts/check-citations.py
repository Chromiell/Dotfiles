#!/usr/bin/env python3
"""Audit a research workspace's sources, BibTeX entries, and citations.

Usage: python3 check-citations.py <workspace> [--strict]

Checks performed:
- Every source heading key in sources.md has a BibTeX entry and vice versa.
- BibTeX entries have required fields for their type and no template placeholders.
- Every [@key] citation in paper.md, notes.md, outline.md, and brief.md resolves.
- BibTeX entries are cited in paper.md (warning when uncited).
- Template placeholders are removed from workspace Markdown and BibTeX files.

Exit status is 1 when errors are found (or when warnings are found with --strict).
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

KEY_PATTERN = r"[A-Za-z][A-Za-z0-9_.:+-]*"
KEY_RE = re.compile(r"^" + KEY_PATTERN + r"$")
CITATION_RE = re.compile(r"@(" + KEY_PATTERN + r")")
SOURCE_HEADING_RE = re.compile(r"^#{2,6}\s+@(" + KEY_PATTERN + r")\b")
FENCE_RE = re.compile(r"(?ms)^\s*(```|~~~).*?^\s*\1\s*$")
INLINE_CODE_RE = re.compile(r"`[^`\n]*`")
HTML_COMMENT_RE = re.compile(r"(?s)<!--.*?-->")

PLACEHOLDER_PATTERNS = [
    re.compile(r"\[Title\]"),
    re.compile(r"\[Author\]"),
    re.compile(r"\[YYYY-MM-DD\]"),
    re.compile(r"\[topic\]", re.IGNORECASE),
    re.compile(r"\[slug\]", re.IGNORECASE),
    re.compile(r"\bTODO\b", re.IGNORECASE),
    re.compile(r"\bTBD\b", re.IGNORECASE),
    re.compile(r"\bFIXME\b", re.IGNORECASE),
    re.compile(r"\bPLACEHOLDER\b", re.IGNORECASE),
    re.compile(r"example\.(?:com|org|net)", re.IGNORECASE),
    re.compile(r"10\.\d+/example", re.IGNORECASE),
    re.compile(r"10\.xxxx", re.IGNORECASE),
]

REQUIRED_FIELDS = {
    "article": (("author",), ("title",), ("journal",), ("year",)),
    "book": (("author", "editor"), ("title",), ("publisher",), ("year",)),
    "inproceedings": (("author",), ("title",), ("booktitle",), ("year",)),
    "conference": (("author",), ("title",), ("booktitle",), ("year",)),
    "incollection": (
        ("author",),
        ("title",),
        ("booktitle",),
        ("publisher",),
        ("year",),
    ),
    "phdthesis": (("author",), ("title",), ("school",), ("year",)),
    "mastersthesis": (("author",), ("title",), ("school",), ("year",)),
    "thesis": (("author",), ("title",), ("school",), ("year",)),
    "techreport": (("author",), ("title",), ("institution",), ("year",)),
    "report": (("author",), ("title",), ("institution",), ("year",)),
    "misc": (("title",), ("year", "date"), ("url", "doi", "howpublished")),
    "online": (("title",), ("year", "date"), ("url", "doi")),
    "webpage": (("title",), ("year", "date"), ("url", "doi")),
    "manual": (("title",), ("year",)),
    "dataset": (("author",), ("title",), ("year",)),
    "software": (("author",), ("title",), ("year",)),
}
DEFAULT_REQUIRED = (("title",), ("year",))

SKIP_BIB_TYPES = {"comment", "string", "preamble"}


class Report:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def error(self, message: str) -> None:
        self.errors.append(message)

    def warn(self, message: str) -> None:
        self.warnings.append(message)


def find_matching(text: str, start: int, open_ch: str, close_ch: str) -> int:
    depth = 0
    index = start
    while index < len(text):
        char = text[index]
        if char == open_ch:
            depth += 1
        elif char == close_ch:
            depth -= 1
            if depth == 0:
                return index
        index += 1
    return -1


def split_top_level(text: str) -> list[str]:
    parts: list[str] = []
    depth = 0
    in_quote = False
    current: list[str] = []
    for char in text:
        if char == '"' and depth == 0:
            in_quote = not in_quote
        elif not in_quote:
            if char == "{":
                depth += 1
            elif char == "}":
                depth = max(0, depth - 1)
            elif char == "," and depth == 0:
                parts.append("".join(current))
                current = []
                continue
        current.append(char)
    if current:
        parts.append("".join(current))
    return parts


def parse_fields(text: str) -> dict[str, str]:
    fields: dict[str, str] = {}
    index = 0
    length = len(text)
    while index < length:
        match = re.search(r"([A-Za-z][A-Za-z0-9_-]*)\s*=\s*", text[index:])
        if not match:
            break
        name = match.group(1).lower()
        value_start = index + match.end()
        if value_start >= length:
            break
        char = text[value_start]
        if char == "{":
            end = find_matching(text, value_start, "{", "}")
            if end == -1:
                break
            value = text[value_start + 1 : end]
            index = end + 1
        elif char == '"':
            end = value_start + 1
            while end < length:
                if text[end] == '"' and text[end - 1] != "\\":
                    break
                end += 1
            value = text[value_start + 1 : end]
            index = end + 1
        else:
            end = value_start
            while end < length and text[end] not in ",\n\r":
                end += 1
            value = text[value_start:end].strip()
            index = end
        fields[name] = " ".join(value.split())
    return fields


def parse_bib(text: str) -> tuple[list[dict[str, str]], list[str]]:
    entries: list[dict[str, str]] = []
    problems: list[str] = []
    index = 0
    length = len(text)
    while index < length:
        at = text.find("@", index)
        if at == -1:
            break
        match = re.match(r"@([A-Za-z]+)\s*", text[at:])
        if not match:
            index = at + 1
            continue
        entry_type = match.group(1).lower()
        pos = at + match.end()
        if pos >= length:
            break
        if pos < length and text[pos] == "{":
            end = find_matching(text, pos, "{", "}")
            if end == -1:
                problems.append(f"unclosed entry near offset {at}")
                break
            body = text[pos + 1 : end]
            next_index = end + 1
        elif pos < length and text[pos] == "(":
            end = find_matching(text, pos, "(", ")")
            if end == -1:
                problems.append(f"unclosed entry near offset {at}")
                break
            body = text[pos + 1 : end]
            next_index = end + 1
        else:
            line_end = text.find("\n", pos)
            next_index = length if line_end == -1 else line_end + 1
            index = next_index
            continue
        index = next_index
        if entry_type in SKIP_BIB_TYPES:
            continue
        parts = split_top_level(body)
        if not parts:
            problems.append(f"entry @{entry_type} has no key")
            continue
        key = parts[0].strip()
        if not key:
            problems.append(f"entry @{entry_type} has an empty key")
            continue
        fields = parse_fields(",".join(parts[1:]))
        entries.append({"type": entry_type, "key": key, "fields": fields})
    return entries, problems


def strip_markdown(text: str) -> str:
    text = FENCE_RE.sub("", text)
    text = INLINE_CODE_RE.sub("", text)
    text = HTML_COMMENT_RE.sub("", text)
    if text.startswith("---"):
        lines = text.splitlines()
        for line_no in range(1, len(lines)):
            if lines[line_no].strip() == "---":
                text = "\n".join(lines[line_no + 1 :])
                break
    return text


def strip_for_placeholders(text: str) -> str:
    text = FENCE_RE.sub("", text)
    text = INLINE_CODE_RE.sub("", text)
    return HTML_COMMENT_RE.sub("", text)


def extract_citations(text: str) -> list[str]:
    clean = strip_markdown(text)
    keys: list[str] = []
    spans: list[tuple[int, int]] = []
    for bracket in re.finditer(r"\[([^\[\]]*@[^\[\]]*)\]", clean):
        spans.append(bracket.span())
        for part in bracket.group(1).split(";"):
            for match in CITATION_RE.finditer(part):
                keys.append(match.group(1))
    remainder_parts: list[str] = []
    last = 0
    for start, end in spans:
        remainder_parts.append(clean[last:start])
        remainder_parts.append(" ")
        last = end
    remainder_parts.append(clean[last:])
    remainder = "".join(remainder_parts)
    for match in re.finditer(r"(?<![A-Za-z0-9_@/])@(" + KEY_PATTERN + r")", remainder):
        keys.append(match.group(1))
    return keys


def parse_source_keys(text: str) -> list[str]:
    clean = strip_markdown(text)
    keys: list[str] = []
    for line in clean.splitlines():
        match = SOURCE_HEADING_RE.match(line.strip())
        if match:
            keys.append(match.group(1))
    return keys


def find_placeholders(text: str) -> list[str]:
    hits: list[str] = []
    for pattern in PLACEHOLDER_PATTERNS:
        for match in pattern.finditer(text):
            hits.append(match.group(0))
    return hits


def check_bib_entry(entry: dict[str, str], report: Report) -> None:
    key = entry["key"]
    entry_type = entry["type"]
    fields = entry["fields"]
    if not KEY_RE.match(key):
        report.error(f"references.bib: invalid citation key '{key}' (use letters, digits, _ - . : +)")
    required_sets = REQUIRED_FIELDS.get(entry_type, DEFAULT_REQUIRED)
    for alternatives in required_sets:
        if not any(fields.get(name) for name in alternatives):
            joined = " or ".join(alternatives)
            report.error(f"references.bib: @{entry_type}{{{key}}} is missing required field: {joined}")
    for name, value in fields.items():
        hits = find_placeholders(value)
        if hits:
            report.error(
                f"references.bib: @{entry_type}{{{key}}} field '{name}' still contains placeholder {hits[0]!r}"
            )


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Audit sources, BibTeX metadata, and citations in a research workspace."
    )
    parser.add_argument("workspace", help="path to the workspace directory")
    parser.add_argument(
        "--strict",
        action="store_true",
        help="treat warnings as errors (non-zero exit when warnings exist)",
    )
    args = parser.parse_args()

    workspace = Path(args.workspace).expanduser()
    if not workspace.is_dir():
        print(f"Workspace not found: {workspace}", file=sys.stderr)
        return 2

    report = Report()
    paths = {
        name: workspace / name
        for name in (
            "brief.md",
            "sources.md",
            "references.bib",
            "notes.md",
            "outline.md",
            "paper.md",
        )
    }
    existing = {name: path for name, path in paths.items() if path.exists()}
    if not existing:
        print(f"No workspace files found in {workspace}", file=sys.stderr)
        return 2

    texts: dict[str, str] = {}
    for name, path in existing.items():
        try:
            texts[name] = path.read_text(encoding="utf-8")
        except OSError as exc:
            print(f"Could not read {path}: {exc}", file=sys.stderr)
            return 2

    source_keys: list[str] = []
    if "sources.md" in texts:
        source_keys = parse_source_keys(texts["sources.md"])
        seen_sources: set[str] = set()
        for key in source_keys:
            if key in seen_sources:
                report.error(f"sources.md: duplicate source key '@{key}'")
            seen_sources.add(key)
        if not source_keys:
            report.warn("sources.md: no source headings found (expected headings like '## @smith2024 — Title')")
        for hit in sorted(set(find_placeholders(strip_for_placeholders(texts["sources.md"])))):
            report.error(f"sources.md: template placeholder still present: {hit!r}")

    bib_entries: list[dict[str, str]] = []
    bib_keys: set[str] = set()
    if "references.bib" in texts:
        bib_entries, problems = parse_bib(texts["references.bib"])
        for problem in problems:
            report.error(f"references.bib: {problem}")
        for entry in bib_entries:
            key = entry["key"]
            if key in bib_keys:
                report.error(f"references.bib: duplicate entry key '{key}'")
            bib_keys.add(key)
            check_bib_entry(entry, report)
        if not bib_entries:
            report.warn("references.bib: no entries found")
    else:
        report.error("references.bib: file is missing")

    if "sources.md" not in texts:
        report.error("sources.md: file is missing")

    source_key_set = set(source_keys)
    for key in sorted(source_key_set - bib_keys):
        report.error(f"@{key} is defined in sources.md but has no references.bib entry")
    for key in sorted(bib_keys - source_key_set):
        report.error(f"@{key} is defined in references.bib but has no sources.md section heading")

    cited_by_file: dict[str, list[str]] = {}
    all_cited: set[str] = set()
    for name in ("brief.md", "notes.md", "outline.md", "paper.md"):
        if name not in texts:
            if name == "paper.md":
                continue
            report.warn(f"{name}: file is missing")
            continue
        keys = extract_citations(texts[name])
        cited_by_file[name] = keys
        for key in keys:
            all_cited.add(key)
            if key not in bib_keys:
                report.error(f"{name}: citation '@{key}' has no references.bib entry")
            elif key not in source_key_set:
                report.error(f"{name}: citation '@{key}' has no sources.md section")
        check_text = strip_for_placeholders(texts[name])
        for hit in sorted(set(find_placeholders(check_text))):
            report.error(f"{name}: template placeholder still present: {hit!r}")

    if "paper.md" in texts:
        paper_keys = cited_by_file.get("paper.md", [])
        paper_unique = set(paper_keys)
        if not paper_keys and len(strip_markdown(texts["paper.md"]).strip()) > 200:
            report.warn("paper.md: no citations found")
        for key in sorted(bib_keys - paper_unique):
            report.warn(f"references.bib: entry '@{key}' is not cited in paper.md")
    else:
        for key in sorted(bib_keys - all_cited):
            report.warn(f"references.bib: entry '@{key}' is not cited in notes.md, outline.md, or brief.md")

    print(f"Workspace: {workspace}")
    print(f"Sources: {len(source_keys)} | BibTeX entries: {len(bib_keys)}")
    if "paper.md" in texts:
        unique_paper = len(set(cited_by_file.get("paper.md", [])))
        print(f"Paper citations: {len(cited_by_file.get('paper.md', []))} ({unique_paper} unique keys)")

    for message in report.errors:
        print(f"ERROR: {message}")
    for message in report.warnings:
        print(f"WARNING: {message}")

    if report.errors:
        print(f"FAILED: {len(report.errors)} error(s), {len(report.warnings)} warning(s)")
        return 1
    if args.strict and report.warnings:
        print(f"FAILED (strict): {len(report.warnings)} warning(s)")
        return 1
    print(f"OK: 0 errors, {len(report.warnings)} warning(s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
