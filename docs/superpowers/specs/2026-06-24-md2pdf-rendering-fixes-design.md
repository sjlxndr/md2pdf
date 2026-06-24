# md2pdf rendering fixes — design

Date: 2026-06-24
Status: approved (pending spec review)

## Problem

Converting a real prose document (`press/repo-narrative-summary.md`) surfaced
four distinct rendering defects in `md2pdf`. A comparative read of source vs.
rendered PDF established the following, worst first:

1. **`$` is parsed as math-mode (catastrophic).** Pandoc's `gfm` reader enables
   the `tex_math_dollars` extension by default, so `$…$` becomes inline math
   `\(…\)`. In a document with dollar amounts (`$29,708/month`, `~$30M`), the
   span between the first `$` and the next `$` — spanning bold markers, backticks,
   parentheses, whole clauses — is swallowed into one math expression and renders
   as run-together math italics. Confirmed: `pandoc --from gfm` emits
   `\(29,708/month and ~\)30M` for `$29,708/month and ~$30M`.

2. **Missing glyphs are dropped.** Characters outside Latin Modern Roman's
   coverage (e.g. `≈` U+2248) produce "Missing character" warnings and render as
   nothing / a stray ligature artifact. Only 8 symbols are currently handled, via
   hardcoded `\newunicodechar` maps; everything else fails.

3. **Table column sizing truncates narrow columns.** The Lua filter sizes columns
   proportionally to total cell content length. A column with long prose cells
   starves a column with short structured cells: in the chronology table the date
   column (`2026-06-11`, 10 chars) was allocated ~3% of width and truncated to
   "202", and the header cells collided ("DateWhat enters the repo").

4. **Smart quotes render closing-for-opening (cosmetic).** `gfm` passes straight
   `"` through; under xelatex both render as a closing-style glyph (`”Press”`).

## Decisions

### Ordering constraint (user requirement)

The `$` fix is primary. The glyph handler must only address glyphs that are
*genuinely* missing **after** the `$` fix is in place — it must not paper over
math-mode artifacts. This is satisfied naturally: the `$` fix operates at the
pandoc layer (before LaTeX), so by the time fonts are selected, the only missing
glyphs are real ones.

### Engine: switch xelatex → lualatex (Option B)

The layered glyph handler is built on `luaotfload`'s automatic per-glyph font
fallback, which requires lualatex. `lualatex` (LuaHBTeX 1.22.0) is already
installed; no new binary is needed, but `texlive-luatex` is added to documented
dependencies and the preflight.

Rationale (chosen over xelatex + `ucharclasses`): the fallback *chain* is the
layering, it is per-glyph rather than block-approximate, it has the lowest
ongoing maintenance, and it lets the special-cased glyph code be **deleted**
rather than grown (no-legacy / burn-the-bridge). `ucharclasses` was rejected as
the more fragile, block-scoped mechanism (known slowness and spacing
interference). Extending the hardcoded `\newunicodechar` list was rejected
because it is not a catch-all and contradicts the layered requirement.

## Design

Four changes to the single `md2pdf` script, plus doc/preflight updates.

### 1. Pandoc source format

Change the reader from `gfm` to `gfm-tex_math_dollars+smart`:

- `-tex_math_dollars` — `$` renders literally (`\$`), never opens math mode.
  Fixes defect 1.
- `+smart` — straight quotes/dashes/ellipses convert to proper typographic forms
  (`"` → ``` ``…'' ```, `--` → en-dash, `...` → ellipsis). Fixes defect 4.

This tool is for prose/technical documents; interpreting `$` as math is wrong for
that use. Documents that genuinely want math are out of scope.

### 2. Engine and font fallback (the layered glyph handler)

- Change `--pdf-engine=xelatex` → `--pdf-engine=lualatex`.
- Remove the `newunicodechar` package and all 8 `\newunicodechar{…}` lines —
  superseded by the fallback chain.
- Declare a `luaotfload` fallback chain and attach it to the body font. The chain
  encodes the two layers:
  1. **Latin Modern Math** — math/symbol/arrow glyphs (`≈ ≥ ≤ ≠ → ← × ± ∞` and
     the rest of the math blocks), in the style that matches the Latin Modern body
     text. Confirmed to contain the target glyphs.
  2. **STIX Two Math**, then **Noto Sans** — broad catch-all for the long tail.

  Verified working form (smoke-tested 2026-06-24: `≈ ≥ → ∞` rendered with zero
  missing-char warnings, literal `$` intact, consistent Latin Modern style):

  ```latex
  \directlua{
    luaotfload.add_fallback("md2pdffallback", {
      "Latin Modern Math:mode=node;",
      "STIX Two Math:mode=node;",
      "Noto Sans:mode=node;",
    })
  }
  \setmainfont{Latin Modern Roman}[RawFeature={fallback=md2pdffallback}]
  ```

  Fallback is applied to the main (body) font, which is where missing glyphs
  appear in practice. Sans and mono get the same treatment if testing shows
  missing glyphs reaching them (e.g. a symbol inside a code span).

  Truly exotic scripts (CJK, emoji) are out of scope — the chain covers the
  technical-document long tail (Latin/Greek/Cyrillic/math/symbol), not every
  Unicode plane. If such a glyph appears it will still warn, which is the desired
  signal.

### 3. Table column sizing (Lua filter)

Replace pure content-proportional sizing with a blend that respects each column's
minimum unbreakable width, so structured columns (dates, paths, codes) never wrap
mid-token:

- For each column, compute `longest_word[i]` = longest whitespace-delimited token
  across header and body cells (its unbreakable minimum).
- Keep `max_len[i]` = longest cell (content signal), but damp it.
- Proposed weight: `weight[i] = longest_word[i] + sqrt(max_len[i])`, normalized to
  fractions summing to 1.0.

The exact blend is validated against the chronology table during implementation
(the date column must hold `2026-06-11` on one line; the prose column must still
get the majority of the width). Header rows remain included in both measurements,
as today.

### 4. Documentation and preflight

- `md2pdf` preflight: replace the `xelatex` binary check with `lualatex`; drop the
  `newunicodechar.sty` check; keep `fancyhdr/xcolor/fvextra/longtable`. Add any
  `.sty` the lualatex path newly requires (verified during implementation).
- README: change the engine references (xelatex → lualatex), swap the
  `texlive-xetex` dependency for `texlive-luatex` (and the equivalents in the
  unverified non-Debian rows), and note the new font-fallback behavior.

## Testing

Re-render `press/repo-narrative-summary.md` and confirm against the four defects:

1. Dollar amounts render as literal text (`$29,708/month`, `~$30M`), no math
   italics, bold/backtick markup intact.
2. `≈24` renders with a visible `≈`; no "Missing character" warnings on stderr for
   the document's glyph set.
3. The chronology table's date column holds full dates on one line; header cells
   are separated; prose column retains the bulk of the width.
4. Quotes render as proper open/close pairs.

Also confirm the full pipeline still works under lualatex: page header/footer
(`fancyhdr`), code wrapping (`fvextra`), long tables (`longtable`), row shading
(`xcolor` `table`), and the preflight pass/fail paths. A clean run must emit no
new warnings beyond any pre-existing benign ones.

## Out of scope

- Math rendering from `$…$` (deliberately disabled).
- CJK / emoji / full-Unicode-plane coverage.
- Any change to layout, margins, fonts-by-choice, or the page header/footer.
