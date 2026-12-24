# abi

`@derive(abi.C, abi.Metal, abi.Wgsl, abi.Hlsl)` layout calculation and prototype/header generation for C11, Metal, WGSL, and HLSL. Pure Bloody (`caps: []`, no C sources).

## Files

- `bridge_derive.bd`, `crossing.bd` — derive expansion and ABI crossing checks
- `c_header.bd`, `c_layout.bd`, `c_names.bd`, `c_proto.bd` — C11 layout, naming, prototypes, and header emission
- `shader_decl.bd`, `type_spell.bd` — shader buffer/struct declarations and type spelling

## Tests

```sh
bdc check pkg/abi/
bdc test pkg/abi/
```
