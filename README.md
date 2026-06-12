# LLM Wiki

A personal knowledge base maintained by an LLM (Claude) from your source documents. You add sources; Claude reads, synthesises, and writes.

---

## Quick start

1. **Clone or copy** this template into a new directory.
2. **Edit `CLAUDE.md`** — fill in the `## Focus Areas` section with your domain topics.
3. **Open the folder as an Obsidian vault** (the `.obsidian/` config is included).
4. **Start a Claude session** — Claude reads `CLAUDE.md`, the log, and the index at session start, then asks what you want to do.
5. **Drop source documents** into `raw/` (organised into subdirectories by topic), then tell Claude to ingest them.

---

## Structure

```
<your-wiki>/
├── CLAUDE.md                  ← operating manual for Claude (schema, workflows)
├── raw/                       ← immutable source documents — never edited by hand
│   ├── <topic-A>/             ← arXiv papers, PDFs, notes for topic A
│   ├── <topic-B>/             ← ...
│   └── assets/                ← images referenced by raw sources
├── wiki/                      ← LLM-maintained knowledge base
│   ├── index.md               ← master catalog of all pages
│   ← log.md                 ← append-only operation history
│   ├── overview.md            ← top-level synthesis
│   ├── src__*.md              ← one summary per source document
│   ├── concept__*.md          ← concept and technique pages
│   ├── entity__*.md           ← people, organisations, named things
│   └── analysis__*.md         ← deeper cross-source investigations
├── outputs/                   ← query answers and generated reports
├── tools/                     ← linter and auxiliary scripts
├── fetch_arxiv.sh             ← download one arXiv paper (PDF + LaTeX source)
└── download_arxiv_sources.sh  ← batch-download LaTeX sources for all raw/ PDFs
```

---

## Workflows

| Command | What happens |
|---------|-------------|
| **Ingest** `raw/some-paper.pdf` | Claude summarises the source, updates relevant concept/entity pages, adds to index and log |
| **Query** "What does X say about Y?" | Claude reads the relevant wiki pages and synthesises a sourced answer; optionally saves it as an analysis |
| **Lint** | Claude scans all pages for contradictions, orphans, stale claims, missing links; saves a report |

---

## Scripts

### `fetch_arxiv.sh` — fetch one arXiv paper

Downloads the PDF and LaTeX source for a single arXiv paper. Always fetches the latest version unless told otherwise.

```bash
./fetch_arxiv.sh <arxiv-id> [subdir] [--version vN]

# Examples:
./fetch_arxiv.sh 2504.11103 topic-A
./fetch_arxiv.sh 2604.24152v1 topic-B
./fetch_arxiv.sh 1706.03762 topic-A --version v5
```

Stores files under `raw/<subdir>/`. LaTeX source is extracted automatically; the main `.tex` file is usually `main.tex`.

### `download_arxiv_sources.sh` — batch backfill

Scans all PDFs in `raw/` with arXiv-style filenames and downloads missing LaTeX sources. Respects arXiv's rate limit.

```bash
./download_arxiv_sources.sh           # download all missing sources
./download_arxiv_sources.sh --dry-run # preview without downloading
```

### `tools/wiki-check.sh` — mechanical lint

Runs `wiki_lint.py` to check for orphan pages, broken wikilinks, missing frontmatter, and stale `needs_update` status. Safe to run any time; writes nothing to `wiki/` unless you pass `--report`.

```bash
./tools/wiki-check.sh [WIKI_ROOT]
```

---

## Why LaTeX source matters for arXiv papers

- **Equations** are exact LaTeX, not rendered glyphs — no OCR errors
- **Tables** are verbatim `tabular` data (cut-flows, results, yields)
- **Commented-out content** (`% ...`) reveals analysis choices invisible in the PDF
- **Token cost** is 3–5× lower than the compiled PDF

When both are present, Claude reads `main.tex` for content and uses the PDF only for figures.

---

## Obsidian setup

The `.obsidian/` directory is included. Open the wiki root as a vault — all settings travel with it:

- `raw/`, `outputs/`, `tools/`, and script files are excluded from Obsidian's index (so they don't clutter the graph)
- `wiki/log.md`, `wiki/index.md`, and `wiki/overview.md` are also excluded (infrastructure, not content nodes)
- Graph view, backlinks, and tag pane are enabled
- Add domain-specific graph colour groups in Obsidian → Settings → Graph → Groups after you've built up some tags
