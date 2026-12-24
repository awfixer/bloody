# ui.authority

Pure, zero-FFI kernel for synchronous control lifetimes, displayed input routes, and request admission (`namespace ui.authority`; `caps: []`). Keeps resident input addresses independent of declaration order and code images across windows and frames.

## Key files

- `package.bd` — package manifest
- `contract.bd` — public contract types (`ControlRegistry`, `DisplayedLatch`, `Owner`, `Target`, `Right`, `Ticket`, `RouteTable`)
- `authority.bd` — `Registry` and `Pipeline` state backing owner lifetimes and request tickets
- `picking.bd` — region picking (`pick_region`, `pick_region_below`), control/field lookup, and `check_right`
- `authority_tests.bd` — unit tests

## Check & test

```sh
bdc check pkg/ui/authority/
bdc test pkg/ui/authority/
```
