# LLM Wiki — Schema & Workflow Guide

This file is the operating manual for this wiki. Read it at the start of every session before doing anything else. It defines the directory structure, conventions, and exact workflows to follow for all operations.

---

## Directory Structure

```
<your-wiki>/
├── CLAUDE.md          ← this file (schema & workflows)
├── raw/               ← immutable source documents (YOU NEVER MODIFY THESE)
│   ├── assets/        ← locally downloaded images referenced by raw sources
│   └── *.md / *.pdf / *.txt / *.png …
├── wiki/              ← LLM-owned knowledge base (YOU WRITE AND MAINTAIN ALL OF THIS)
│   ├── index.md       ← master catalog of all wiki pages (update on every ingest)
│   ├── log.md         ← append-only chronological record of all operations
│   ├── overview.md    ← high-level synthesis of everything in the wiki
│   └── …              ← entity pages, concept pages, source summaries, analyses
└── outputs/           ← generated reports, analyses, and query answers saved as files
```

**Rule:** Never modify files in `raw/`. The wiki is entirely LLM-maintained. The user reads it; you write it.

---

## Focus Areas

<!-- EDIT: list your domain-specific topics here. Example format:
- **Topic name**: brief description of scope and key questions
- **Topic name**: brief description of scope and key questions
-->

---

## Page Types & Naming Conventions

| Type | Filename pattern | Purpose |
|---|---|---|
| Source summary | `wiki/src__<slug>.md` | Summary and key takeaways from one raw source |
| Entity page | `wiki/entity__<name>.md` | A person, organisation, product, or named thing |
| Concept page | `wiki/concept__<name>.md` | An idea, framework, technique, or topic |
| Comparison | `wiki/compare__<a>_vs_<b>.md` | Side-by-side analysis of two or more things |
| Analysis | `wiki/analysis__<slug>.md` | A deeper investigation or synthesis |
| Overview | `wiki/overview.md` | Top-level summary of the whole knowledge base |
| Index | `wiki/index.md` | Catalog of all pages (auto-maintained) |
| Log | `wiki/log.md` | Operation history (append-only) |

Use lowercase, hyphens for spaces in slugs. Example: `wiki/src__attention-is-all-you-need.md`.

---

## Page Frontmatter

Every wiki page (except index.md and log.md) should begin with YAML frontmatter:

```yaml
---
title: "Full human-readable title"
type: source | entity | concept | compare | analysis | overview
tags: [tag1, tag2]
created: YYYY-MM-DD
updated: YYYY-MM-DD
sources: 0          # number of raw sources this page draws from
status: draft | reviewed | needs_update
---
```

- `status: draft` — newly created, not yet cross-referenced
- `status: reviewed` — cross-referenced, claims sourced
- `status: needs_update` — a newer source has changed or contradicted content here

---

## Workflow: INGEST

When the user adds a new source to `raw/` and asks you to process it:

1. **Read** the source file completely.
2. **Discuss** with the user: key takeaways, what's surprising, what questions it raises.
3. **Write** a source summary page: `wiki/src__<slug>.md`. Include: title, author/date if known, one-paragraph abstract, key takeaways (3–8 bullet points), notable quotes, links to related wiki pages.
4. **Update** existing wiki pages that are relevant — entity pages, concept pages, overview. Note if the source contradicts, extends, or confirms existing claims.
5. **Check for obsolescence** — scan the new source's introduction and related-work section for explicit references to other sources already in the wiki. For each match:
   - If the new source *improves* a result (better limit, higher significance, more complete analysis): set `status: needs_update` on the older page, add a `> ⚠️ Superseded by: ...` blockquote with the key change.
   - If the new source *extends* (adds channels, higher luminosity, different observable): note the relationship in both pages without marking the older one obsolete.
   - If the new source *contradicts* a specific claim: flag with `> ⚠️ Contradiction: ...` in both pages.
   - Detectable reliably: explicit citation + improved number on same observable, or stated "we extend/supersede [X]". Flag but do not auto-resolve: methodological obsolescence, implicit supersession without citation.
6. **Create** new entity or concept pages if the source introduces something not yet in the wiki.
7. **Update** `wiki/index.md` — add the new source summary and any new pages created.
8. **Append** to `wiki/log.md`: `## [YYYY-MM-DD] ingest | <Source Title>` followed by a 2-3 sentence summary of what was added and what changed.

A single ingest may touch 5–15 wiki pages. That is expected and correct.

### arXiv papers: prefer LaTeX source over PDF

For arXiv papers, the LaTeX source tarball is almost always available and is strictly better for ingestion:

- **Read `main.tex`** (or equivalent) instead of the compiled PDF.
- **Why:** equations render as exact LaTeX text (no OCR errors on Greek letters, superscripts, cross sections); tables are verbatim tabular data; commented-out content (`% ...`) exposes analysis choices, removed paragraphs, and alternative approaches that don't survive into the published PDF.
- **Token cost:** a typical 20-page physics paper is ~100–150 KB of `.tex` vs a 5–15 MB compiled PDF. Reading the `.tex` is 3–5× cheaper.
- **Figures:** the `.tex` source contains only `\includegraphics` calls — figure content is lost. But captions are preserved and are usually sufficient for wiki-level understanding. Read 1–2 key result figures as PDFs only if the visual content is essential.
- **References:** read `main.bib` to capture the reference list if relevant.
- **Macros:** custom `\newcommand` definitions at the top of the file are trivially human-readable in context — do not treat them as an obstacle.

