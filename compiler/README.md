# Compiler

Bloody's compiler, written in Bloody. To change it, follow the [compiler workflow](../docs/compiler-workflow.md). To see what a directory holds, run `bdc map compiler/own --docs`.

## Pipeline map

| Stage | Directories |
| --- | --- |
| Front end (lex, parse, AST, ingest, resolve) | `syntax/`, `ingest/`, `resolve/`, `rewrite/` |
| Types, derives & compile-time eval | `check/`, `derive/`, `eval/`, `comptime/` |
| Ownership, CFG & BIR verification | `cfg/`, `own/`, `prove/`, `bir/`, `ir/` |
| Code generation, linking & backends | `codegen/`, `emit/`, `llvm/`, `asm/`, `link/`, `dev/`, `dev_arm64/`, `dev_x64/` |
| Store, query engine & serialization | `store_v2/`, `query/`, `codec/` |
| Driver, diagnostics, lint & tooling | `drive/`, `drive_core/`, `diag/`, `print/`, `lint/`, `find/`, `lsp/`, `runner/` |

## Quick check

- Change syntax: see `syntax/` and run `bdc test compiler/syntax/parse_expr_tests.bd` and `bdc test compiler/syntax/editor_drift_tests.bd`.
- Change ownership: see `own/` and run `bdc test compiler/own/strict_tests.bd`.
- Build a development compiler: `bdc build --dev bloody.drive.main -o /tmp/bdc-dev`.
