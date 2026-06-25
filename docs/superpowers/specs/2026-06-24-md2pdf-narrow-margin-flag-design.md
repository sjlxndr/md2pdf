# md2pdf `--narrow-margin` flag — design

Date: 2026-06-24
Status: approved (pending spec review)

## Problem

`md2pdf` uses a uniform 1in page margin on all four sides
(`-V geometry:margin=1in`). Some documents want more usable page width/height.
The tool should offer a tighter margin as an opt-in.

## Design

A boolean CLI flag, `--narrow-margin`, parsed alongside `--sans` and
`--no-filename`. When set, all four margins become **0.75in** instead of 1in
(uniform; bottom included, per user decision). Independent of the other flags and
combinable with them.

- **Geometry value as a variable.** A shell variable `GEOMETRY` holds the pandoc
  geometry option string: `margin=1in` by default, `margin=0.75in` under
  `--narrow-margin`. The pandoc invocation changes from `-V geometry:margin=1in`
  to `-V geometry:"$GEOMETRY"`. Single source of truth, mirroring how
  `MAINFONT`/`SANSFONT`/`BODYALIGN` are set for `--sans`.
- **Parsing.** Add `--narrow-margin` to the option `case`; initialize
  `NARROW_MARGIN=0`. May appear anywhere; applies to every file in the run. Usage
  string updated to
  `Usage: md2pdf [--sans] [--no-filename] [--narrow-margin] <file.md>...`.
- **Preflight / dependencies.** No change — `geometry` is already a required
  package and is loaded for both margin values.

## Testing

Following spec → test → code; assertions append above the marker in
`tests/run-tests.sh`.

Margins, unlike justification, leave an exact and non-flaky signal: the left text
edge sits at the left margin. At 1in the leftmost word's `xMin` is ~72pt; at
0.75in it is ~54pt. So:

1. **Both build.** Render a fixture at default and with `--narrow-margin`; assert
   each produces a PDF. (The narrow build also provides the red state before
   implementation — an unrecognized flag yields no PDF.)
2. **Narrow margin moves text toward the edge.** Measure the minimum `xMin` from
   `pdftotext -bbox` for each. Assert the default left edge exceeds the narrow
   one by a clear margin (> 10pt; the true gap is ~18pt = 0.25in). This proves
   the geometry value took effect; uniform `margin=0.75in` guarantees the other
   three sides follow.

## Out of scope

- Per-side margin control or arbitrary margin values (a single preset is what was
  requested; a general `--margin=SIZE` is YAGNI until needed).
- Changing page size, orientation, or the header/footer geometry.
