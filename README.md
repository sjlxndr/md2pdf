# md2pdf

Convert Markdown (GitHub-flavored) to PDF via `pandoc` + `xelatex`, with
Latin Modern body text, Inconsolata code, auto-sized table columns, page
headers/footers, and Unicode math glyph substitution.

```
md2pdf file.md [more.md ...]
```

Each `file.md` becomes `file.pdf` in the same directory.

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
sudo apt-get install pandoc texlive-xetex texlive-latex-base \
  texlive-latex-recommended texlive-latex-extra fonts-lmodern fonts-inconsolata
sudo fc-cache -f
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
| `xelatex` | PDF engine | `texlive-xetex` |
| `fancyhdr.sty`, `longtable.sty` | headers/footers, table layout | `texlive-latex-base` |
| `xcolor.sty` (`table` option) | row shading | `texlive-latex-recommended` |
| `newunicodechar.sty`, `fvextra.sty` | Unicode glyph mapping, code wrapping | `texlive-latex-extra` |
| Latin Modern Roman / Sans | `mainfont` / `sansfont`, resolved by name via fontconfig | `fonts-lmodern` |
| Inconsolata | `monofont` | `fonts-inconsolata` |
| `sed`, `printf`, `cat`, `basename` | text munging in the script | coreutils (`coreutils`) |

Fonts are resolved by **name through fontconfig**, not the TeX font tree — the
`fonts-*` packages register them and `fc-cache -f` makes them visible. A TeX
Live install alone may not expose them under those names.

### Other package managers (unverified — confirm names per distro)

- **Fedora/RHEL (`dnf`):** `pandoc texlive-xetex texlive-fancyhdr texlive-xcolor texlive-newunicodechar texlive-fvextra texlive-lm` + an Inconsolata font package
- **Arch (`pacman`):** `pandoc-cli texlive-xetex texlive-latexrecommended texlive-latexextra texlive-fontsrecommended ttf-inconsolata`
- **macOS (`brew`):** `brew install pandoc`, `brew install --cask mactex-no-gui font-latin-modern font-inconsolata`
