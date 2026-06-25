# md2pdf optional sans body font (`--sans`) — design

Date: 2026-06-24
Status: approved (pending spec review)

## Problem

`md2pdf` always sets the body in Latin Modern Roman, a serif face that reads as
formal/academic. Some documents want a less formal, more contemporary look. The
tool should offer a sans-serif body as an opt-in alternative while leaving the
default untouched.

The requested font was Aptos. Aptos is Microsoft's proprietary font: there is no
`fonts-aptos` package, it is not installed on the reference system, and its
license does not permit redistribution. Making it a documented, preflight-checked
dependency the way every other font in this tool is would be impossible — every
other user would hit a preflight failure unless they manually sideloaded it. That
contradicts the tool's premise: fonts resolved by name via fontconfig, all
installable from documented packages, verified by preflight.

## Decisions

### Font: Carlito (user decision)

Carlito (`fonts-crosextra-carlito`) is a metric-compatible clone of Calibri —
Aptos's predecessor as the Office default — and is the closest freely-packaged
stand-in for the casual-Office look the request was reaching for. It is
apt-installable and already present on the reference system, so it fits the
documented-dependency premise. Lato and Noto Sans were considered; Carlito was
chosen for the closest match to the intended aesthetic.

### Selector: `--sans` boolean flag (user decision)

A single boolean CLI flag, not a `--font NAME` selector. There is exactly one
alternative, so a toggle is the simplest fit. A flag (over an env var) is
discoverable, shows in usage, and is natural per-invocation. The existing
`MD2PDF_SKIP_PREFLIGHT` env var is unaffected.

### Mono font unchanged (user decision)

Under `--sans` the mono (code) font stays Inconsolata. Mono is the code face; it
is orthogonal to body formality and pairs fine with Carlito. (Carlito has no
monospace variant regardless.) Only the body changes.

## Design

All changes are to the single `md2pdf` script, plus doc/preflight updates.

`--sans` is a casual-style preset, not a pure font switch: it changes the body
font *and* the body justification. Font and justification are orthogonal in
principle, but the flag deliberately bundles them as one informal look.

### 1. What `--sans` changes

| Role | Default | `--sans` |
|---|---|---|
| `\setmainfont` | Latin Modern Roman | **Carlito** |
| `\setsansfont` | Latin Modern Sans | **Carlito** |
| `\setmonofont` | Inconsolata | Inconsolata (unchanged) |
| body justification | full (flush both margins) | **left (ragged right)** |

The serif body is what reads as formal, so swapping `mainfont` for a humanist
sans is the main effect; `sansfont` follows so headings/sans spans stay
consistent with the body. Left-justification (ragged right) reinforces the less
formal look — full justification reads as typeset/academic. It is applied via
`\AtBeginDocument{\raggedright}` so it takes effect document-wide (issuing
`\raggedright` directly in the preamble would not). The `luaotfload` fallback
chain (Latin Modern Math → STIX Two Math → Noto Sans → Noto Color Emoji) and its
`RawFeature` attachment are unchanged — it still fills glyphs missing from
whatever the body font is.

### 2. Preset selection as a single source of truth

Three shell variables, `MAINFONT`, `SANSFONT`, and `BODYALIGN`, are set once near
the top of the script from the flag:

- default: `MAINFONT="Latin Modern Roman"`, `SANSFONT="Latin Modern Sans"`,
  `BODYALIGN=""`
- `--sans`: `MAINFONT="Carlito"`, `SANSFONT="Carlito"`,
  `BODYALIGN='\AtBeginDocument{\raggedright}'`

The header `\setmainfont`/`\setsansfont` lines interpolate `MAINFONT`/`SANSFONT`,
and a header line interpolates `BODYALIGN` (empty in default mode → a harmless
blank preamble line; the ragged-right directive under `--sans`). All three are
set together in one `if`/`else`, so the preset lives in one place rather than
branching inside the heredoc.

### 3. Argument parsing

The script currently treats every argument as an input file. Add a parse loop
that runs before `convert_one`:

- `--sans` sets a boolean; everything else accumulates into the input-file list.
- The flag may appear anywhere among the arguments.
- An unrecognized `--*` token is an error: print usage and exit non-zero, so a
  typo'd flag (`--snas`) is never silently treated as a filename.
- `--` may be used to end flag parsing (anything after is a file), keeping paths
  that begin with `--` usable. (Cheap, standard, avoids a sharp edge.)
- Usage string updated to `Usage: md2pdf [--sans] <file.md>...`.

### 4. Preflight

The fallback/always fonts (Latin Modern Math, Inconsolata, Noto Sans, Noto Color
Emoji) are checked on every run, as today. The body fonts become conditional on
the selected mode:

- default: check Latin Modern Roman + Latin Modern Sans (as today).
- `--sans`: check **Carlito** instead.

So a user without Carlito gets a preflight failure only when they actually pass
`--sans`. The flag must therefore be parsed before preflight runs.

### 5. Documentation

- README: document `--sans` in usage and prose.
- Add Carlito to the dependency table — `fonts-crosextra-carlito` on
  Debian/Ubuntu — noted as required only for `--sans`.
- Add Carlito to the optional-install section and the other-distro lists
  (Fedora: `google-crosextra-carlito-fonts`; Arch: `ttf-carlito`; macOS: Carlito
  via a cask or manual — listed as starting points, unverified, matching the
  existing convention for those rows).

## Testing

Following spec → test → code; new assertions append above the marker line in
`tests/run-tests.sh`.

1. **`--sans` builds.** Render a fixture with `--sans`; assert a non-empty PDF is
   produced.
2. **`--sans` selects Carlito.** Render a fixture with `--sans` and assert
   `pdffonts` on the output PDF lists a Carlito face (subset name matches
   `Carlito`). End-to-end and deterministic — proves the font actually landed in
   the PDF, not merely that the script intended it.
3. **Default still uses Latin Modern.** Without the flag, assert `pdffonts` lists
   an LMRoman face and no Carlito — regression guard.
4. **Unknown flag fails.** `md2pdf --bogus file.md` exits non-zero and prints
   usage; does not attempt to treat `--bogus` as a file.
5. **Preflight is conditional.** With Carlito simulated absent, a default run
   still passes preflight; a `--sans` run reports the missing Carlito font. (Uses
   the existing `nolualatex`-style PATH/fc-list sandboxing approach.)
6. **`--sans` left-justifies; default does not.** Justification leaves no clean,
   non-flaky signal in extracted PDF text (right-edge geometry is confounded by
   the font change and subpixel rounding). So this is verified two ways, both
   deterministic: (a) the `--sans` build succeeds, proving
   `\AtBeginDocument{\raggedright}` is valid LaTeX in this preamble (covered by
   test 1); and (b) a source-level coupling check on `md2pdf` in the style of the
   existing preflight/filter inspections — `\raggedright` is set in the `--sans`
   branch of the font/align `if` and the default branch leaves `BODYALIGN` empty,
   so the directive is never emitted unconditionally.

## Out of scope

- Any font other than Latin Modern (default) and Carlito (`--sans`).
- Aptos itself (proprietary, not packageable).
- Decoupling justification from the font (a separate `--ragged`/`--justify` flag)
  — `--sans` is one bundled preset until a reason to split them arises.
- Changing the mono font, the fallback chain, margins, or page header/footer.
- A general `--font NAME` registry — YAGNI until a third option is wanted.
