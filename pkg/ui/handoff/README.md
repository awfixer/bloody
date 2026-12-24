# ui.handoff

Pure, zero-FFI versioned state-record codec (`BUI1` framing) and resident motion-sample handoff (`namespace ui.handoff`; `caps: []`). Only reloadable application data crosses the codec; the host keeps windows, documents, input sessions, and motion tracks alive across images.

## Key files

- `package.bd` — package manifest
- `contract.bd` — public `Writer`, `Reader`, `Buf`, `Value`, `DecodeError`, `MorphSnapshot`, and `resume` API
- `handoff.bd` — framing offsets, kind widths, and field-walk codec internals
- `handoff_tests.bd` — unit tests

## Check & test

```sh
bdc check pkg/ui/handoff/
bdc test pkg/ui/handoff/
```
