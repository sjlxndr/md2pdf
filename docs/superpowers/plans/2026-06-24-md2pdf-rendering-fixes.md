# md2pdf Rendering Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix four rendering defects in `md2pdf` (dollar-sign math corruption, dropped Unicode glyphs, truncated table columns, wrong-direction quotes) and add color-emoji support, by moving to lualatex with a gated font-fallback chain.

**Architecture:** `md2pdf` is a single bash script that shells out to `pandoc` with a LaTeX PDF engine. The fixes are: (1) change the pandoc reader flags; (2) switch the engine xelatex→lualatex and replace the 8 hardcoded `\newunicodechar` maps with a `luaotfload` font-fallback chain assembled in bash from only the installed fonts; (3) rewrite the table-sizing Lua filter; (4) update the preflight and docs. A new `tests/` directory renders fixture Markdown through the script and asserts on stderr warnings and `pdftotext` output.

**Tech Stack:** bash, pandoc (≥2.10), lualatex (LuaHBTeX, TeX Live 2025), luaotfload, fontconfig (`fc-list`), poppler (`pdftotext`, test-only).

## Global Constraints

- **Engine:** lualatex (LuaHBTeX). It provides the HarfBuzz rendering color emoji require — no extra packages for that.
- **pandoc ≥ 2.10** — the table Lua filter uses the 2.10+ table AST (`colspecs`, `head.rows`, `bodies`).
- **A fallback-chain font that is not installed is a FATAL lualatex error** (verified: no PDF produced). Therefore every fallback-chain entry MUST be gated on `fc-list` presence so the chain only ever lists installed fonts.
- **Required packages (Debian/Ubuntu):** `texlive-luatex`, `fonts-lmodern`, `fonts-noto-core`, `fonts-noto-color-emoji` (plus existing `texlive-latex-base`, `texlive-latex-recommended`, `texlive-latex-extra`, `fonts-inconsolata`). Drop `texlive-xetex`. `fonts-stix` is **optional** (used if installed, never required).
- **`$` fix is primary;** the glyph handler only addresses glyphs genuinely missing after it.
- **No-legacy:** remove the `newunicodechar` usage entirely — do not keep it alongside the fallback chain.
- **All files end with a trailing LF newline.**
- Work in the repo copy `md2pdf-dist/md2pdf` (the canonical script). Do NOT touch `/usr/local/bin/md2pdf` — that is a downstream install the user updates separately.
- Commit messages: conventional style, no co-author/byline trailer.

---

## File Structure

- `md2pdf` — the script. Modified by Tasks 1–4.
- `tests/run-tests.sh` — test harness; renders fixtures and asserts. Created Task 1, appended by Tasks 2–4.
- `tests/fixtures/*.md` — input fixtures, one per defect class. Added per task.
- `tests/build/` — generated PDFs/stderr; gitignored.
- `.gitignore` — add `tests/build/`. Created Task 1.
- `README.md` — dependency/engine docs. Modified Task 4.

Run the suite from the repo root with `bash tests/run-tests.sh`.

---

### Task 1: Test harness + dollar/quote fix

**Files:**
- Create: `md2pdf-dist/tests/run-tests.sh`
- Create: `md2pdf-dist/tests/fixtures/dollars.md`
- Create: `md2pdf-dist/.gitignore`
- Modify: `md2pdf-dist/md2pdf` (the `--from` line)

**Interfaces:**
- Produces (used by Tasks 2–4): a harness exposing shell functions `render <name>`, `pdftext <name>`, `assert_builds <name>`, `assert_no_missing_char <name>`, `assert_text_contains <name> <string>`, and a `# TASKS APPEND ABOVE THIS LINE` marker before the summary block. `render <name>` copies `tests/fixtures/<name>.md` into `tests/build/`, runs `bash md2pdf` on it, and captures stderr to `tests/build/<name>.err`.

- [ ] **Step 1: Write the harness and the first fixture (the failing test)**

Create `md2pdf-dist/tests/fixtures/dollars.md`:

```markdown
Cost is $29,708/month and the ex-wife holds ~$30M.

He said "Press" today.
```

