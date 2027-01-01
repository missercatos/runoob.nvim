# runoob.nvim

A tiny online e-book reader for [runoob.com](https://www.runoob.com/) inside Neovim.

## Features

- `:Runoob` / `:runoob` opens a centered home page with a solid block-art
  **RUNOOB.COM** logo filled with a white → green gradient (distinct from
  LeetCode's half-block pixel style and ARKVIM's ANSI-shadow logo), plus hints.
  The logo automatically switches between banner / compact / tiny block fonts
  depending on window width.
- `p` on the home page picks a tutorial (category → tutorial).
- `e` opens a **Runoob bookshelf sidebar** (categories → tutorial books → chapters)
  instead of the local filesystem explorer; while reading a tutorial, the current
  book is expanded and the current chapter is highlighted.
- `<leader>ff` picks a chapter from the current tutorial; `<leader>fF` picks a
  chapter from **all** tutorials. Both reuse the Snacks picker layout with a
  right-hand preview pane.
- `<Shift-h>` / `<Shift-l>` switch to the previous / next chapter.
- `<leader>rc` opens or creates a local code file: you can choose the file type,
  directory (supports `~/...`) and file name. From the reader it opens in a right
  split; normal `:w`, `<leader>k` compile & run and `<leader>ft` terminal work on
  that real file.
- `<leader>fq` toggles a large centered floating terminal (hidden/reopened
  sessions keep their output); `<leader>ft` opens the bottom terminal. With no
  file open (for example on the reader home page), the directory defaults to the
  directory from which Neovim was started.
- Reader buffers are read-only (`nofile`), so `:w` never saves the page;
  `:q` exits. In reader buffers only Runoob-relevant keymaps are shown by
  which-key.
- Tutorial pages are converted from public HTML to Markdown; sidebars, ads,
  run-code buttons, notes, quizzes and online-tool sections are not included.
- Remote images are downloaded and rendered with Neovim's Kitty image API,
  strongly bound to the reader buffer/window and hidden when floating windows
  overlap them.

## Requirements

- Neovim 0.13+ (for image rendering; text reading works on older versions)
- `curl`
- Optional: `magick` or `convert` for non-PNG images
- Optional: Snacks.nvim for the `ff` / `fF` chapter pickers and `fq` terminal
  (falls back to `vim.ui.select` / plain editor pickers where possible)
- Network connection (online reader only, no offline article reading)

## Install (lazy.nvim)

```lua
{
  dir = vim.fn.expand("~/Projects/runoob.nvim"),
  lazy = false,
  opts = {},
  config = function(_, opts)
    require("runoob").setup(opts)
  end,
}
```

GitHub: <https://github.com/missercatos/runoob.nvim>

## Commands & keys

| Key / command | Action |
|---|---|
| `:Runoob` / `:runoob` | Open reader home page |
| `:Runoob [url/path]` | Open a tutorial URL or page path |
| `:RunoobFile` | Open or create a local code file |
| `:RunoobTree` | Toggle the Runoob bookshelf sidebar |
| `p` (home page) | Pick tutorial category → tutorial |
| `<space>e` | Toggle the Runoob bookshelf tree |
| `<space>ff` | Pick chapter in current tutorial |
| `<space>fF` | Pick chapter from all tutorials |
| `<space>fq` | Toggle big centered floating terminal |
| `<space>ft` | Bottom terminal (file dir / launch cwd) |
| `<space>k` | Compile & run current/last opened file |
| `<space>rc` | Open / create code file (type + `~/...` dir) |
| `<S-h>` / `<S-l>` | Previous / next chapter |
| `:q` | Close reader window |

Global defaults registered by `setup()`: `<leader>rr` opens the reader,
`<leader>rc` opens/creates a code file.