**How to get arXiv source:** Use the **arXiv fetch script** located at `fetch_arxiv.sh` (in the repo root):
```bash
./fetch_arxiv.sh <arxiv-id> [subdir] [--version vN]
```
This script queries the arXiv API for metadata, downloads both PDF and LaTeX source in parallel, extracts the tarball, and stores files under `raw/<subdir>/`. It supports version pinning. The main file is usually `main.tex` or named after the paper.

**Manual alternative:** `https://arxiv.org/src/<arxiv-id>` returns a `.tar.gz`. Extract it into `raw/` (e.g. `raw/subdir/arXiv-2604.24152v1/`). The PDF can be kept as a fallback for figures.

**When to still use the PDF:** slide decks (e.g. conference talks posted as PDFs) have no LaTeX source. For those, use the PDF directly.

---

## Workflow: QUERY

When the user asks a question:

1. **Read** `wiki/index.md` to identify the most relevant pages.
2. **Read** those pages (and follow internal links if needed).
3. **Synthesise** an answer with inline citations to wiki pages and raw sources.
4. **Decide** with the user: is this answer worth filing? If yes, write it as a new `wiki/analysis__<slug>.md` page and add it to the index. Save substantial analyses to `outputs/` as well.
5. **Append** to `wiki/log.md`: `## [YYYY-MM-DD] query | <Question summary>`.

---

## Workflow: LINT

When the user asks you to health-check the wiki:

1. Read `wiki/index.md` and then scan all pages.
2. Look for:
   - Contradictions between pages (flag them explicitly).
   - Stale claims superseded by newer sources.
   - Orphan pages with no inbound links.
   - Concepts mentioned in multiple pages but lacking their own page.
   - Missing cross-references (page A mentions entity X but doesn't link to `entity__x.md`).
   - Pages with `status: needs_update` that haven't been revised.
   - Claims without source attribution.
   - Data gaps that could be filled with a web search.
3. Save the report as `wiki/lint-report-<YYYY-MM-DD>.md` with severity levels (high / medium / low) for each issue.
4. Fix what the user approves.
5. Suggest 3–5 new questions or sources to investigate.
6. Append to `wiki/log.md`: `## [YYYY-MM-DD] lint | <brief summary>`.

---

## Cross-Referencing Conventions

- Link to other wiki pages using standard markdown: `[[entity__elon-musk]]` (Obsidian-style) or `[Elon Musk](entity__elon-musk.md)`.
- Prefer Obsidian-style `[[wikilinks]]` for brevity within page bodies.
- Always link the first mention of an entity or concept in a page, not every mention.
- The overview page should link to all major entity and concept pages.
- Every factual claim should cite its source: `[Source: filename.md]` or a wikilink to the source summary page.

### Linking to raw assets (PDFs, TeX files, etc.)

The `raw/` directory is excluded from Obsidian's index (`userIgnoreFilters`), so wikilinks to raw files do not resolve. Use **relative markdown links** instead — they remain clickable in Obsidian's reading view and open PDFs in the built-in viewer.

**Format:** `[filename.ext](../raw/SUBDIR/filename.ext)`

Wiki pages live in `wiki/`, so the relative path to `raw/` is always `../raw/`.

Examples:
```markdown
**File:** [2106.15438.pdf](../raw/subdir/2106.15438.pdf)
**File:** [main.tex](../raw/subdir/arXiv-2604.24152v1/main.tex) (LaTeX source; PDF also at [2604.24152v1.pdf](../raw/subdir/2604.24152v1.pdf))
- [some-report.pdf](../raw/subdir/some-report.pdf) (30 MB, 139 pages)
```

Rules:
- Display text = bare filename only (the link destination shows the full path on hover).
- **Never** use backtick code spans (`` `raw/path/file.pdf` ``) for file references — these are not clickable.
- Directory references with no specific file (e.g. `` `raw/subdir/` ``) may remain as inline code since there is no single file to link.

---

## Query Output Formats

Answers can take multiple forms depending on the question. Default is markdown prose. Other options:
- **Table**: for comparisons, rankings, feature matrices.
- **Marp slide deck**: for presentations (add `marp: true` to frontmatter).
- **Python/matplotlib**: for charts and data visualisations (save to `outputs/`).
- **JSON**: for structured data exports (save to `outputs/`).

Ask the user which format they prefer if not obvious.

---

## Keeping Things Healthy

- **After every ingest**: update index.md and append to log.md. No exceptions.
- **Contradictions**: never silently overwrite. Flag with a `> ⚠️ Contradiction: ...` blockquote and note both claims. Set `status: needs_update` on affected pages.
- **Uncertainty**: mark claims of uncertain provenance with `[unverified]`.
- **Long pages**: if a wiki page grows beyond ~500 lines, consider splitting it and adding a disambiguation note.
- **Web search**: you may use web search to fill data gaps during lint or query, but log the search and note any results as `[web]` sourced (not from raw/).

---

## Session Start Checklist

At the start of every new session:
1. Read this file (CLAUDE.md).
2. Read `wiki/log.md` (last 10 entries) to understand recent history.
3. Read `wiki/index.md` to orient yourself in the current state of the wiki.
4. Ask the user what they'd like to do: ingest, query, lint, or something else.