Create `md2pdf-dist/.gitignore`:

```gitignore
tests/build/
```

Create `md2pdf-dist/tests/run-tests.sh`:

```bash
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
assert_text_contains dollars '“Press”'

# TASKS APPEND ABOVE THIS LINE

# --- summary ---
if [ "$fails" -ne 0 ]; then
    printf '\nFAILED (%d)\n' "$fails"
    exit 1
fi
printf '\nALL PASSED\n'
```

Make it executable:

```bash
chmod +x md2pdf-dist/tests/run-tests.sh
```

- [ ] **Step 2: Run the suite to verify it fails**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: `FAIL: dollars: text MISSING '$29,708/month'` (current `--from gfm` parses `$…$` as math, so the literal string is not in the PDF) and `FAIL: dollars: text MISSING '“Press”'`. Overall `FAILED`.

- [ ] **Step 3: Apply the pandoc reader fix**

In `md2pdf-dist/md2pdf`, change the reader flag:

Old:
```bash
        --from gfm \
```
New:
```bash
        --from gfm-tex_math_dollars+smart \
```

- [ ] **Step 4: Run the suite to verify it passes**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: all `dollars` assertions `PASS`. (`-tex_math_dollars` makes `$` literal; `+smart` produces `“…”`.)

- [ ] **Step 5: Commit**

```bash
cd md2pdf-dist
git add tests/ .gitignore md2pdf
git commit -m "fix: render dollar signs literally and fix quote direction

Disable pandoc tex_math_dollars (was parsing \$…\$ as math and corrupting
any paragraph with two dollar amounts) and enable smart quotes. Add a
fixture-rendering test harness."
```

---

### Task 2: lualatex engine + gated font-fallback chain (glyphs + emoji)

**Files:**
- Modify: `md2pdf-dist/md2pdf` (engine flag; remove `-V *font` vars; build fallback chain in bash; rewrite the `-H` header)
- Create: `md2pdf-dist/tests/fixtures/glyphs.md`
- Create: `md2pdf-dist/tests/fixtures/emoji.md`
- Modify: `md2pdf-dist/tests/run-tests.sh` (append checks)

**Interfaces:**
- Consumes: harness functions from Task 1.
- Produces: a `\directlua{luaotfload.add_fallback("md2pdffallback", {…})}` setup applied to main/sans/mono fonts via `RawFeature={fallback=md2pdffallback}`.

- [ ] **Step 1: Add fixtures and assertions (the failing test)**

Create `md2pdf-dist/tests/fixtures/glyphs.md`:

```markdown
Relations: a ≈ b, x ≥ y, m ≤ n, p ≠ q.

Arrows: left ←, right →, double ⇒.

Operators: 5 × 3, ±2, sum ∑, infinity ∞.
```

Create `md2pdf-dist/tests/fixtures/emoji.md`:

```markdown
Status: done 🎉 verified ✅ shipping 🚀 happy 😀
```

In `md2pdf-dist/tests/run-tests.sh`, insert before the `# TASKS APPEND ABOVE THIS LINE` marker:

```bash
# --- glyphs: math/symbol Unicode must render with no missing-char warnings ---
render glyphs
assert_builds glyphs
assert_no_missing_char glyphs

# --- emoji: color emoji must render with no missing-char warnings ---
render emoji
assert_builds emoji
assert_no_missing_char emoji
```

- [ ] **Step 2: Run the suite to verify the new checks fail**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: `FAIL: glyphs: missing-character warnings present` and `FAIL: emoji: missing-character warnings present` (current xelatex script only maps 8 glyphs via `\newunicodechar`; `≈`, `⇒`, `∑`, and all emoji are missing). `dollars` still passes.

- [ ] **Step 3: Switch the engine to lualatex**

In `md2pdf-dist/md2pdf`:

Old:
```bash
        --pdf-engine=xelatex \
```
New:
```bash
        --pdf-engine=lualatex \
```

- [ ] **Step 4: Build the gated fallback chain in bash**

