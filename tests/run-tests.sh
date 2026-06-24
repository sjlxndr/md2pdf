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
assert_min_col_fraction() {  # <fixture> <col-index, 1-based> <min-fraction>
    local name="$1" idx="$2" min="$3"
    local filter="$BUILD/$name.filter.lua"
    # Extract the embedded Lua table filter from md2pdf (between the LUAEOF markers).
    sed -n "/<<'LUAEOF'\$/,/^LUAEOF\$/p" "$MD2PDF" | sed '1d;$d' > "$filter"
    if [ ! -s "$filter" ]; then fail "$name: could not extract table filter from md2pdf"; return; fi
    local frac
    frac="$(pandoc "$FIX/$name.md" -t latex --lua-filter="$filter" \
            | awk '/\\begin\{longtable\}/{f=1} f' \
            | grep -oE '\\real\{[0-9.]+\}' | sed -n "${idx}p" | tr -cd '0-9.')"
    if [ -z "$frac" ]; then fail "$name: no column-$idx width fraction emitted"; return; fi
    if awk "BEGIN{exit !($frac >= $min)}"; then
        pass "$name: column $idx width fraction $frac >= $min"
    else
        fail "$name: column $idx width fraction $frac < $min"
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

# --- table: the date column must get a sane share of width, not be starved
# (deterministic colspec-fraction check; rendered-text checks don't discriminate
# because pdftotext reflows columns) ---
render table
assert_builds table
assert_min_col_fraction table 1 0.15

# --- preflight: must check lualatex, must NOT mention xelatex/newunicodechar ---
SANDBOX="$BUILD/nolualatex"; mkdir -p "$SANDBOX"
for c in bash sed cat basename printf cut grep fc-list kpsewhich pandoc; do
    ln -sf "$(command -v "$c")" "$SANDBOX/$c" 2>/dev/null
done
pf_out="$(PATH="$SANDBOX" bash "$MD2PDF" "$FIX/dollars.md" 2>&1)"
if printf '%s' "$pf_out" | grep -q "lualatex"; then
    pass "preflight: reports missing lualatex"
else
    fail "preflight: did not report missing lualatex"
fi
if printf '%s' "$pf_out" | grep -qiE "xelatex|newunicodechar"; then
    fail "preflight: still references xelatex/newunicodechar"
else
    pass "preflight: no stale xelatex/newunicodechar references"
fi

# TASKS APPEND ABOVE THIS LINE

# --- summary ---
if [ "$fails" -ne 0 ]; then
    printf '\nFAILED (%d)\n' "$fails"
    exit 1
fi
printf '\nALL PASSED\n'
