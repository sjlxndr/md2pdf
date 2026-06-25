# md2pdf `--no-filename` flag — design

Date: 2026-06-24
Status: approved (pending spec review)

## Problem

Every page of a `md2pdf` output carries the source filename, centered and gray,
in the page header (`\fancyhead[C]`). For some documents that header is unwanted
(clean output, the filename is noise, the PDF will be renamed/distributed). The
tool should let the caller suppress it.

## Design

A boolean CLI flag, `--no-filename`, parsed alongside the existing `--sans` flag.
When set, the centered filename is omitted from the page header. Everything else —
the footer page number, margins, fonts — is unchanged. The flag is independent of
`--sans` and may be combined with it.

- **Parsing.** Add `--no-filename` to the option `case` in the existing parse
  loop; initialize `NO_FILENAME=0`. May appear anywhere in the arguments; applies
  to every file in the run. Usage string updated to
  `Usage: md2pdf [--sans] [--no-filename] <file.md>...`.
- **Header.** The header already runs `\fancyhf{}` (clears all head/foot slots)
  before setting `\fancyhead[C]` and `\fancyfoot[C]`. In `convert_one`, the
  `\fancyhead[C]{…filename…}` line becomes a local variable: the existing
  `\small\color{gray!50}<name>` form by default, empty string when
  `--no-filename` is set. An empty center leaves the slot as `\fancyhf{}` left it
  (no header text), so no extra LaTeX is needed. The per-file `ESCAPED_NAME` is
  simply not referenced when suppressed.
- **Preflight / dependencies.** No change — purely a header-content toggle.

## Testing

Following spec → test → code; assertions append above the marker in
`tests/run-tests.sh`. Render filenames are chosen so the header string is unique
and cannot collide with fixture body text.

1. **Default still shows the filename.** Render a fixture copied to a uniquely
   named file; assert the build succeeds and `pdftotext` output contains that
   filename (header present) — regression guard.
2. **`--no-filename` removes it.** Render the same fixture under a different
   unique name with `--no-filename`; assert the build succeeds *and* `pdftotext`
   output does not contain that filename. (The build-success assertion is what
   makes the absence meaningful and provides the red state before implementation,
   since an unrecognized flag would otherwise produce no PDF.)

## Out of scope

- Changing what the header/footer contain beyond presence of the filename (page
  number, custom text, dates).
- Suppressing the footer page number (separate concern, not requested).