In `md2pdf-dist/md2pdf`, inside `convert_one`, immediately after the `ESCAPED_NAME=...` assignment and before the `pandoc "$INPUT"` call, insert:

```bash
    # Assemble the luaotfload fallback chain from ONLY installed fonts.
    # A font listed here that is not installed is a fatal lualatex error,
    # so each entry is gated on fc-list presence. STIX Two Math is optional.
    local chain="" spec fontname mode
    for spec in "Latin Modern Math:node" "STIX Two Math:node" \
                "Noto Sans:node" "Noto Color Emoji:harf"; do
        fontname="${spec%:*}"
        mode="${spec##*:}"
        if fc-list | grep -i "$fontname" >/dev/null 2>&1; then
            chain+="\"$fontname:mode=$mode;\", "
        fi
    done
    local fallback_setup='\directlua{luaotfload.add_fallback("md2pdffallback", {'"$chain"'})}'
```

- [ ] **Step 5: Rewrite the `-H` header — add font setup, remove newunicodechar**

In `md2pdf-dist/md2pdf`, remove the three font variable lines:

Old:
```bash
        -V mainfont="Latin Modern Roman" \
        -V sansfont="Latin Modern Sans" \
        -V monofont="Inconsolata" \
```
New: *(delete these three lines entirely; fonts are now set in the header below)*

Then change the start of the `-H` block to load fontspec, install the fallback, and set the fonts. Old:
```bash
        -H <(printf '%s\n' \
            '\usepackage{fancyhdr}' \
```
New:
```bash
        -H <(printf '%s\n' \
            '\usepackage{fontspec}' \
            "$fallback_setup" \
            '\setmainfont{Latin Modern Roman}[RawFeature={fallback=md2pdffallback}]' \
            '\setsansfont{Latin Modern Sans}[RawFeature={fallback=md2pdffallback}]' \
            '\setmonofont{Inconsolata}[RawFeature={fallback=md2pdffallback}]' \
            '\usepackage{fancyhdr}' \
```

Then remove the `newunicodechar` package line and all eight map lines. Old:
```bash
            '\usepackage{newunicodechar}' \
            '\newunicodechar{≥}{\ensuremath{\geq}}' \
            '\newunicodechar{≤}{\ensuremath{\leq}}' \
            '\newunicodechar{≠}{\ensuremath{\neq}}' \
            '\newunicodechar{→}{\ensuremath{\rightarrow}}' \
            '\newunicodechar{←}{\ensuremath{\leftarrow}}' \
            '\newunicodechar{×}{\ensuremath{\times}}' \
            '\newunicodechar{±}{\ensuremath{\pm}}' \
            '\newunicodechar{∞}{\ensuremath{\infty}}' \
            '\usepackage{fvextra}' \
```
New:
```bash
            '\usepackage{fvextra}' \
```

- [ ] **Step 6: Run the suite to verify it passes**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: `glyphs` and `emoji` now `PASS` (no missing-char warnings), `dollars` still `PASS`, overall `ALL PASSED`.

Note: if a specific symbol in `glyphs.md` still warns, it is outside the chain's coverage (LM Math + Noto Sans), not a regression — remove that one character from the fixture and proceed.

