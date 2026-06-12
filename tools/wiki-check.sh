#!/usr/bin/env bash
# wiki-check — run the mechanical lint, then refresh the qmd search index.
# Read-only on wiki/ except for the optional lint report. Safe to run anytime.
#
# Usage: wiki-check [WIKI_ROOT]   (defaults to the parent of this script's tools/ dir)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WIKI_ROOT="${1:-$(dirname "$SCRIPT_DIR")}"

echo "==> Mechanical lint (root: $WIKI_ROOT)"
python3 "$SCRIPT_DIR/wiki_lint.py" "$WIKI_ROOT"

echo
echo "==> Refreshing qmd search index"
if command -v qmd >/dev/null 2>&1; then
  ( cd "$WIKI_ROOT" && qmd update && qmd embed )
  echo "    index refreshed"
else
  echo "    qmd not installed — skipping (see tools/qmd_setup.md)"
fi

echo
echo "Done. Mechanical issues above are deterministic; run a Claude Code LINT"
echo "pass for the semantic checks (contradictions, stale claims, synthesis)."
