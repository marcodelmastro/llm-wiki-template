#!/usr/bin/env python3
"""
wiki_lint.py — read-only mechanical health check for an LLM Wiki.

Reports only. Writes nothing into wiki/ (the one exception is the optional
--report flag, which writes a lint-report file you can review before acting).
This is the deterministic, model-free half of the LINT workflow: it surfaces
the boring 70% (orphans, broken/missing links, frontmatter problems, stale
status) so a frontier model only has to spend judgement on the semantic 30%.

Usage:
    python3 wiki_lint.py ~/LLM_Wiki                 # human-readable report to stdout
    python3 wiki_lint.py ~/LLM_Wiki --json          # machine-readable, for an agent
    python3 wiki_lint.py ~/LLM_Wiki --report        # also write wiki/lint-mechanical-<date>.md
    python3 wiki_lint.py ~/LLM_Wiki --fail-on high  # exit 1 if any high-severity issue (for CI/hooks)

Exit codes: 0 = clean (or only issues below --fail-on threshold), 1 = threshold hit.
"""

from __future__ import annotations
import argparse
import datetime as dt
import json
import re
import sys
from dataclasses import dataclass, field, asdict
from pathlib import Path

# ---------------------------------------------------------------------------
# Conventions, mirrored from CLAUDE.md. Kept here so the script is standalone.
# ---------------------------------------------------------------------------
PAGE_TYPES = {"source", "entity", "concept", "compare", "analysis", "overview"}
VALID_STATUS = {"draft", "reviewed", "needs_update"}
# Files that are structural and exempt from the per-page frontmatter rule.
FRONTMATTER_EXEMPT = {"index.md", "log.md"}
# Files that are reports, not knowledge pages — excluded from orphan/link checks.
REPORT_PREFIXES = ("lint-report-", "lint-mechanical-")

WIKILINK_RE = re.compile(r"\[\[([^\]|#]+)(?:[#|][^\]]*)?\]\]")          # [[target]] or [[target|alias]]
MDLINK_RE = re.compile(r"\[[^\]]+\]\(([^)]+\.md)(?:#[^)]*)?\)")          # [text](target.md)
FRONTMATTER_RE = re.compile(r"^---\s*\n(.*?)\n---\s*\n", re.DOTALL)
# Capitalised multi-word names and known acronyms worth having entity pages for.
# Tuned for this wiki's domain; extend freely.
ENTITY_HINTS = {
    "FCC-ee": "fcc-ee", "FCC-hh": "fcc-hh", "ALLEGRO": "allegro", "IDEA": "idea",
}

SEVERITY_ORDER = {"low": 0, "medium": 1, "high": 2}


@dataclass
class Issue:
    severity: str          # high | medium | low
    kind: str              # short machine label
    page: str              # filename, or "" for wiki-wide
    detail: str

    def __str__(self) -> str:
        loc = f" [{self.page}]" if self.page else ""
        return f"  ({self.severity.upper():6}) {self.kind}{loc}: {self.detail}"


@dataclass
class Page:
    path: Path
    name: str
    text: str
    frontmatter_raw: str | None = None
    frontmatter: dict = field(default_factory=dict)
    outlinks: set[str] = field(default_factory=set)   # resolved target stems
    body: str = ""


def parse_simple_yaml(block: str) -> dict:
    """Minimal YAML reader for flat frontmatter. Avoids a pyyaml dependency.
    Handles `key: value` and `key: [a, b, c]`. Good enough for this schema."""
    out: dict = {}
    for line in block.splitlines():
        line = line.rstrip()
        if not line or line.lstrip().startswith("#") or ":" not in line:
            continue
        key, _, val = line.partition(":")
        key, val = key.strip(), val.strip()
        if val.startswith("[") and val.endswith("]"):
            items = [x.strip().strip("\"'") for x in val[1:-1].split(",")]
            out[key] = [x for x in items if x]
        else:
            out[key] = val.strip().strip("\"'")
    return out


def stem_of(target: str) -> str:
    """Normalise a link target to a comparable page stem (no dir, no .md)."""
    t = target.strip()
    t = t.rsplit("/", 1)[-1]
    if t.endswith(".md"):
        t = t[:-3]
    return t


