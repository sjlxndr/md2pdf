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

# --- --sans: opt-in Carlito body font ---
render_sans() {  # render <name> through md2pdf --sans into <name>-sans.pdf
    cp "$FIX/$1.md" "$BUILD/$1-sans.md"
    bash "$MD2PDF" --sans "$BUILD/$1-sans.md" >/dev/null 2>"$BUILD/$1-sans.err"
}
assert_pdf_font() {  # <pdf stem in build> <font name substring>
    if pdffonts "$BUILD/$1.pdf" 2>/dev/null | grep -qi -- "$2"; then
        pass "$1: PDF embeds font matching '$2'"
    else
        fail "$1: PDF embeds NO font matching '$2'"
    fi
}
assert_pdf_no_font() {  # <pdf stem in build> <font name substring>
    if pdffonts "$BUILD/$1.pdf" 2>/dev/null | grep -qi -- "$2"; then
        fail "$1: PDF unexpectedly embeds font matching '$2'"
    else
        pass "$1: PDF embeds no font matching '$2'"
    fi
}

render_sans dollars
assert_builds dollars-sans
assert_pdf_font dollars-sans Carlito
assert_pdf_no_font dollars-sans LMRoman

# default body stays Latin Modern, never Carlito (regression guard)
assert_pdf_font dollars LMRoman
assert_pdf_no_font dollars Carlito

# unknown flag is rejected with usage, not treated as a filename
bogus_out="$(bash "$MD2PDF" --bogus "$FIX/dollars.md" 2>&1)"; bogus_rc=$?
if [ "$bogus_rc" -ne 0 ] && printf '%s' "$bogus_out" | grep -qi "usage"; then
    pass "unknown flag: rejected with usage, non-zero exit"
else
    fail "unknown flag: not rejected (rc=$bogus_rc)"
fi

# preflight checks Carlito only under --sans
REALFCLIST="$(command -v fc-list)"
NOCARLITO="$BUILD/nocarlito"; mkdir -p "$NOCARLITO"
cat > "$NOCARLITO/fc-list" <<EOF
#!/bin/bash
"$REALFCLIST" "\$@" | grep -vi carlito
EOF
chmod +x "$NOCARLITO/fc-list"
cp "$FIX/dollars.md" "$BUILD/nc-default.md"
nc_def="$(PATH="$NOCARLITO:$PATH" bash "$MD2PDF" "$BUILD/nc-default.md" 2>&1)"
if printf '%s' "$nc_def" | grep -qi "carlito"; then
    fail "preflight: default run wrongly requires Carlito"
else
    pass "preflight: default run does not require Carlito"
fi
nc_sans="$(PATH="$NOCARLITO:$PATH" bash "$MD2PDF" --sans "$BUILD/nc-default.md" 2>&1)"
if printf '%s' "$nc_sans" | grep -qi "carlito"; then
    pass "preflight: --sans reports missing Carlito"
else
    fail "preflight: --sans did not report missing Carlito"
fi

# --sans also left-justifies (ragged right); the directive must be coupled to the
# --sans branch only, never emitted unconditionally. (Justification leaves no
# clean non-flaky signal in extracted PDF text, so this is a source-level
# coupling check in the style of the preflight/filter inspections above; the
# directive's validity as LaTeX is covered by the dollars-sans build passing.)
align_block="$(awk '/\$USE_SANS" -eq 1/{f=1} f{print} f&&/^fi$/{exit}' "$MD2PDF")"
sans_branch="$(printf '%s\n' "$align_block" | sed -n '/-eq 1/,/^else$/p')"
def_branch="$(printf '%s\n' "$align_block" | sed -n '/^else$/,/^fi$/p')"
if printf '%s' "$sans_branch" | grep -q 'raggedright' \
   && ! printf '%s' "$def_branch" | grep -q 'raggedright'; then
    pass "--sans: ragged-right coupled to --sans branch only"
else
    fail "--sans: ragged-right not coupled to --sans branch only"
fi

# --- --no-filename: suppress the source filename in the page header ---
# Unique render names so the header string can't collide with fixture body text.
cp "$FIX/dollars.md" "$BUILD/hdrshow.md"
bash "$MD2PDF" "$BUILD/hdrshow.md" >/dev/null 2>&1
assert_builds hdrshow
assert_text_contains hdrshow 'hdrshow.md'

cp "$FIX/dollars.md" "$BUILD/hdrhide.md"
bash "$MD2PDF" --no-filename "$BUILD/hdrhide.md" >/dev/null 2>&1
assert_builds hdrhide
if pdftext hdrhide | grep -qF 'hdrhide.md'; then
    fail "hdrhide: --no-filename still shows filename in header"
else
    pass "hdrhide: --no-filename removes filename from header"
fi

