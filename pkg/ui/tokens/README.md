# ui.tokens

Zero-C, zero-FFI shared UI tokens, key vocabulary, cell-lane layout constants, whole-cell `Area`, and grapheme-aware text wrapping/truncation (`namespace ui.tokens`; `caps: []`). Shared across `pkg/ui`, `pkg/terminal`, and `pkg/tui`.

## Key files

- `package.bd` — package manifest
- `keys.bd` — shared `Key` vocabulary and `KEY_*` / `MOD_*` tables
- `cell_bits.bd`, `area.bd` — packed 16-byte terminal cell-lane constants, SGR/color bits, and whole-cell `Area`
- `theme.bd`, `spec.bd`, `theme_table.bd` — surface roles, value-type `ThemeSpec` with WCAG 2.1 helpers, and immutable SoA `ThemeTable` / `ThemeBank`
- `dtcg.bd` — DTCG JSON parser, alias resolver, OKLCH-to-sRGB converter, and `.bd` constant generator
- `bidi.bd`, `measure.bd`, `text.bd`, `rich_text.bd` — UAX #9 bidi classes, cluster-boundary truncation, grapheme/width-aware wrapping, and `Pt64` rich-text layout
- `*_tests.bd` — unit tests (`dtcg_tests.bd`, `rich_text_tests.bd`, `spec_tests.bd`, `text_tests.bd`, `theme_table_tests.bd`, `theme_tests.bd`, `tokens_tests.bd`)

## Check & test

```sh
bdc check pkg/ui/tokens/
bdc test pkg/ui/tokens/
```
