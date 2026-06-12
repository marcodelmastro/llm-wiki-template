#!/usr/bin/env bash
# Download arXiv LaTeX sources for all arXiv papers found under raw/.
# Extracts each tarball into a directory alongside the corresponding PDF:
#   raw/FCC-Physics/2604.24152v1.pdf  ->  raw/FCC-Physics/arXiv-2604.24152v1/
#
# Usage:
#   ./download_arxiv_sources.sh              # download all missing sources
#   ./download_arxiv_sources.sh --dry-run    # preview without downloading
#
# arXiv asks for >=3 seconds between requests; the script respects this.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RAW_DIR="$SCRIPT_DIR/raw"
DRY_RUN=false
SLEEP_SEC=3

[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=true

found=0; downloaded=0; skipped=0; no_source=0; failed=0

while IFS= read -r pdf; do
    filename="$(basename "$pdf")"
    dir="$(dirname "$pdf")"

    # Match new-format arXiv IDs: NNNN.NNNNNvN.pdf or NNNN.NNNN.pdf
    if [[ "$filename" =~ ^([0-9]{4}\.[0-9]{4,5})(v[0-9]+)?\.pdf$ ]]; then
        base_id="${BASH_REMATCH[1]}"
        version="${BASH_REMATCH[2]:-}"
        full_id="${base_id}${version}"
        ((found++))

        out_dir="${dir}/arXiv-${full_id}"

        if [[ -d "$out_dir" ]]; then
            printf "SKIP  %-22s  (already at %s)\n" "$full_id" "${out_dir#$SCRIPT_DIR/}"
            ((skipped++))
            continue
        fi

        src_url="https://arxiv.org/src/${full_id}"
        printf "FETCH %-22s  %s\n" "$full_id" "${out_dir#$SCRIPT_DIR/}"

        if $DRY_RUN; then
            echo "      [dry-run] $src_url"
            continue
        fi

        tmp="$(mktemp /tmp/arxiv_src_XXXXXX)"

        http_code=$(curl -sL -w "%{http_code}" \
            -H "User-Agent: LLM-Wiki-downloader/1.0 (personal research archive)" \
            "$src_url" -o "$tmp")

        if [[ "$http_code" != "200" ]]; then
            printf "      FAIL  HTTP %s\n" "$http_code"
            rm -f "$tmp"
            ((failed++))
            sleep "$SLEEP_SEC"
            continue
        fi

        filetype="$(file -b "$tmp")"

        if echo "$filetype" | grep -qiE "gzip compressed|POSIX tar|tar archive"; then
            mkdir -p "$out_dir"
            if tar -xzf "$tmp" -C "$out_dir" 2>/dev/null || \
               tar -xf  "$tmp" -C "$out_dir" 2>/dev/null; then
                n="$(find "$out_dir" -type f | wc -l | tr -d ' ')"
                printf "      OK    %s files extracted\n" "$n"
                ((downloaded++))
            else
                printf "      FAIL  extraction error\n"
                rm -rf "$out_dir"
                ((failed++))
            fi
        elif echo "$filetype" | grep -qiE "PDF document"; then
            printf "      SKIP  source is a PDF (paper submitted without TeX source)\n"
            ((no_source++))
        else
            printf "      FAIL  unexpected response: %s\n" "$filetype"
            ((failed++))
        fi

        rm -f "$tmp"
        sleep "$SLEEP_SEC"
    fi

done < <(find "$RAW_DIR" -name "*.pdf" -not -path "*/arXiv-*" | sort)

echo ""
echo "Summary: ${found} arXiv PDFs | ${downloaded} downloaded | ${skipped} already present | ${no_source} PDF-only (no TeX) | ${failed} errors"
