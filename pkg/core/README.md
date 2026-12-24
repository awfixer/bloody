# core

Relocatable workspace member (`namespace bloody_core`) providing shared value types and content-addressed helpers for assets, snapshots, caching, identity, and queries. Consumers can mount this directory under any name.

## Files

- `assets.bd` — relative UTF-8 asset paths and namespace path mapping
- `cache.bd`, `store.bd` — content-addressed digests and storage helpers
- `identity.bd`, `query.bd`, `snapshot.bd` — identifiers, queries, and snapshot records

## Tests

```sh
bdc check pkg/core/
bdc test pkg/core/
```
