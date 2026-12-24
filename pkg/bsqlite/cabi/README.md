# bsqlite.cabi

Exported C and WebAssembly ABI entry points (`bsqlite_*` functions and `BSQLITE_*` constants)
over pure `pkg/bsqlite`.

Separating these `@export` cdylib roots from `pkg/bsqlite` lets pure-Bloody packages import
`bsqlite` and `sql.sqlite` without FFI authority, callback allowlists, or non-entry
`provide { std.sys.SystemFs }` blocks.

```sh
bdc check pkg/bsqlite/cabi/
bdc test pkg/bsqlite/cabi/
bdc build bsqlite.cabi --cdylib --release --emit-header bloody_sqlite.h -o libbsqlite.so
```
