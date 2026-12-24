# ui.doc

Pure, zero-FFI committed UTF-8 document shared by independent editor sessions (`namespace ui.doc`; `caps: []`). Marked text, fonts, hit testing, and OS editing policies live outside this package.

## Key files

- `package.bd` — package manifest
- `contract.bd` — public `Document`, `EditorSession`, `Selection`, `ByteSpan`, `Edge`, `Edit`, `EditDelta`, `HistoryLimit`, and `remap_span` API
- `doc.bd` — committed splice storage and undo/redo replay internals
- `doc_tests.bd` — unit tests

## Check & test

```sh
bdc check pkg/ui/doc/
bdc test pkg/ui/doc/
```
