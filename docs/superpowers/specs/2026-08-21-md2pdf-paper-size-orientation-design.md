# md2pdf `--paper` and `--landscape` flags — design

Date: 2026-08-21
Status: implemented; spec and full-change gates passed

## Problem

`md2pdf` never sets a page size. It inherits the `article` class / `geometry`
default, which is US Letter. Verified empirically rather than assumed: a fixture
rendered through `/home/sjlxndr/sectrafields/md2pdf/md2pdf` reports a MediaBox of
`[0 0 612 792]` (8.5in x 11in). There is no way to ask for Legal, A4, or any
other size, and no way to get a landscape page.

Requested: keep Letter as the default, add the ability to name a different page
size, and add a landscape toggle.

## Design

Two independent additions to the existing flag set, both feeding the `GEOMETRY`
variable that `--narrow-margin` already established as the single source of truth
for the pandoc `-V geometry:` option.

### `--paper SIZE`

A value-taking flag (the first in this script; `--sans`, `--no-filename` and
`--narrow-margin` are all booleans). Both `--paper legal` and `--paper=legal` are
accepted. The value is lowercased before matching, so `--paper Legal` works.
Given more than once, the last occurrence wins; the parser assigns to a single
variable, which is how a repeated boolean flag already behaves.

Accepted names, and the `geometry` option each maps to. The set is taken from the
installed `geometry` package,
`/usr/share/texlive/texmf-dist/tex/latex/geometry/geometry.sty` lines 384-420,
which is the authority on what is a valid size:

| `--paper` value | `geometry` option | Size |
|---|---|---|
| `letter` (default) | `letterpaper` | 8.5 x 11 in |
| `legal` | `legalpaper` | 8.5 x 14 in |
| `executive` | `executivepaper` | 7.25 x 10.5 in |
| `a0`…`a6` | `a0paper`…`a6paper` | ISO A |
| `b0`…`b6` | `b0paper`…`b6paper` | ISO B |
| `c0`…`c6` | `c0paper`…`c6paper` | ISO C |
| `b0j`…`b6j` | `b0j`…`b6j` | JIS B |
| `ansia`…`ansie` | `ansiapaper`…`ansiepaper` | ANSI |
| `screen` | `screen` | 225 x 180 mm |

The mapping is mechanical: append `paper`, except for `screen` and the JIS `b<n>j`
names, which `geometry` spells without the suffix. Validation is a single `case`
over the user-facing names; anything else is a hard error naming the offending
value and listing the accepted ones. A missing value (`--paper` as the last
argument, or followed by another `--option`) is likewise a hard error. This
matches the existing stance that an unrecognized `--option` is fatal rather than
silently treated as a filename.

**The default becomes explicit.** With no `--paper`, `letterpaper` is written into
`GEOMETRY` rather than left implicit. Output is byte-identical in size terms
(both give 612 x 792), but the script stops depending on a class default it does
not control.

### `--landscape`

A boolean toggle in the style of the existing flags. When set, `landscape` is
appended to `GEOMETRY`; `geometry` swaps the page dimensions, and the header,
footer and margins follow. Portrait is the default and gets no flag of its own:
a `--portrait` that only ever restated the default would be dead weight.

### Assembly

`GEOMETRY` is built in one place, in the order margin, paper, orientation:

```
GEOMETRY="margin=1in"          # or margin=0.75in under --narrow-margin
GEOMETRY="$GEOMETRY,$PAPER"    # letterpaper unless --paper says otherwise
GEOMETRY="$GEOMETRY,landscape" # only under --landscape
```

The pandoc invocation is unchanged: it already reads `-V geometry:"$GEOMETRY"`.

Verified this mechanism produces the intended pages before speccing it, by
running pandoc directly:

| geometry string | resulting MediaBox |
|---|---|
| `margin=1in,legalpaper` | `[0 0 612 1008]` |
| `margin=1in,landscape` | `[0 0 792 612]` |
| `margin=1in,legalpaper,landscape` | `[0 0 1008 612]` |

### Usage and docs

```
Usage: md2pdf [--sans] [--no-filename] [--narrow-margin] [--paper SIZE] [--landscape] <file.md>...
```

`README.md` gains the two flags in its synopsis and a paragraph covering them,
including the accepted size names.

### Preflight

No change. `geometry` is already loaded on every run and is not newly required.
It is absent from preflight's `.sty` list, but that gap predates this change;
see Deferred.

## In scope: acceptance criteria

The work is finished when all of these hold:

