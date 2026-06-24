#!/usr/bin/env bash
# Render fixtures through the repo md2pdf and assert on the output.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
MD2PDF="$HERE/../md2pdf"
FIX="$HERE/fixtures"
BUILD="$HERE/build"
rm -rf "$BUILD"; mkdir -p "$BUILD"
fails=0

pass() { printf 'PASS: %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1"; fails=$((fails + 1)); }

render() {  # render <name>: copy fixture into build dir, render, capture stderr
    cp "$FIX/$1.md" "$BUILD/$1.md"
    bash "$MD2PDF" "$BUILD/$1.md" >/dev/null 2>"$BUILD/$1.err"
}
pdftext() { pdftotext "$BUILD/$1.pdf" - 2>/dev/null; }

assert_builds() {
    [ -s "$BUILD/$1.pdf" ] && pass "$1: PDF produced" || fail "$1: no PDF produced"
}
assert_no_missing_char() {
    if grep -q "Missing character" "$BUILD/$1.err"; then
        fail "$1: missing-character warnings present"
    else
        pass "$1: no missing-character warnings"
    fi
}
assert_text_contains() {  # assert_text_contains <name> <literal-string>
    if pdftext "$1" | grep -qF -- "$2"; then
        pass "$1: text contains '$2'"
    else
        fail "$1: text MISSING '$2'"
    fi
}

# --- dollars: $ must render literally, quotes must be proper curly pairs ---
render dollars
assert_builds dollars
assert_text_contains dollars '$29,708/month'
assert_text_contains dollars '~$30M'
assert_text_contains dollars $'\u201cPress\u201d'

# --- glyphs: math/symbol Unicode must render with no missing-char warnings ---
render glyphs
assert_builds glyphs
assert_no_missing_char glyphs

# --- emoji: color emoji must render with no missing-char warnings ---
render emoji
assert_builds emoji
assert_no_missing_char emoji

# --- table: narrow date column must hold full dates on one line ---
render table
assert_builds table
assert_text_contains table '2026-06-11'

# TASKS APPEND ABOVE THIS LINE

# --- summary ---
if [ "$fails" -ne 0 ]; then
    printf '\nFAILED (%d)\n' "$fails"
    exit 1
fi
printf '\nALL PASSED\n'
