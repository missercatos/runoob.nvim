-- ARKVIM 风格大标题：ANSI Shadow 字形 + 主题色板横向渐变 + 居中布局
local M = {}

local FONT = {
  R = {
    "██████╗ ",
    "██╔══██╗",
    "██████╔╝",
    "██╔══██╗",
    "██║  ██║",
    "╚═╝  ╚═╝",
  },
  U = {
    "██╗   ██╗",
    "██║   ██║",
    "██║   ██║",
    "██║   ██║",
    "╚██████╔╝",
    " ╚═════╝ ",
  },
  N = {
    "███╗   ██╗",
    "████╗  ██║",
    "██╔██╗ ██║",
    "██║╚██╗██║",
    "██║ ╚████║",
    "╚═╝  ╚═══╝",
  },
  O = {
    " ██████╗ ",
    "██╔═══██╗",
    "██║   ██║",
    "██║   ██║",
    "╚██████╔╝",
    " ╚═════╝ ",
  },
  B = {
    "██████╗ ",
    "██╔══██╗",
    "██████╔╝",
    "██╔══██╗",
    "██████╔╝",
    "╚═════╝ ",
  },
  C = {
    " ██████╗",
    "██╔════╝",
    "██║     ",
    "██║     ",
    "╚██████╗",
    " ╚═════╝",
  },
  M = {
    "███╗   ███╗",
    "████╗ ████║",
    "██╔████╔██║",
    "██║╚██╔╝██║",
    "██║ ╚═╝ ██║",
    "╚═╝     ╚═╝",
  },
  ["."] = {
    "    ",
    "    ",
    "    ",
    "    ",
    "██╗ ",
    "╚═╝ ",
  },
}

local FALLBACK_COLORS = { "#7dcfff", "#7aa2f7", "#73daca" }

local function parse_hex(hex)
  if type(hex) ~= "string" then return nil end
  local s = hex:gsub("^#", "")
  if #s ~= 6 then return nil end
  local r = tonumber(s:sub(1, 2), 16)
  local g = tonumber(s:sub(3, 4), 16)
  local b = tonumber(s:sub(5, 6), 16)
  if not r or not g or not b then return nil end
  return r, g, b
end

local function to_hex(r, g, b)
  local function clamp(v)
    return math.max(0, math.min(255, math.floor(v + 0.5)))
  end
  return string.format("#%02x%02x%02x", clamp(r), clamp(g), clamp(b))
end

local function palette_colors()
  local ok_theme, theme = pcall(require, "arkvim.theme")
  local name
  local ok_settings, settings = pcall(require, "arkvim.settings")
  if ok_settings then
    local ok, cfg = pcall(settings.get)
    if ok and cfg then
      name = cfg.theme and cfg.theme.palette
    end
  end
  if ok_theme then
    local ok, colors = pcall(theme.read_palette, name)
    if ok and colors and #colors > 0 then
      return colors
    end
  end
  return FALLBACK_COLORS
end

local function gradient_fn(colors)
  local rgb = {}
  for _, hex in ipairs(colors or {}) do
    local r, g, b = parse_hex(hex)
    if r then rgb[#rgb + 1] = { r, g, b } end
  end
  if #rgb == 0 then
    for _, hex in ipairs(FALLBACK_COLORS) do
      local r, g, b = parse_hex(hex)
      rgb[#rgb + 1] = { r, g, b }
    end
  end
  local seg = math.max(#rgb - 1, 1)
  return function(t)
    t = math.max(0, math.min(1, t or 0))
    if #rgb == 1 then
      local c = rgb[1]
      return to_hex(c[1], c[2], c[3])
    end
    local pos = t * seg
    local idx = math.min(math.floor(pos), seg - 1) + 1
    local f = pos - (idx - 1)
    local a, b = rgb[idx], rgb[idx + 1]
    return to_hex(a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f)
  end
end

local function build_word(word)
  local rows = {}
  for i = 1, 6 do rows[i] = "" end
  for idx = 1, #word do
    local glyph = FONT[word:sub(idx, idx)]
    if glyph then
      for i = 1, 6 do
        rows[i] = rows[i] .. (idx > 1 and " " or "") .. glyph[i]
      end
    end
  end
  return rows
end

local RUNOOB = build_word("RUNOOB")
local COM = build_word(".COM")
local RUNOOB_W = vim.fn.strdisplaywidth(RUNOOB[1])
local COM_W = vim.fn.strdisplaywidth(COM[1])

local function chars(str)
  local out = {}
  for _, ch in ipairs(vim.fn.split(str, "\\zs")) do
    out[#out + 1] = ch
  end
  return out
end

local function refresh_highlights()
  local gradient = gradient_fn(palette_colors())
  for x = 1, RUNOOB_W do
    local t = RUNOOB_W > 1 and (x - 1) / (RUNOOB_W - 1) or 0
    vim.api.nvim_set_hl(0, "RunoobLogoGrad" .. x, { fg = gradient(t) })
  end
  vim.api.nvim_set_hl(0, "RunoobLogoCom", { fg = "#8bc34a" })
  vim.api.nvim_set_hl(0, "RunoobLogoComDim", { fg = "#8bc34a", italic = true })
end

--- 生成大标题行（含 extmark spans）
--- @param win_width integer
--- @return { lines: string[], spans: table[][], width: integer, height: integer }
function M.render(win_width)
  refresh_highlights()
  local with_com = win_width >= (RUNOOB_W + 3 + COM_W + 2)
  local gap = "   "
  local lines, spans = {}, {}
  local total_w = with_com and (RUNOOB_W + #gap + COM_W) or RUNOOB_W
  for row = 1, 6 do
    local line = ""
    local row_spans = {}
    local byte_col = 0
    local run_chars = chars(RUNOOB[row])
    local run_bytes = 0
    for x, ch in ipairs(run_chars) do
      local b = #ch
      if ch ~= " " then
        row_spans[#row_spans + 1] = { byte_col, byte_col + b, "RunoobLogoGrad" .. x }
      end
      byte_col = byte_col + b
      run_bytes = run_bytes + b
    end
    line = line .. RUNOOB[row]
    if with_com then
      line = line .. gap
      byte_col = byte_col + #gap
      local com_chars = chars(COM[row])
      local com_byte_start = byte_col
      for _, ch in ipairs(com_chars) do
        byte_col = byte_col + #ch
      end
      row_spans[#row_spans + 1] = { com_byte_start, byte_col, "RunoobLogoCom" }
      line = line .. COM[row]
    end
    lines[row] = line
    spans[row] = row_spans
  end
  return { lines = lines, spans = spans, width = total_w, height = #lines, with_com = with_com }
end

return M
