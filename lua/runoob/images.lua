-- Strongly buffer/window-bound image rendering for Runoob pages.
-- Uses Neovim 0.13 vim.ui.img (Kitty graphics protocol), hides under floating
-- windows and follows window splits/scrolls/resizes.
local M = {}

local uv = vim.uv or vim.loop
local state = {
  pages = {}, -- buf -> { gen, items, placements, augroup }
}
local downloading = {}
local cell_cache
local supported_cache
local CACHE_DIR = vim.fn.stdpath("cache") .. "/runoob/images"

local function img_supported()
  if supported_cache ~= nil then return supported_cache end
  supported_cache = false
  if not (vim.ui and vim.ui.img and vim.ui.img.set and type(vim.ui.img._supported) == "function") then
    return false
  end
  local ok, supported = pcall(vim.ui.img._supported, { timeout = 400 })
  supported_cache = ok and supported == true
  return supported_cache
end

local function cell_size()
  if cell_cache then return cell_cache end
  local dw, dh = 9, 18
  pcall(function()
    local ffi = require("ffi")
    pcall(ffi.cdef, [[
      typedef struct { unsigned short row, col, xpixel, ypixel; } runoob_winsize_t;
    ]])
    pcall(ffi.cdef, [[ int ioctl(int, int, ...); ]])
    if ffi.os == "Linux" then
      local sz = ffi.new("runoob_winsize_t")
      if ffi.C.ioctl(1, 0x5413, sz) == 0 and sz.col > 0 and sz.row > 0 and sz.xpixel > 0 and sz.ypixel > 0 then
        dw = sz.xpixel / sz.col
        dh = sz.ypixel / sz.row
      end
    end
  end)
  cell_cache = { width = dw, height = dh }
  return cell_cache
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local d = f:read("*a")
  f:close()
  return d
end

local function png_dims(path)
  local h = read_file(path)
  if not h or #h < 24 or h:sub(1, 8) ~= "\137PNG\r\n\26\n" then return nil end
  local w = h:byte(17) * 16777216 + h:byte(18) * 65536 + h:byte(19) * 256 + h:byte(20)
  local hh = h:byte(21) * 16777216 + h:byte(22) * 65536 + h:byte(23) * 256 + h:byte(24)
  return w, hh
end

local function ensure_image(url, cb)
  local hash = vim.fn.sha256(url):sub(1, 24)
  local png = CACHE_DIR .. "/" .. hash .. ".png"
  if vim.fn.filereadable(png) == 1 then
    cb(png)
    return
  end
  if downloading[url] then
    table.insert(downloading[url], cb)
    return
  end
  downloading[url] = { cb }
  vim.fn.mkdir(CACHE_DIR, "p")
  local tmp = CACHE_DIR .. "/" .. hash .. ".download"
  vim.system({
    "curl", "-fsSL", "--max-time", "25", "-A",
    "Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/123.0",
    "-e", "https://www.runoob.com/",
    "-o", tmp, url,
  }, {}, function(res)
    vim.schedule(function()
      local ok = false
      if res.code == 0 and vim.fn.filereadable(tmp) == 1 then
        local data = read_file(tmp)
        if data and data:sub(1, 8) == "\137PNG\r\n\26\n" then
          os.rename(tmp, png)
          ok = vim.fn.filereadable(png) == 1
        else
          local convert = vim.fn.executable("magick") == 1 and "magick"
            or (vim.fn.executable("convert") == 1 and "convert" or nil)
          if convert then
            local cmd = convert == "magick" and { "magick", tmp, "png:" .. png }
              or { "convert", tmp, png }
            local out = vim.system(cmd, { text = true }):wait(15000)
            ok = out.code == 0 and vim.fn.filereadable(png) == 1
          end
        end
      end
      if vim.fn.filereadable(tmp) == 1 then pcall(os.remove, tmp) end
      local cbs = downloading[url] or {}
      downloading[url] = nil
      for _, fn in ipairs(cbs) do pcall(fn, ok and png or nil) end
    end)
  end)
end

local function clear_placements(entry)
  for _, p in ipairs(entry.placements or {}) do
    pcall(vim.ui.img.del, p.id)
  end
  entry.placements = {}
end

