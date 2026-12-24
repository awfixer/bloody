# pool

Generic, bounded, linear-safe resource pools (`Pool` and `KeyedPool`) with LIFO idle reuse, idle TTL and max-lifetime expiration, linear checkout tickets, and empty-bucket pruning. Pure Bloody with no FFI and no capabilities (`caps: []`).

## Files

- `pool.bd` — single-key `Pool`
- `keyed.bd` — multi-key `KeyedPool`
- `types.bd` — shared configuration and ticket types

## Tests

```sh
bdc check pkg/pool/
bdc test pkg/pool/
```