def load_pages(wiki_dir: Path) -> list[Page]:
    pages: list[Page] = []
    for p in sorted(wiki_dir.glob("*.md")):
        name = p.name
        text = p.read_text(encoding="utf-8", errors="replace")
        page = Page(path=p, name=name, text=text)
        m = FRONTMATTER_RE.match(text)
        if m:
            page.frontmatter_raw = m.group(1)
            page.frontmatter = parse_simple_yaml(m.group(1))
            page.body = text[m.end():]
        else:
            page.body = text
        for rx in (WIKILINK_RE, MDLINK_RE):
            for match in rx.finditer(page.body):
                page.outlinks.add(stem_of(match.group(1)))
        pages.append(page)
    return pages


def is_report(name: str) -> bool:
    return any(name.startswith(pre) for pre in REPORT_PREFIXES)


def lint(wiki_dir: Path) -> list[Issue]:
    issues: list[Issue] = []
    pages = load_pages(wiki_dir)
    by_stem = {p.name[:-3]: p for p in pages}
    knowledge_pages = [
        p for p in pages
        if p.name not in FRONTMATTER_EXEMPT and not is_report(p.name)
    ]

    # --- 1. Frontmatter validation -----------------------------------------
    for p in knowledge_pages:
        if p.frontmatter_raw is None:
            issues.append(Issue("high", "missing-frontmatter", p.name,
                                 "page has no YAML frontmatter block"))
            continue
        fm = p.frontmatter
        for required in ("title", "type", "created", "status"):
            if required not in fm or not fm[required]:
                issues.append(Issue("medium", "frontmatter-field", p.name,
                                     f"missing or empty '{required}'"))
        if fm.get("type") and fm["type"] not in PAGE_TYPES:
            issues.append(Issue("medium", "bad-type", p.name,
                                 f"type '{fm['type']}' not in {sorted(PAGE_TYPES)}"))
        if fm.get("status") and fm["status"] not in VALID_STATUS:
            issues.append(Issue("medium", "bad-status", p.name,
                                 f"status '{fm['status']}' not in {sorted(VALID_STATUS)}"))
        # filename/type agreement: src__ ⇒ source, entity__ ⇒ entity, etc.
        prefix_map = {"src__": "source", "entity__": "entity",
                      "concept__": "concept", "compare__": "compare",
                      "analysis__": "analysis"}
        for pre, expected in prefix_map.items():
            if p.name.startswith(pre) and fm.get("type") not in (expected, None):
                issues.append(Issue("low", "type-mismatch", p.name,
                                     f"filename prefix '{pre}' implies type '{expected}', "
                                     f"frontmatter says '{fm.get('type')}'"))

    # --- 2. Broken internal links ------------------------------------------
    for p in knowledge_pages:
        for target in sorted(p.outlinks):
            if target in ("index", "log", "overview"):
                continue
            if target not in by_stem:
                issues.append(Issue("high", "broken-link", p.name,
                                     f"links to '[[{target}]]' but no such page exists"))

    # --- 3. Orphans: knowledge pages with no inbound links -----------------
    inbound: dict[str, int] = {p.name[:-3]: 0 for p in pages}
    for p in pages:
        for target in p.outlinks:
            if target in inbound:
                inbound[target] += 1
    for p in knowledge_pages:
        stem = p.name[:-3]
        if p.frontmatter.get("type") == "overview":
            continue
        if inbound.get(stem, 0) == 0:
            issues.append(Issue("medium", "orphan", p.name,
                                 "no other page links to this one (and it's not the overview)"))

    # --- 4. Stale status ---------------------------------------------------
    for p in knowledge_pages:
        if p.frontmatter.get("status") == "needs_update":
            issues.append(Issue("medium", "needs-update", p.name,
                                 "marked needs_update — has it been revised?"))
        if p.frontmatter.get("status") == "draft":
            issues.append(Issue("low", "still-draft", p.name,
                                 "still draft — not yet cross-referenced/reviewed"))

    # --- 5. Index coverage: every knowledge page should appear in index.md --
    index = by_stem.get("index")
    if index is None:
        issues.append(Issue("high", "no-index", "", "index.md is missing"))
    else:
        index_text = index.text
        for p in knowledge_pages:
            if p.frontmatter.get("type") == "overview":
                continue  # overview is linked from index, not catalogued in it
            stem = p.name[:-3]
            if stem not in index_text and p.name not in index_text:
                issues.append(Issue("medium", "not-in-index", p.name,
                                     "page is not referenced anywhere in index.md"))

    # --- 6. Entity hint: domain terms used but lacking an entity page ------
    all_text = "\n".join(p.body for p in knowledge_pages)
    for term, expected_stem in ENTITY_HINTS.items():
        entity_page = f"entity__{expected_stem}"
        if re.search(rf"\b{re.escape(term)}\b", all_text) and entity_page not in by_stem:
            issues.append(Issue("low", "missing-entity", "",
                                 f"'{term}' appears in the wiki but '{entity_page}.md' doesn't exist"))

    # --- 7. Log sanity -----------------------------------------------------
    log = by_stem.get("log")
    if log is None:
        issues.append(Issue("medium", "no-log", "", "log.md is missing"))
    elif not re.search(r"^##\s*\[\d{4}-\d{2}-\d{2}\]", log.text, re.MULTILINE):
        issues.append(Issue("low", "log-format", "log.md",
                             "no entries match the '## [YYYY-MM-DD] ...' convention"))

    issues.sort(key=lambda i: (-SEVERITY_ORDER[i.severity], i.kind, i.page))
    return issues