local function buf_windows(buf)
  local out = {}
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then return out end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(vim.api.nvim_get_current_tabpage())) do
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf
      and vim.api.nvim_win_get_config(win).relative == "" then
      out[#out + 1] = win
    end
  end
  return out
end

local function first_buf_window(buf)
  return buf_windows(buf)[1]
end

local function overlay_rects()
  local rects = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(vim.api.nvim_get_current_tabpage())) do
    if vim.api.nvim_win_is_valid(win) then
      local cfg = vim.api.nvim_win_get_config(win)
      if cfg.relative ~= "" or vim.fn.win_gettype(win) == "popup" then
        local info = vim.fn.getwininfo(win)[1]
        if info and info.winrow and info.wincol and info.width and info.height then
          rects[#rects + 1] = {
            top = info.winrow, left = info.wincol,
            bottom = info.winrow + info.height - 1,
            right = info.wincol + info.width - 1,
          }
        end
      end
    end
  end
  return rects
end

local function overlaps_any(rect, rects)
  for _, o in ipairs(rects) do
    if not (rect.bottom < o.top or rect.top > o.bottom or rect.right < o.left or rect.left > o.right) then
      return true
    end
  end
  return false
end

local function place(buf)
  local entry = state.pages[buf]
  if not entry then return end
  if not vim.api.nvim_buf_is_valid(buf) then
    clear_placements(entry)
    return
  end
  local desired = {}
  local overlays = overlay_rects()
  if #entry.items > 0 then
    for _, win in ipairs(buf_windows(buf)) do
      local info = vim.fn.getwininfo(win)[1]
      local pos = info and vim.fn.win_screenpos(win) or nil
      if info and pos and pos[1] > 0 and pos[2] > 0 then
        local textoff = info.textoff or 0
        local width = vim.api.nvim_win_get_width(win) - textoff
        local height = vim.api.nvim_win_get_height(win)
        if width >= 5 and height >= 2 then
          local base_row, base_col = pos[1], pos[2] + textoff
          local bottom = base_row + height - 1
          for _, item in ipairs(entry.items) do
            if item.data and item.cols > 0 and item.rows > 0 then
              local sp = vim.fn.screenpos(win, item.line_start, 1)
              if sp and sp.row and sp.row >= base_row and sp.row <= bottom then
                -- 窗口变窄/分屏后按当前窗口宽度等比缩小，绝不超过窗口可用宽度
                local pcols = math.min(item.cols, width)
                local scale = pcols / math.max(item.cols, 1)
                local prows = math.max(1, math.floor(item.rows * scale + 0.5))
                if sp.row + prows - 1 <= bottom then
                  local col = base_col + math.max(0, math.floor((width - pcols) / 2))
                  local rect = {
                    top = sp.row, left = col,
                    bottom = sp.row + prows - 1,
                    right = col + pcols - 1,
                  }
                  if not overlaps_any(rect, overlays) then
                    desired[#desired + 1] = {
                      key = tostring(win) .. ":" .. tostring(item.id or item.line_start),
                      win = win, row = sp.row, col = col,
                      width = pcols, height = prows, data = item.data,
                    }
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  local old = {}
  for _, p in ipairs(entry.placements or {}) do old[p.key] = p end
  local new = {}
  for _, d in ipairs(desired) do
    local p = old[d.key]
    if p and p.win == d.win and p.row == d.row and p.col == d.col
      and p.width == d.width and p.height == d.height then
      old[d.key] = nil
      new[#new + 1] = p
    else
      if p then
        pcall(vim.ui.img.del, p.id)
        old[d.key] = nil
      end
      local ok, id = pcall(vim.ui.img.set, d.data, {
        row = d.row, col = d.col, width = d.width, height = d.height, zindex = 12,
      })
      if ok and type(id) == "number" then
        d.id = id
        new[#new + 1] = d
      end
    end
  end
  for _, p in pairs(old) do pcall(vim.ui.img.del, p.id) end
  entry.placements = new
end

local scheduled = false
function M.refresh_all()
  if scheduled then return end
  scheduled = true
  vim.schedule(function()
    scheduled = false
    for buf, entry in pairs(state.pages) do
      if vim.api.nvim_buf_is_valid(buf) then
        place(buf)
      else
        clear_placements(entry)
        state.pages[buf] = nil
      end
    end
  end)
end

local function cleanup(buf)
  local entry = state.pages[buf]
  if entry then
    clear_placements(entry)
    state.pages[buf] = nil
  end
end

function M.render(buf, win)
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then return end
  if not img_supported() then
    local existing = state.pages[buf]
    if existing then
      clear_placements(existing)
      existing.items = {}
    end
    return
  end
  if not (win and vim.api.nvim_win_is_valid(win)) then win = first_buf_window(buf) end
  if not win then return end
  local entry = state.pages[buf]
  if not entry then
    entry = { gen = 0, items = {}, placements = {} }
    state.pages[buf] = entry
  end
  clear_placements(entry)
  entry.gen = entry.gen + 1
  local gen = entry.gen
  entry.items = {}

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local found = {}
  for i, line in ipairs(lines) do
    local alt, url = line:match("!%[([^%]]*)%]%(([^%)]+)%)")
    if not url then
      alt, url = line:match("%[img%]%(([^%)]+)%)"), "img"
      if alt then alt, url = "img", alt end
    end
    if url and url:match("^https?://") then
      found[#found + 1] = { line = i, url = url, alt = alt or "image" }
    end
  end
  if #found == 0 then return end

  local results, pending = {}, #found
  for idx, item in ipairs(found) do
    ensure_image(item.url, function(path)
      results[idx] = path
      pending = pending - 1
      if pending == 0 then
        vim.schedule(function()
          local cur = state.pages[buf]
          if not cur or cur.gen ~= gen or not vim.api.nvim_buf_is_valid(buf) then return end
          local info = vim.fn.getwininfo(win)[1]
          local textoff = info and info.textoff or 0
          local avail_cols = math.max(20, (info and vim.api.nvim_win_get_width(win) or 80) - textoff - 2)
          local cell = cell_size()
          local items = {}
          local old_mod = vim.api.nvim_get_option_value("modifiable", { buf = buf })
          local old_ul = vim.api.nvim_get_option_value("undolevels", { buf = buf })
          local old_ro = vim.api.nvim_get_option_value("readonly", { buf = buf })
          local old_modified = vim.api.nvim_get_option_value("modified", { buf = buf })
          pcall(vim.api.nvim_set_option_value, "readonly", false, { buf = buf })
          pcall(vim.api.nvim_set_option_value, "modifiable", true, { buf = buf })
          pcall(vim.api.nvim_set_option_value, "undolevels", -1, { buf = buf })
          for idx2 = #found, 1, -1 do
            local f = found[idx2]
            local png = results[idx2]
            if png then
              local pw, ph = png_dims(png)
              local data = read_file(png)
              if pw and ph and data and pw > 0 and ph > 0 then
                local nat_cols = pw / cell.width
                local nat_rows = ph / cell.height
                local max_rows = math.min(20, math.max(4, math.floor(vim.o.lines * 0.35)))
                local scale = math.min(avail_cols / math.max(nat_cols, 1), max_rows / math.max(nat_rows, 1), 1.25)
                local cols = math.max(4, math.floor(nat_cols * scale))
                local rows = math.max(1, math.floor(nat_rows * scale))
                cols = math.min(cols, avail_cols)
                rows = math.max(1, math.min(rows, max_rows))
                local blanks = {}
                for j = 1, rows do blanks[j] = "" end
                local caption = " " .. (f.alt ~= "" and f.alt or "图片")
                -- 自下而上插入：上方图片插入的占位空行会把下方已记录的图片行号整体下推
                for _, prev in ipairs(items) do
                  prev.line_start = prev.line_start + rows
                end
                vim.api.nvim_buf_set_lines(buf, f.line - 1, f.line, false, { caption, unpack(blanks) })
                items[#items + 1] = {
                  id = idx2, line_start = f.line + 1,
                  cols = cols, rows = rows, data = data,
                }
              end
            end
          end
          pcall(vim.api.nvim_set_option_value, "undolevels", old_ul, { buf = buf })
          pcall(vim.api.nvim_set_option_value, "modifiable", old_mod, { buf = buf })
          pcall(vim.api.nvim_set_option_value, "modified", old_modified, { buf = buf })
          pcall(vim.api.nvim_set_option_value, "readonly", old_ro, { buf = buf })
          table.sort(items, function(a, b) return a.line_start < b.line_start end)
          cur.items = items
          place(buf)
        end)
      end
    end)
  end
end

function M.setup()
  local grp = vim.api.nvim_create_augroup("runoob_images", { clear = true })
  for _, ev in ipairs({ "WinNew", "WinClosed", "WinResized", "WinScrolled", "TabEnter", "TabLeave", "WinEnter", "BufWinEnter", "BufWinLeave", "VimResized" }) do
    vim.api.nvim_create_autocmd(ev, { group = grp, callback = function()
      if ev == "VimResized" then cell_cache = nil end
      M.refresh_all()
    end })
  end
  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = grp,
    callback = function(ev) cleanup(ev.buf) end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = grp,
    callback = function()
      for _, e in pairs(state.pages) do clear_placements(e) end
    end,
  })
end

return M
