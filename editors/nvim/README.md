# Bloody for Neovim

Filetype detection (`.bd` -> `bloody`) for Neovim 0.10+, and setup instructions for Tree-sitter highlighting, which needs Neovim 0.11+.

Language server configuration (`bdc lsp`) is planned for a follow-up release; this directory provides filetype detection and syntax setup only.

## 1. Filetype detection

### With `lazy.nvim` (local checkout)

```lua
{
  dir = "/path/to/bloody/editors/nvim",
  name = "bloody.nvim",
}
```

### With `lazy.nvim` (from GitHub)

```lua
{
  "awfixer/bloody",
  rtp = "editors/nvim",
}
```

### Manual (without a plugin manager)

Copy `ftdetect/bloody.lua` into `~/.config/nvim/ftdetect/bloody.lua`, or add this to `init.lua`:

```lua
vim.filetype.add({
  extension = { bd = "bloody" },
})
```

To enable `//` line comments with Neovim's built-in `gc` operator:

```lua
vim.api.nvim_create_autocmd("FileType", {
  pattern = "bloody",
  callback = function()
    vim.bo.commentstring = "// %s"
  end,
})
```

## 2. Tree-sitter parser and queries

Neovim 0.10 can't load this parser: it uses Tree-sitter ABI 15, and 0.10 reads only 13 and 14.

Generate the parser locally in `editors/tree-sitter/` with `npx tree-sitter generate` (`src/parser.c` is gitignored), then point `nvim-treesitter` at that local checkout.

Install the queries from `editors/tree-sitter/queries/`:

```sh
mkdir -p ~/.config/nvim/queries/bloody
cp editors/tree-sitter/queries/highlights.scm ~/.config/nvim/queries/bloody/
cp editors/tree-sitter/queries/indents.scm ~/.config/nvim/queries/bloody/
```

### `nvim-treesitter` (`main` branch, Neovim 0.12+)

```lua
vim.api.nvim_create_autocmd("User", {
  pattern = "TSUpdate",
  callback = function()
    require("nvim-treesitter.parsers").bloody = {
      install_info = {
        url = "/path/to/bloody/editors/tree-sitter",
        queries = "queries",
      },
    }
  end,
})
```

### `nvim-treesitter` (`master` branch, Neovim 0.11)

```lua
local parser_config = require("nvim-treesitter.parsers").get_parser_configs()
parser_config.bloody = {
  install_info = {
    url = "/path/to/bloody/editors/tree-sitter",
    files = { "src/parser.c", "src/scanner.c" },
    generate_requires_npm = false,
    requires_generate_from_grammar = false,
  },
  filetype = "bloody",
}
```

To build from a local `editors/tree-sitter/` checkout, first run `npx tree-sitter generate` there and replace `url` with `path = "/path/to/bloody/editors/tree-sitter"` (`main`) or `url = "/path/to/bloody/editors/tree-sitter"` (`master`).

Then run `:TSInstall bloody` inside Neovim.
