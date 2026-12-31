# runoob.nvim

A tiny online ebook reader for [runoob.com](https://www.runoob.com/) inside Neovim.

## Features

- `:Runoob` / `:runoob` opens the home page with a RUNOOB.COM ASCII logo
  (RUNOOB in white, .COM in green).
- `p` on the home page selects a tutorial (category → tutorial).
- `<leader>ff` opens the chapter picker with nested URL paths
  (e.g. `/python3/python3-intro`).
- `<Shift-h>` / `<Shift-l>` switch to the previous / next chapter.
- `<leader>rc` opens a split layout: online reader on the left,
  a normal writable Neovim buffer on the right for coding along.
- Reader buffers are read-only (`nofile`), so `:w` never saves the page;
  use `:q` to exit.
- Tutorial pages are converted from public HTML to Markdown; local test tools,
  notes and quiz sections are not included.
- Remote images are downloaded and rendered with Neovim's Kitty image API,
  strongly bound to the reader buffer/window and hidden when floating windows
  (pickers/notifications) overlap them.

## Requirements

- Neovim 0.13+ (for image rendering; text reading works on older versions)
- `curl`
- Optional: `magick` or `convert` for non-PNG images
- Network connection (online reader only, no offline cache)

## Install (lazy.nvim)

```lua
{
  dir = vim.fn.expand("~/Projects/runoob.nvim"),
  lazy = false,
  config = function(_, opts)
    require("runoob").setup(opts)
  end,
}
```

## Commands & keys

| Key / command | Action |
|---|---|
| `:Runoob` / `:runoob` | Open reader home page |
| `:RunoobSplit` | Left reader / right normal code buffer |
| `p` (home page) | Pick tutorial |
| `<space>ff` | Pick chapter |
| `<space>rc` | Open reader/code split |
| `<shift-h>` / `<shift-l>` | Previous / next chapter |
| `:q` | Close reader window |

Global defaults registered by `setup()`: `<leader>rr` opens the reader,
`<leader>rc` opens the reader/code split.
