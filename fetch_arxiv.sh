#!/usr/bin/env bash
# fetch_arxiv.sh — Download an arXiv paper (PDF + LaTeX source) in parallel
#
# Usage:
#   ./fetch_arxiv.sh <arxiv-id> [subdir] [--version vN]
#
#   <arxiv-id>   bare ID (2604.24152), versioned (2604.24152v1), or full arXiv URL
#   [subdir]     destination under raw/ (e.g. FCC-Physics, ML).
#                Prompted interactively if omitted.
#   --version vN pin to a specific version (e.g. --version v2); overrides any
#                version embedded in the ID; without this flag, latest is fetched
#
# Examples:
#   ./fetch_arxiv.sh 2604.24152 FCC-Physics
#   ./fetch_arxiv.sh https://arxiv.org/abs/1706.03762 ML
#   ./fetch_arxiv.sh 2604.24152 FCC-Physics --version v1

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RAW_DIR="$SCRIPT_DIR/raw"
UA="LLM-Wiki-downloader/1.0 (personal research archive)"

# ── Argument parsing ──────────────────────────────────────────────────────────

usage() {
    echo "Usage: $0 <arxiv-id> [subdir] [--version vN]"
    exit 1
}

[[ $# -lt 1 ]] && usage

INPUT_ID=""; SUBDIR=""; VERSION_OVERRIDE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version) shift; VERSION_OVERRIDE="$1" ;;
        --help|-h) usage ;;
        *)
            if   [[ -z "$INPUT_ID" ]]; then INPUT_ID="$1"
            elif [[ -z "$SUBDIR"   ]]; then SUBDIR="$1"
            else usage
            fi ;;
    esac
    shift
done

# Strip arXiv URL prefixes
INPUT_ID="${INPUT_ID#https://arxiv.org/abs/}"
INPUT_ID="${INPUT_ID#http://arxiv.org/abs/}"
INPUT_ID="${INPUT_ID#https://arxiv.org/pdf/}"
INPUT_ID="${INPUT_ID%.pdf}"

# Split base ID and any embedded version
if [[ "$INPUT_ID" =~ ^([0-9]{4}\.[0-9]{4,5})(v[0-9]+)?$ ]]; then
    BASE_ID="${BASH_REMATCH[1]}"
    ID_VERSION="${BASH_REMATCH[2]:-}"
else
    echo "ERROR: '$INPUT_ID' is not a recognised arXiv ID (expected NNNN.NNNNN or NNNN.NNNNNvN)"
    exit 1
fi

[[ -n "$VERSION_OVERRIDE" ]] && ID_VERSION="$VERSION_OVERRIDE"

# ── Resolve metadata via arXiv API ────────────────────────────────────────────

printf "Querying arXiv API for %s … " "$BASE_ID"
API=$(curl -sL "https://export.arxiv.org/api/query?id_list=${BASE_ID}")

# Isolate the <entry> block (everything between first <entry> and </entry>)
ENTRY=$(echo "$API" | sed -n '/<entry>/,/<\/entry>/p')

if [[ -z "$ENTRY" ]]; then
    echo ""
    echo "ERROR: arXiv API returned no entry for '${BASE_ID}'. Check the ID."
    exit 1
fi

# Latest version from <id>http://arxiv.org/abs/NNNN.NNNNNvK</id>
LATEST_VERSION=$(echo "$ENTRY" \
    | grep -oE "abs/${BASE_ID}v[0-9]+" \
    | grep -oE 'v[0-9]+$' | head -1)

[[ -z "$ID_VERSION" ]] && ID_VERSION="$LATEST_VERSION"
FULL_ID="${BASE_ID}${ID_VERSION}"

# Title (may contain LaTeX math — displayed as-is)
TITLE=$(echo "$ENTRY" | grep '<title>' \
    | sed 's/.*<title>//;s/<\/title>.*//' | sed 's/^ *//' | head -1)

# Authors
FIRST_AUTHOR=$(echo "$ENTRY" | grep '<name>' | head -1 \
    | sed 's/.*<name>//;s/<\/name>.*//' | sed 's/^ *//')
SECOND_AUTHOR=$(echo "$ENTRY" | grep '<name>' | sed -n '2p' \
    | sed 's/.*<name>//;s/<\/name>.*//' | sed 's/^ *//')
N_AUTH=$(echo "$ENTRY" | grep -c '<name>' || true)
if   [[ $N_AUTH -eq 0 ]]; then AUTHOR_STR="(unknown)"
elif [[ $N_AUTH -eq 1 ]]; then AUTHOR_STR="$FIRST_AUTHOR"
elif [[ $N_AUTH -eq 2 ]]; then AUTHOR_STR="$FIRST_AUTHOR and $SECOND_AUTHOR"
else AUTHOR_STR="$FIRST_AUTHOR et al. (${N_AUTH} authors)"
fi

# Category
CATEGORY=$(echo "$ENTRY" | grep 'primary_category' \
    | grep -oE 'term="[^"]*"' | head -1 | sed 's/term="//;s/"//')

echo "OK"
echo ""
echo "  Title   : ${TITLE:0:80}$([[ ${#TITLE} -gt 80 ]] && echo '…')"
echo "  Authors : $AUTHOR_STR"
echo "  Category: $CATEGORY"
printf "  Version : %s" "$FULL_ID"
[[ "$ID_VERSION" != "$LATEST_VERSION" ]] \
    && printf "  ⚠  latest is %s${BASE_ID}${LATEST_VERSION}" || true
echo ""
echo ""

# ── Subdir resolution ─────────────────────────────────────────────────────────

