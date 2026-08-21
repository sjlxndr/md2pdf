# md2pdf

Convert Markdown (GitHub-flavored) to PDF via `pandoc` + `lualatex`, with
Latin Modern body text, Inconsolata code, auto-sized table columns, page
headers/footers, and Unicode math glyph substitution.

```
md2pdf [--sans] [--no-filename] [--narrow-margin] [--paper SIZE] [--landscape] file.md [more.md ...]
```

Each `file.md` becomes `file.pdf` in the same directory.

By default the body is set in Latin Modern Roman (serif) with full justification.
Pass `--sans` for a less formal look: a sans-serif body in **Carlito** (a
Calibri-compatible face) and left/ragged-right justification. The code font stays
Inconsolata. Carlito is only needed when `--sans` is used.

Pass `--no-filename` to omit the source filename from the page header (the footer
page number is kept).

Pass `--narrow-margin` for 0.75in page margins instead of the default 1in
(uniform, all four sides).

Pages are US Letter (8.5×11in) unless `--paper SIZE` says otherwise, and portrait
unless `--landscape` is passed. Both `--paper legal` and `--paper=legal` work, the
value is case-insensitive, and if the flag is repeated the last one wins. An
unrecognized size is an error rather than a silent fallback. Accepted sizes:

| `SIZE` | Dimensions |
|---|---|
| `letter` (default) | 8.5 × 11 in |
| `legal` | 8.5 × 14 in |
| `executive` | 7.25 × 10.5 in |
| `a0` … `a6` | ISO A series (`a4` = 210 × 297 mm) |
| `b0` … `b6` | ISO B series |
| `c0` … `c6` | ISO C series |
| `b0j` … `b6j` | JIS B series |
| `ansia` … `ansie` | ANSI (`ansib` = 11 × 17 in) |
| `screen` | 225 × 180 mm |

Flags may appear anywhere in the arguments, combine freely, and apply to every
file in the run.

The script is self-contained — the Lua filter and LaTeX header are embedded, so
there are no sidecar files to ship. It runs a preflight check on every
invocation and exits with a clear list if any dependency is missing. Set
`MD2PDF_SKIP_PREFLIGHT=1` to skip the check.

## Install

Copy the script onto `PATH` and make it executable:

```
sudo cp md2pdf /usr/local/bin/md2pdf && sudo chmod +x /usr/local/bin/md2pdf
```

Then install the runtime dependencies (Debian/Ubuntu):

```
sudo apt-get install pandoc texlive-luatex texlive-latex-base \
  texlive-latex-recommended texlive-latex-extra fonts-lmodern fonts-inconsolata \
  fonts-noto-core fonts-noto-color-emoji
sudo fc-cache -f
```

Optional, for extra/uncommon math symbols:

```
sudo apt-get install fonts-stix && sudo fc-cache -f
```

Optional, for the `--sans` (Carlito) body font:

```
sudo apt-get install fonts-crosextra-carlito && sudo fc-cache -f
```

Run `md2pdf` on any `.md` file to confirm; the preflight reports anything still
missing.

## Dependencies

These are what the script invokes at runtime. The Debian/Ubuntu package column
is verified against a working install; other package managers are listed as a
starting point and the exact names vary by release — confirm against your
distro's package search.

| Dependency | Purpose | Debian/Ubuntu package |
|---|---|---|
| `bash` | uses process substitution `<(…)`; will not run under `sh`/dash | `bash` |
| `pandoc` (≥ 2.10) | converter; Lua filter uses the 2.10+ table AST | `pandoc` |
| `lualatex` | PDF engine (LuaHBTeX; HarfBuzz renders color emoji) | `texlive-luatex` |
| `fancyhdr.sty`, `longtable.sty` | headers/footers, table layout | `texlive-latex-base` |
| `xcolor.sty` (`table` option) | row shading | `texlive-latex-recommended` |
| `fvextra.sty` | code wrapping | `texlive-latex-extra` |
| Latin Modern Roman / Sans | `mainfont` / `sansfont`, resolved by name via fontconfig | `fonts-lmodern` |
| Inconsolata | `monofont` | `fonts-inconsolata` |
| Noto Sans | broad symbol/script fallback | `fonts-noto-core` |
| Noto Color Emoji | color emoji fallback | `fonts-noto-color-emoji` |
| STIX Two Math (optional) | extra uncommon math symbols; used if installed | `fonts-stix` |
| Carlito (optional) | `--sans` body font; required only when `--sans` is used | `fonts-crosextra-carlito` |
| `sed`, `printf`, `cat`, `basename` | text munging in the script | coreutils (`coreutils`) |

Fonts are resolved by **name through fontconfig**, not the TeX font tree — the
`fonts-*` packages register them and `fc-cache -f` makes them visible. A TeX
Live install alone may not expose them under those names.

Glyphs missing from Latin Modern Roman (math symbols, arrows, emoji, etc.) are
filled by a `luaotfload` fallback chain: Latin Modern Math → STIX Two Math
(optional) → Noto Sans → Noto Color Emoji. The chain is assembled from only the
fonts actually installed, because a chain entry that is not installed is a fatal
error. CJK and other non-Latin scripts are out of scope.

### Other package managers (unverified — confirm names per distro)

- **Fedora/RHEL (`dnf`):** `pandoc texlive-luatex texlive-fancyhdr texlive-xcolor texlive-fvextra texlive-lm` + Inconsolata, `google-noto-sans-fonts`, and `google-noto-emoji-color-fonts`; for `--sans`, `google-crosextra-carlito-fonts`
- **Arch (`pacman`):** `pandoc-cli texlive-luatex texlive-latexrecommended texlive-latexextra texlive-fontsrecommended ttf-inconsolata noto-fonts noto-fonts-emoji`; for `--sans`, `ttf-carlito`
- **macOS (`brew`):** `brew install pandoc`, `brew install --cask mactex-no-gui font-latin-modern font-inconsolata font-noto-sans font-noto-color-emoji`; for `--sans`, `font-carlito`