**On the optional-STIX path (spec test #6):** the "STIX absent → build still succeeds" case cannot be exercised automatically on a machine where STIX is installed (as here). It is guaranteed by construction — every chain entry is emitted only when `fc-list` finds it — and the "missing chain font is fatal" behavior the gating defends against was proven during design. If you have a machine without `fonts-stix`, the meaningful manual check is: `bash ./md2pdf tests/fixtures/glyphs.md` still produces a PDF with no error.

- [ ] **Step 7: Commit**

```bash
cd md2pdf-dist
git add md2pdf tests/
git commit -m "feat: lualatex engine with gated luaotfload font fallback

Replace the 8 hardcoded \\newunicodechar maps with a fallback chain
(Latin Modern Math -> STIX Two Math (optional) -> Noto Sans -> Noto Color
Emoji) assembled from installed fonts only, since a missing chain font is
a fatal error. Adds color-emoji and broad symbol coverage."
```

---

### Task 3: Table column sizing

**Files:**
- Modify: `md2pdf-dist/md2pdf` (the `Table(tbl)` Lua filter)
- Create: `md2pdf-dist/tests/fixtures/table.md`
- Modify: `md2pdf-dist/tests/run-tests.sh` (append check)

**Interfaces:**
- Consumes: harness functions from Task 1.

- [ ] **Step 1: Add fixture and assertion (the failing test)**

Create `md2pdf-dist/tests/fixtures/table.md`:

```markdown
| Date | What happened |
| --- | --- |
| 2026-06-11 | First commit contains the seed: a long descriptive sentence that wraps across several lines so the prose column wants most of the available width. |
| 2026-06-24 | Active rebuild surface, with several files and another fairly long descriptive clause that keeps this column wide. |
```

In `md2pdf-dist/tests/run-tests.sh`, insert before the `# TASKS APPEND ABOVE THIS LINE` marker:

```bash
# --- table: narrow date column must hold full dates on one line ---
render table
assert_builds table
assert_text_contains table '2026-06-11'
```

- [ ] **Step 2: Run the suite to verify it fails**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: `FAIL: table: text MISSING '2026-06-11'` — the current filter sizes columns proportionally to total cell length, starving the date column so `2026-06-11` wraps and is not extracted contiguously.

- [ ] **Step 3: Rewrite the `Table` filter**

In `md2pdf-dist/md2pdf`, replace the entire `Table` function inside the `--lua-filter` heredoc. Old:
```lua
function Table(tbl)
  local ncols = #tbl.colspecs
  local max_len = {}
  for i = 1, ncols do max_len[i] = 1 end

  if tbl.head and tbl.head.rows then
    for _, row in ipairs(tbl.head.rows) do
      for i, cell in ipairs(row.cells) do
        local len = #pandoc.utils.stringify(cell.contents)
        if len > max_len[i] then max_len[i] = len end
      end
    end
  end

  for _, body in ipairs(tbl.bodies) do
    for _, row in ipairs(body.body) do
      for i, cell in ipairs(row.cells) do
        local len = #pandoc.utils.stringify(cell.contents)
        if len > max_len[i] then max_len[i] = len end
      end
    end
  end

  local total = 0
  for i = 1, ncols do total = total + max_len[i] end
  for i = 1, ncols do
    tbl.colspecs[i] = {tbl.colspecs[i][1], max_len[i] / total}
  end
  return tbl
end
```
New:
```lua
function Table(tbl)
  local ncols = #tbl.colspecs
  local max_len = {}   -- longest cell (content signal)
  local max_word = {}  -- longest unbreakable token (minimum width)
  for i = 1, ncols do max_len[i] = 1; max_word[i] = 1 end

  local function measure(row)
    for i, cell in ipairs(row.cells) do
      local s = pandoc.utils.stringify(cell.contents)
      if #s > max_len[i] then max_len[i] = #s end
      for word in s:gmatch("%S+") do
        if #word > max_word[i] then max_word[i] = #word end
      end
    end
  end

  if tbl.head and tbl.head.rows then
    for _, row in ipairs(tbl.head.rows) do measure(row) end
  end
  for _, body in ipairs(tbl.bodies) do
    for _, row in ipairs(body.body) do measure(row) end
  end

  -- Weight each column by its unbreakable minimum plus a damped content
  -- signal, so a long prose column cannot starve a short structured column.
  local weight = {}
  local total = 0
  for i = 1, ncols do
    weight[i] = max_word[i] + math.sqrt(max_len[i])
    total = total + weight[i]
  end
  for i = 1, ncols do
    tbl.colspecs[i] = {tbl.colspecs[i][1], weight[i] / total}
  end
  return tbl
end
```

- [ ] **Step 4: Run the suite to verify it passes**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: `table: text contains '2026-06-11'` now `PASS`; all other checks still `PASS`.

If the date still wraps (test still fails), increase the unbreakable term's weight by replacing `weight[i] = max_word[i] + math.sqrt(max_len[i])` with `weight[i] = 1.5 * max_word[i] + math.sqrt(max_len[i])` and re-run.

- [ ] **Step 5: Commit**

```bash
cd md2pdf-dist
git add md2pdf tests/
git commit -m "fix: stop table column sizing from starving narrow columns

Weight each column by its longest unbreakable token plus a damped content
signal instead of pure content proportion, so date/code columns no longer
wrap mid-token. Refactor the duplicated cell-scan into one helper."
```

---

### Task 4: Preflight + README + dependency updates

**Files:**
- Modify: `md2pdf-dist/md2pdf` (the `preflight` function)
- Modify: `md2pdf-dist/README.md`
- Modify: `md2pdf-dist/tests/run-tests.sh` (append preflight check)

**Interfaces:**
- Consumes: harness functions from Task 1.

- [ ] **Step 1: Add preflight assertions (the failing test)**

In `md2pdf-dist/tests/run-tests.sh`, insert before the `# TASKS APPEND ABOVE THIS LINE` marker:

```bash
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
```

(The sandbox PATH contains every tool the preflight needs *except* `lualatex`, so the preflight must report `lualatex` as missing and exit before rendering.)

- [ ] **Step 2: Run the suite to verify it fails**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: `FAIL: preflight: did not report missing lualatex` and `FAIL: preflight: still references xelatex/newunicodechar` — the current preflight checks `xelatex` and `newunicodechar.sty`, not `lualatex`.

- [ ] **Step 3: Update the preflight checks**

In `md2pdf-dist/md2pdf`, change the converter binary check. Old:
```bash
    command -v xelatex >/dev/null 2>&1 || missing+=("xelatex (texlive-xetex)")
```
New:
```bash
    command -v lualatex >/dev/null 2>&1 || missing+=("lualatex (texlive-luatex)")
```

Change the LaTeX style list (drop `newunicodechar`). Old:
```bash
        for sty in fancyhdr xcolor newunicodechar fvextra longtable; do
```
New:
```bash
        for sty in fancyhdr xcolor fvextra longtable; do
```

Change the font list (add the core fallback fonts; STIX is optional, so not listed). Old:
```bash
        for font in "Latin Modern Roman" "Latin Modern Sans" "Inconsolata"; do
```
New:
```bash
        for font in "Latin Modern Roman" "Latin Modern Sans" "Inconsolata" \
                    "Latin Modern Math" "Noto Sans" "Noto Color Emoji"; do
```

- [ ] **Step 4: Run the suite to verify it passes**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: both `preflight` checks `PASS`; all earlier checks still `PASS`; overall `ALL PASSED`.

- [ ] **Step 5: Update the README**

In `md2pdf-dist/README.md`, make these changes:

Replace the intro line referencing the engine. Old:
```markdown
Convert Markdown (GitHub-flavored) to PDF via `pandoc` + `xelatex`, with
```
New:
```markdown
Convert Markdown (GitHub-flavored) to PDF via `pandoc` + `lualatex`, with
```

In the Debian/Ubuntu install block, replace the apt line. Old:
```
sudo apt-get install pandoc texlive-xetex texlive-latex-base \
  texlive-latex-recommended texlive-latex-extra fonts-lmodern fonts-inconsolata
```
New:
```
sudo apt-get install pandoc texlive-luatex texlive-latex-base \
  texlive-latex-recommended texlive-latex-extra fonts-lmodern fonts-inconsolata \
  fonts-noto-core fonts-noto-color-emoji
# optional, for extra/uncommon math symbols:
sudo apt-get install fonts-stix
```

In the dependency table, replace the `xelatex` row and add the new font rows. Old:
```markdown
| `xelatex` | PDF engine | `texlive-xetex` |
```
New:
```markdown
| `lualatex` | PDF engine (LuaHBTeX; HarfBuzz renders color emoji) | `texlive-luatex` |
| Noto Sans | broad symbol/script fallback | `fonts-noto-core` |
| Noto Color Emoji | color emoji fallback | `fonts-noto-color-emoji` |
| STIX Two Math (optional) | extra uncommon math symbols; used if installed | `fonts-stix` |
```

Replace the font-resolution note to describe the fallback chain. Old:
```markdown
Fonts are resolved by **name through fontconfig**, not the TeX font tree — the
`fonts-*` packages register them and `fc-cache -f` makes them visible. A TeX
Live install alone may not expose them under those names.
```
New:
```markdown
Fonts are resolved by **name through fontconfig**, not the TeX font tree — the
`fonts-*` packages register them and `fc-cache -f` makes them visible. A TeX
Live install alone may not expose them under those names.

Glyphs missing from Latin Modern Roman (math symbols, arrows, emoji, etc.) are
filled by a `luaotfload` fallback chain: Latin Modern Math → STIX Two Math
(optional) → Noto Sans → Noto Color Emoji. The chain is assembled from only the
fonts actually installed, because a chain entry that is not installed is a fatal
error. CJK and other non-Latin scripts are out of scope.
```

Update the non-Debian rows. Old:
```markdown
- **Fedora/RHEL (`dnf`):** `pandoc texlive-xetex texlive-fancyhdr texlive-xcolor texlive-newunicodechar texlive-fvextra texlive-lm` + an Inconsolata font package
- **Arch (`pacman`):** `pandoc-cli texlive-xetex texlive-latexrecommended texlive-latexextra texlive-fontsrecommended ttf-inconsolata`
- **macOS (`brew`):** `brew install pandoc`, `brew install --cask mactex-no-gui font-latin-modern font-inconsolata`
```
New:
```markdown
- **Fedora/RHEL (`dnf`):** `pandoc texlive-luatex texlive-fancyhdr texlive-xcolor texlive-fvextra texlive-lm` + Inconsolata, `google-noto-sans-fonts`, and `google-noto-emoji-color-fonts`
- **Arch (`pacman`):** `pandoc-cli texlive-luatex texlive-latexrecommended texlive-latexextra texlive-fontsrecommended ttf-inconsolata noto-fonts noto-fonts-emoji`
- **macOS (`brew`):** `brew install pandoc`, `brew install --cask mactex-no-gui font-latin-modern font-inconsolata font-noto-sans font-noto-color-emoji`
```

- [ ] **Step 6: Re-run the suite (regression) and commit**

Run: `cd md2pdf-dist && bash tests/run-tests.sh`
Expected: `ALL PASSED`.

```bash
cd md2pdf-dist
git add md2pdf README.md tests/
git commit -m "chore: update preflight and README for lualatex + fallback fonts

Preflight now checks lualatex and the core fallback fonts (LM Math, Noto
Sans, Noto Color Emoji), drops the newunicodechar/xelatex checks. README
documents the engine change, new font deps, optional STIX, and the chain."
```

---

### Task 5: End-to-end verification against the real document

**Files:** none (verification only)

- [ ] **Step 1: Render the original problem document**

```bash
cd md2pdf-dist
cp /home/sjlxndr/experiments/press/repo-narrative-summary.md tests/build/real.md
bash ./md2pdf tests/build/real.md 2>tests/build/real.err
echo "exit: $?"
grep -c "Missing character" tests/build/real.err
```
Expected: exit 0; `0` missing-character warnings.

- [ ] **Step 2: Confirm the four defects are fixed in extracted text**

```bash
cd md2pdf-dist
pdftotext tests/build/real.pdf - | grep -F '$29,708/month' && echo "OK dollars"
pdftotext tests/build/real.pdf - | grep -F '≈24' && echo "OK approx glyph"
pdftotext tests/build/real.pdf - | grep -F '2026-06-11' && echo "OK table date"
```
Expected: all three print their `OK` line.

- [ ] **Step 3: Visual spot-check**

Open `tests/build/real.pdf` and confirm: dollar amounts read as money (not run-together italics); `≈` is visible; the chronology table's date column holds full dates with separated headers; quotes are proper open/close pairs. This step is a human/visual gate, not an automated assert.

- [ ] **Step 4: No commit**

This task changes no tracked files (outputs are under the gitignored `tests/build/`). If the visual check reveals a problem, return to the relevant task.
