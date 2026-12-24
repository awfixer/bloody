# binfmt

Pure-Bloody readers and writers for native toolchain binary formats (`caps: []`, zero `unsafe`, zero `.copy()`). Every read is bounds-checked and malformed input returns a typed refusal or `None`.

## Files

- `elf64.bd` — ELF64 and `ar` archives
- `macho64.bd`, `codesign.bd` — Mach-O 64 and ad-hoc code signatures
- `pe.bd` — PE32 / PE32+
- `dwarf_line.bd` — DWARF line tables
- `x86_isa_scan.bd` — x86-64 instruction scanning
- `endian.bd`, `patch.bd` — endian helpers and binary patching

## Tests

```sh
bdc check pkg/binfmt/
bdc test pkg/binfmt/
```
