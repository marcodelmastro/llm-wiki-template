# qmd Search Layer for LLM_Wiki — Setup & Usage

Local hybrid search (BM25 + vector + LLM rerank) over your wiki, usable
**offline** and exposed to Claude Code as a native MCP tool. qmd ships its own
GGUF models via node-llama-cpp and auto-detects Metal on Apple Silicon, so it
runs on your M4 GPU with no configuration and does **not** use your Ollama
models.

---

## 1. Install (one time, needs internet — models download on first use)

```bash
# Requires Node (you have npm from the Continue step) or Bun.
npm install -g @tobilu/qmd

qmd --version          # confirm it's on PATH
```

First search/embed will pull GGUF models into `~/.cache/qmd/models/`. Do this
once while online so the cache is warm for later offline use.

---

## 2. Index the wiki

Index only the `wiki/` directory — the LLM-owned knowledge layer. Leave `raw/`
out: it's your immutable source truth, and you want search to return your
*synthesised* pages, not raw papers. (You can add a second collection for `raw/`
later if you ever want to search sources directly.)

```bash
cd ~/LLM_Wiki

# Create the collection
qmd collection add ./wiki --name wiki --mask "**/*.md"

# Build embeddings (900-token chunks, 15% overlap, at natural markdown breaks)
qmd embed

# Confirm
qmd status
qmd collection list
```

When you ingest new sources later, refresh the index:

```bash
qmd update          # re-scan for changed/new files
qmd embed           # embed anything new
```

(Worth adding these two lines to the end of your INGEST workflow in CLAUDE.md —
see section 5.)

---

## 3. Test it works (offline-capable once models are cached)

```bash
# Keyword + semantic, human-readable
qmd search "Higgs self-coupling at FCC-ee" -n 5

# Natural-language query, structured output for an agent
qmd search "how is the ZH cross section measured" --json -n 5

# Files above a relevance threshold
qmd query "differentiable detector design" --all --files --min-score 0.4

# Pull a full page back
qmd get "wiki/concept__higgs-fcc.md" --full
```

**What good looks like:** a vocabulary-mismatched query like
`"how do particles get mass"` should surface your Higgs-mechanism pages even
though they don't contain those exact words. That's the semantic half earning
its place over plain grep. If only exact-keyword hits come back, the embed step
didn't run — re-run `qmd embed`.

---

## 4. Wire into Claude Code as an MCP tool

This is the payoff: instead of Claude Code reading `index.md` then fanning out
through links on every QUERY, it gets a real search tool over the wiki.

Run a shared HTTP daemon so models stay loaded between calls (much faster than
stdio, which reloads per connection):

```bash
qmd mcp --http --daemon      # starts on localhost:8181, writes PID file
qmd status                   # should show: MCP: running (PID ...)
# qmd mcp stop               # to stop later
```

Then register it with Claude Code. From your project root (`~/LLM_Wiki`):

```bash
claude mcp add --transport http qmd-wiki http://localhost:8181/mcp
```

Verify inside a Claude Code session with `/mcp` — you should see the qmd tools
(search, get, status) listed. Now Claude Code can search the wiki natively
during QUERY and LINT instead of brute-force reading.

> Offline note: the daemon and all search run fully local once models are
> cached. The only online dependency was the initial install + first model
> download. This is exactly your "pre-digested wiki, usable offline" goal —
> when you're on a plane, Claude Code may be unavailable, but `qmd search`
> from the CLI still answers against the wiki you built.

---

## 5. Suggested CLAUDE.md additions

Two small schema edits make the search layer first-class. Add under the
relevant workflows:

**To the INGEST workflow (new final step):**
> 8. **Re-index for search**: after writing pages, run `qmd update && qmd embed`
>    so the new content is searchable.

**To the QUERY workflow (replace step 1):**
> 1. **Search** the wiki with `qmd search "<the question>" --json` to find the
>    most relevant pages, then read them. Fall back to reading `index.md`
>    directly if qmd is unavailable.

---

## 6. Daily-driver convenience (optional)

Add to your shell rc so the daemon is always up:

```bash
# ~/.zshrc
qmd status >/dev/null 2>&1 || qmd mcp --http --daemon >/dev/null 2>&1
alias wsearch='qmd search'
```