1. With no new flag, a rendered PDF is 612 x 792 pts, unchanged from today.
2. `--paper legal` yields 612 x 1008 pts.
3. `--paper a4` yields 595.28 x 841.89 pts (within 1pt).
4. `--landscape` yields 792 x 612 pts.
5. `--paper legal --landscape` yields 1008 x 612 pts.
6. `--paper` with an unrecognized value exits non-zero with md2pdf's own message
   naming the bad value, and produces no PDF. This holds for near-misses
   (`a7`, `c7`, `b7j`, `ansif`, and `letterpaper`, geometry's own spelling)
   as well as for obviously invalid values.
7. `--paper` with no value exits non-zero and produces no PDF.
8. `--paper` composes with `--narrow-margin`: in one run, page height is 1008 pts
   (within 1pt) and the left text edge is 54 pts (within 2pt, the same signal the
   `--narrow-margin` tests already measure via `pdftotext -bbox`).
9. `--paper=legal` (equals form) yields the same 612 x 1008 pts as `--paper legal`.
10. `--paper LEGAL` (mixed/upper case) yields the same 612 x 1008 pts.
11. `--paper legal --paper a4` yields A4, not Legal; last occurrence wins.
12. `md2pdf` with no arguments prints a usage line naming both `--paper` and
    `--landscape`, and `README.md` documents both flags and the accepted size
    names.
13. Every pre-existing assertion in `tests/run-tests.sh` still passes.

## Testing

Spec → test → code. New assertions append above the `TASKS APPEND ABOVE THIS
LINE` marker in `/home/sjlxndr/sectrafields/md2pdf/tests/run-tests.sh`.

Page size is an exact, non-flaky signal, better than the `--narrow-margin`
tests' edge measurement: `pdfinfo` reports it directly. A helper parses the
`Page size:` line into width and height in points, and assertions compare against
expected values with a 1pt tolerance (needed only for the millimetre-defined
sizes).

Red state before implementation: `--paper` and `--landscape` are unrecognized
options, so every run carrying them exits 1 with no PDF, and each size assertion
fails.

Criterion 6 has two ways to pass for the wrong reason, and the assertion has to
close both (`rule:passing-is-not-working`). Before implementation, the *option*
is rejected rather than the *value*, so a bare non-zero exit proves nothing. And
a near-miss that slips through validation does not produce a PDF either: it
reaches LaTeX as an undefined geometry option and dies there, non-zero, with the
rejected string sitting in the crash output. Matching the value alone would score
that a pass.

The assertion therefore matches the distinctive part of md2pdf's own rejection:
the substring `unknown paper size: <value>`, within its full message
`Error: unknown paper size: <value>`. Neither failure mode produces that.
Near-miss values are asserted alongside the obviously-invalid one, because only
they catch a character range widened by accident: `a[0-6]` becoming `a[0-9]` is
invisible to a test that only ever tries `quarto`.

## Out of scope

- Arbitrary custom dimensions (`--paper 8.5inx14in`, or `paperwidth`/
  `paperheight` passthrough). The request was for named sizes; this is YAGNI
  until asked for.
- A `--portrait` flag. Portrait is the default.
- Per-file page size within a single run. Flags apply to every file in the run,
  as all existing flags do.
- Per-side margins, or coupling margin size to page size.
- Changing the default page size away from Letter. Explicitly settled: Letter
  stays.

## Deferred

- `geometry` is missing from preflight's LaTeX `.sty` check list
  (`md2pdf` lines 89-96 check `fancyhdr xcolor fvextra longtable fontspec` only),
  despite being used on every run since before this change. Pre-existing defect,
  outside this scope; filed as https://github.com/sjlxndr/md2pdf/issues/3.

## Assumptions

- User-facing size names drop `geometry`'s `paper` suffix (`legal`, not
  `legalpaper`), because the request was phrased as "spec legal".
- Both `--paper legal` and `--paper=legal` are accepted; neither form was
  specified, and supporting one only would be a guess.
- The size value is lowercased before matching, so case does not matter.
- Making the default `letterpaper` explicit rather than implicit is a no-op for
  output and removes an uncontrolled dependency on the class default.
- Tests use `pdfinfo` (poppler-utils), consistent with the suite's existing use
  of `pdftotext` and `pdffonts`, rather than introducing `mutool`.
- A repeated `--paper` takes the last value. The spec was silent on this at its
  gate; last-wins is what assigning to a single shell variable already does, so
  it is the option that costs no extra code.