if [[ -z "$SUBDIR" ]]; then
    echo "Available subdirectories under raw/:"
    find "$RAW_DIR" -mindepth 1 -maxdepth 1 -type d -not -name '.*' | sort \
        | while read -r d; do printf "  %s\n" "$(basename "$d")"; done
    echo ""
    read -rp "Destination subdir (created if new): " SUBDIR
    [[ -z "$SUBDIR" ]] && { echo "ERROR: subdir required"; exit 1; }
fi

DEST="$RAW_DIR/$SUBDIR"
mkdir -p "$DEST"

PDF_OUT="$DEST/${FULL_ID}.pdf"
SRC_DIR="$DEST/arXiv-${FULL_ID}"

PDF_SKIP=false; SRC_SKIP=false
[[ -f "$PDF_OUT" ]] && PDF_SKIP=true
[[ -d "$SRC_DIR" ]] && SRC_SKIP=true

if $PDF_SKIP && $SRC_SKIP; then
    echo "Both PDF and source already present in ${DEST#$SCRIPT_DIR/}/ — nothing to do."
    exit 0
fi

# ── Temp files and cleanup trap ───────────────────────────────────────────────

PDF_TMP=$(mktemp /tmp/arxiv_pdf_XXXXXX)
SRC_TMP=$(mktemp /tmp/arxiv_src_XXXXXX)
PDF_CODE=$(mktemp /tmp/arxiv_code_XXXXXX)
SRC_CODE=$(mktemp /tmp/arxiv_code_XXXXXX)

cleanup() { rm -f "$PDF_TMP" "$SRC_TMP" "$PDF_CODE" "$SRC_CODE"; }
trap cleanup EXIT

# ── Parallel downloads ────────────────────────────────────────────────────────

PDF_URL="https://arxiv.org/pdf/${FULL_ID}"
SRC_URL="https://arxiv.org/src/${FULL_ID}"

printf "Downloading:\n"
$PDF_SKIP && echo "  PDF    (skipped — already exists)" \
           || echo "  PDF    $PDF_URL"
$SRC_SKIP && echo "  Source (skipped — already exists)" \
           || echo "  Source $SRC_URL"
echo ""

if ! $PDF_SKIP; then
    ( curl -sL -w "%{http_code}" -H "User-Agent: $UA" "$PDF_URL" \
        -o "$PDF_TMP" > "$PDF_CODE" ) &
    PDF_PID=$!
fi

if ! $SRC_SKIP; then
    ( curl -sL -w "%{http_code}" -H "User-Agent: $UA" "$SRC_URL" \
        -o "$SRC_TMP" > "$SRC_CODE" ) &
    SRC_PID=$!
fi

! $PDF_SKIP && wait $PDF_PID
! $SRC_SKIP && wait $SRC_PID

# ── Handle PDF result ─────────────────────────────────────────────────────────

if $PDF_SKIP; then
    echo "PDF    SKIP  ${PDF_OUT#$SCRIPT_DIR/}"
else
    PDF_HTTP=$(cat "$PDF_CODE")
    if [[ "$PDF_HTTP" == "200" ]] && file -b "$PDF_TMP" | grep -qiE "PDF document"; then
        mv "$PDF_TMP" "$PDF_OUT"
        SIZE=$(du -sh "$PDF_OUT" | cut -f1)
        echo "PDF    OK    ${PDF_OUT#$SCRIPT_DIR/}  ($SIZE)"
    else
        echo "PDF    FAIL  HTTP $PDF_HTTP"
    fi
fi

# ── Handle source result ──────────────────────────────────────────────────────

if $SRC_SKIP; then
    echo "Source SKIP  ${SRC_DIR#$SCRIPT_DIR/}"
else
    SRC_HTTP=$(cat "$SRC_CODE")
    SRC_TYPE=$(file -b "$SRC_TMP" 2>/dev/null || echo "unknown")

    if [[ "$SRC_HTTP" == "200" ]] \
       && echo "$SRC_TYPE" | grep -qiE "gzip compressed|POSIX tar|tar archive"; then
        mkdir -p "$SRC_DIR"
        if tar -xzf "$SRC_TMP" -C "$SRC_DIR" 2>/dev/null || \
           tar -xf  "$SRC_TMP" -C "$SRC_DIR" 2>/dev/null; then
            N_FILES=$(find "$SRC_DIR" -type f | wc -l | tr -d ' ')
            N_TEX=$(find "$SRC_DIR" -name "*.tex" | wc -l | tr -d ' ')
            echo "Source OK    ${SRC_DIR#$SCRIPT_DIR/}  ($N_FILES files, $N_TEX .tex)"
        else
            echo "Source FAIL  extraction error"
            rm -rf "$SRC_DIR"
        fi
    elif echo "$SRC_TYPE" | grep -qiE "PDF document"; then
        echo "Source NONE  paper submitted as PDF — no TeX source on arXiv"
    elif [[ "$SRC_HTTP" == "200" ]] \
         && echo "$SRC_TYPE" | grep -qiE "TeX|ASCII|ISO-8859"; then
        # Single .tex file (rare, old papers)
        mkdir -p "$SRC_DIR"
        cp "$SRC_TMP" "$SRC_DIR/main.tex"
        echo "Source OK    ${SRC_DIR#$SCRIPT_DIR/}  (single .tex file)"
    else
        echo "Source FAIL  HTTP $SRC_HTTP — ${SRC_TYPE:0:60}"
    fi
fi

echo ""
echo "Done. → ${DEST#$SCRIPT_DIR/}/"
