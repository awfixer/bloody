# Bloody for VS Code

Syntax highlighting (`source.bloody`) and bracket/comment editing rules for the Bloody programming language, backed by TextMate (`bloody.tmLanguage.json`).

Works in VS Code, Cursor, Windsurf, and VSCodium.

## Features

- TextMate syntax highlighting for `.bd` files (keywords, contextual concurrency expressions, raw identifiers, scalars, nested `${...}` interpolation, line-aligned `"""` block strings, `r"..."`/`r#"..."#` raw strings, `b"..."`/`c"..."` literals, `0b`/`0o`/`0x` integer literals, attributes, and `//`/`///` comments).
- Auto-closing brackets and quotes, `//` line-comment toggling, and brace indentation rules.
- Language server support (`bdc lsp`) is planned for a follow-up release; this package provides syntax highlighting only.

## Install

### Package and install a `.vsix`

```sh
cd editors/textmate
bunx @vscode/vsce package
code --install-extension bloody-0.1.0.vsix
```

Substitute `cursor`, `windsurf`, or `codium` for `code` as needed.

### Local symlink (development)

```sh
ln -s "$(pwd)/editors/textmate" ~/.vscode/extensions/bloody
```

Reload the editor window after creating the symlink.

### Using the grammar elsewhere (Shiki, etc.)

`bloody.tmLanguage.json` is a standalone TextMate grammar with scope `source.bloody` and can be loaded directly into Shiki or any compatible highlighter.

## License

MIT — see [LICENSE](./LICENSE).