# --- --narrow-margin: 0.75in margins instead of 1in ---
# The left text edge sits at the left margin: ~72pt at 1in, ~54pt at .75in.
left_edge() {  # minimum word xMin in a built PDF, in points
    pdftotext -bbox "$BUILD/$1.pdf" - 2>/dev/null \
        | grep -oE 'xMin="[0-9.]+"' | grep -oE '[0-9.]+' | sort -n | head -1
}
cp "$FIX/dollars.md" "$BUILD/marg-def.md"
cp "$FIX/dollars.md" "$BUILD/marg-narrow.md"
bash "$MD2PDF" "$BUILD/marg-def.md" >/dev/null 2>&1
bash "$MD2PDF" --narrow-margin "$BUILD/marg-narrow.md" >/dev/null 2>&1
assert_builds marg-def
assert_builds marg-narrow
md_def="$(left_edge marg-def)"; md_narrow="$(left_edge marg-narrow)"
if [ -n "$md_def" ] && [ -n "$md_narrow" ] && awk "BEGIN{exit !($md_def - $md_narrow > 10)}"; then
    pass "narrow-margin: left edge moved toward page edge ($md_def -> $md_narrow pt)"
else
    fail "narrow-margin: left edge not narrowed (def=$md_def narrow=$md_narrow)"
fi

# --- --paper SIZE / --landscape: page size and orientation ---
# pdfinfo reports the page box directly: an exact, non-flaky signal, unlike the
# edge measurement the margin tests have to use.
page_dims() {  # page_dims <pdf stem in build> -> "W H" in points
    pdfinfo "$BUILD/$1.pdf" 2>/dev/null | awk '/^Page size:/{print $3, $5}'
}
assert_page_size() {  # <stem> <expected-w> <expected-h> <tolerance-pts> <label>
    local stem="$1" ew="$2" eh="$3" tol="$4" label="$5" dims w h
    dims="$(page_dims "$stem")"
    w="${dims%% *}"; h="${dims##* }"
    if [ -z "$w" ] || [ -z "$h" ]; then
        fail "$label: no page size read from $stem.pdf"; return
    fi
    if awk "BEGIN{exit !(($w-$ew)<=$tol && ($ew-$w)<=$tol && ($h-$eh)<=$tol && ($eh-$h)<=$tol)}"; then
        pass "$label: page ${w}x${h} pts"
    else
        fail "$label: page ${w}x${h} pts, expected ${ew}x${eh} (tol ${tol}pt)"
    fi
}
render_as() {  # render_as <stem> <flags...>: dollars fixture -> <stem>.pdf with flags
    local stem="$1"; shift
    cp "$FIX/dollars.md" "$BUILD/$stem.md"
    bash "$MD2PDF" "$@" "$BUILD/$stem.md" >/dev/null 2>"$BUILD/$stem.err"
}

# default is US Letter and stays that way (regression guard on the default)
render_as psz-def
assert_builds psz-def
assert_page_size psz-def 612 792 1 "paper-default: letter"

render_as psz-legal --paper legal
assert_builds psz-legal
assert_page_size psz-legal 612 1008 1 "paper-legal"

# a4 is defined in millimetres, hence the tolerance
render_as psz-a4 --paper a4
assert_builds psz-a4
assert_page_size psz-a4 595.28 841.89 1 "paper-a4"

render_as psz-land --landscape
assert_builds psz-land
assert_page_size psz-land 792 612 1 "landscape: letter rotated"

render_as psz-legal-land --paper legal --landscape
assert_builds psz-legal-land
assert_page_size psz-legal-land 1008 612 1 "paper-legal + landscape"

render_as psz-eq --paper=legal
assert_builds psz-eq
assert_page_size psz-eq 612 1008 1 "paper: --paper=legal equals form"

render_as psz-case --paper LEGAL
assert_builds psz-case
assert_page_size psz-case 612 1008 1 "paper: uppercase value accepted"

# repeated --paper: last occurrence wins
render_as psz-rep --paper legal --paper a4
assert_builds psz-rep
assert_page_size psz-rep 595.28 841.89 1 "paper: repeated flag, last wins"

# composes with --narrow-margin: legal page height AND the narrowed left edge
render_as psz-narrow --paper legal --narrow-margin
assert_builds psz-narrow
assert_page_size psz-narrow 612 1008 1 "paper-legal + narrow-margin: page size"
pn_edge="$(left_edge psz-narrow)"
if [ -n "$pn_edge" ] && awk "BEGIN{exit !(($pn_edge-54)<=2 && (54-$pn_edge)<=2)}"; then
    pass "paper-legal + narrow-margin: left edge $pn_edge pt (54 +/-2)"
else
    fail "paper-legal + narrow-margin: left edge '$pn_edge' pt, expected 54 +/-2"
fi

