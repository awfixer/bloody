# brotli

Pure-Bloody RFC 7932 Brotli decoder with no capabilities and no FFI.

## Key exports

- `Error` (`Truncated`, `InvalidStream`, `OutputTooLarge`, `TrailingGarbage`), `DEFAULT_MAX_OUT` (`67_108_864`), and `Bits` (bit-stream reader) live in `brotli.bd`
- `decompress(input: [u8], max_out: u64) -> Vec<u8> fails { Error }` and `decompress_into(input: [u8], max_out: u64, mut out: Vec<u8>) -> u64 fails { Error }` live in `brotli/decode.bd` (alongside `fast`, `huffman`, `state`, and `tables` under `brotli/`)

## Tests

```sh
bdc check pkg/brotli/
bdc test pkg/brotli/
```