def render_markdown(issues: list[Issue], wiki_dir: Path) -> str:
    today = dt.date.today().isoformat()
    lines = [f"# Mechanical Lint Report — {today}", "",
             f"Wiki: `{wiki_dir}`  ", f"Generated by `wiki_lint.py` (read-only, deterministic).  ",
             f"Total issues: **{len(issues)}**", ""]
    for sev in ("high", "medium", "low"):
        group = [i for i in issues if i.severity == sev]
        if not group:
            continue
        lines.append(f"## {sev.capitalize()} ({len(group)})")
        lines.append("")
        for i in group:
            loc = f" — `{i.page}`" if i.page else ""
            lines.append(f"- **{i.kind}**{loc}: {i.detail}")
        lines.append("")
    lines.append("---")
    lines.append("_Mechanical checks only. Semantic issues (contradictions, "
                 "stale claims, synthesis gaps) require a model pass._")
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description="Read-only mechanical lint for an LLM Wiki.")
    ap.add_argument("wiki_root", type=Path, help="path to the LLM_Wiki directory (parent of wiki/)")
    ap.add_argument("--json", action="store_true", help="emit JSON instead of text")
    ap.add_argument("--report", action="store_true",
                    help="also write wiki/lint-mechanical-<date>.md")
    ap.add_argument("--fail-on", choices=["high", "medium", "low"], default=None,
                    help="exit 1 if any issue at or above this severity exists")
    args = ap.parse_args()

    wiki_dir = args.wiki_root / "wiki"
    if not wiki_dir.is_dir():
        # also allow pointing directly at the wiki/ dir
        wiki_dir = args.wiki_root if args.wiki_root.name == "wiki" else wiki_dir
    if not wiki_dir.is_dir():
        print(f"error: no wiki/ directory under {args.wiki_root}", file=sys.stderr)
        return 2

    issues = lint(wiki_dir)

    if args.json:
        print(json.dumps([asdict(i) for i in issues], indent=2))
    else:
        if not issues:
            print(f"clean — no mechanical issues found in {wiki_dir}")
        else:
            counts = {s: sum(1 for i in issues if i.severity == s)
                      for s in ("high", "medium", "low")}
            print(f"Mechanical lint of {wiki_dir}")
            print(f"  high={counts['high']}  medium={counts['medium']}  low={counts['low']}  "
                  f"(total {len(issues)})\n")
            for i in issues:
                print(i)

    if args.report:
        report_path = wiki_dir / f"lint-mechanical-{dt.date.today().isoformat()}.md"
        report_path.write_text(render_markdown(issues, wiki_dir), encoding="utf-8")
        print(f"\nreport written: {report_path}", file=sys.stderr)

    if args.fail_on:
        threshold = SEVERITY_ORDER[args.fail_on]
        if any(SEVERITY_ORDER[i.severity] >= threshold for i in issues):
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