# An unrecognized size must draw md2pdf's own rejection, naming the offending
# value. Matching that whole phrase is what discriminates: the pre-implementation
# state reports --paper as the unknown option and never sees the value, and a
# LaTeX-level failure further downstream does not produce this wording either.
cp "$FIX/dollars.md" "$BUILD/psz-bad.md"
bad_out="$(bash "$MD2PDF" --paper quarto "$BUILD/psz-bad.md" 2>&1)"; bad_rc=$?
if [ "$bad_rc" -ne 0 ] && printf '%s' "$bad_out" | grep -qF 'unknown paper size: quarto' \
   && [ ! -f "$BUILD/psz-bad.pdf" ]; then
    pass "paper: unknown size rejected, error names the value, no PDF"
else
    fail "paper: unknown size not properly rejected (rc=$bad_rc)"
fi

# Near-misses matter more than 'quarto' does: these differ from a valid name by
# one character, so they catch a range accidentally widened (a[0-6] -> a[0-9]),
# which the obviously-bogus case above cannot.
#
# The message must be md2pdf's OWN rejection, not merely a non-zero exit. A
# widened range hands 'a7' through as 'a7paper' and LaTeX dies on it instead:
# non-zero, no PDF, and the text 'a7' sitting in the crash output. Grepping for
# the value alone would call that a pass and prove nothing.
for badsize in a7 c7 b7j ansif letterpaper; do
    cp "$FIX/dollars.md" "$BUILD/psz-near.md"
    rm -f "$BUILD/psz-near.pdf"
    near_out="$(bash "$MD2PDF" --paper "$badsize" "$BUILD/psz-near.md" 2>&1)"; near_rc=$?
    if [ "$near_rc" -ne 0 ] \
       && printf '%s' "$near_out" | grep -qF "unknown paper size: $badsize" \
       && [ ! -f "$BUILD/psz-near.pdf" ]; then
        pass "paper: near-miss size '$badsize' rejected by md2pdf itself"
    else
        fail "paper: near-miss size '$badsize' NOT rejected by md2pdf (rc=$near_rc)"
    fi
done

# A missing value must say the flag needs one, again so the assertion cannot be
# satisfied by the generic unknown-option error.
noval_out="$(bash "$MD2PDF" --paper 2>&1)"; noval_rc=$?
if [ "$noval_rc" -ne 0 ] && printf '%s' "$noval_out" | grep -qi 'requires'; then
    pass "paper: bare --paper reports a missing size value"
else
    fail "paper: bare --paper did not report a missing value (rc=$noval_rc)"
fi
cp "$FIX/dollars.md" "$BUILD/psz-noval.md"
nv2_out="$(bash "$MD2PDF" --paper --sans "$BUILD/psz-noval.md" 2>&1)"; nv2_rc=$?
if [ "$nv2_rc" -ne 0 ] && printf '%s' "$nv2_out" | grep -qi 'requires' \
   && [ ! -f "$BUILD/psz-noval.pdf" ]; then
    pass "paper: --paper followed by a flag reports a missing value, no PDF"
else
    fail "paper: --paper followed by a flag not rejected (rc=$nv2_rc)"
fi

# usage line and README must document both flags
usage_out="$(bash "$MD2PDF" 2>&1)"
if printf '%s' "$usage_out" | grep -q -- '--paper' \
   && printf '%s' "$usage_out" | grep -q -- '--landscape'; then
    pass "paper/landscape: usage line names both flags"
else
    fail "paper/landscape: usage line does not name both flags"
fi
if grep -q -- '--paper' "$HERE/../README.md" \
   && grep -q -- '--landscape' "$HERE/../README.md" \
   && grep -q -- 'legal' "$HERE/../README.md"; then
    pass "paper/landscape: README documents both flags and size names"
else
    fail "paper/landscape: README does not document both flags"
fi

# set_paper has four size-matching case arms besides its error arm; the
# assertions above reach only two (letter|legal|executive, and a|b|c, with the
# error arm covered by the unknown-size check). These reach the remaining two, and
# with them the second of the mapping's two shapes: 'screen' and the JIS 'b<n>j'
# names are used verbatim where every other size gets a 'paper' suffix.
render_as psz-screen --paper screen
assert_builds psz-screen
assert_page_size psz-screen 637.80 510.24 1 "paper-screen: no-suffix mapping"

render_as psz-b5j --paper b5j
assert_builds psz-b5j
assert_page_size psz-b5j 515.91 728.50 1 "paper-b5j: JIS no-suffix mapping"

render_as psz-ansib --paper ansib
assert_builds psz-ansib
assert_page_size psz-ansib 792 1224 1 "paper-ansib: ansi mapping"

# TASKS APPEND ABOVE THIS LINE

# --- summary ---
if [ "$fails" -ne 0 ]; then
    printf '\nFAILED (%d)\n' "$fails"
    exit 1
fi
printf '\nALL PASSED\n'
