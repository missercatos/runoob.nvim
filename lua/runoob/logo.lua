-- Runoob 专属标题风格：实心块面 ASCII 字形 + 白 -> 绿 渐变
-- 用实心 █ 填满笔画（不是细线 ASCII 骨架），但字形与 Leetcode 半块像素、
-- ARKVIM ANSI Shadow 都不同；按窗口宽度自动选择 banner / compact / tiny 字形。
local M = {}

local ART = {
  banner = {
    "██████  █     █ █     █ ███████ ███████ ██████       █████  ███████ █     █",
    "█     █ █     █ ██    █ █     █ █     █ █     █     █     █ █     █ ██   ██",
    "█     █ █     █ █ █   █ █     █ █     █ █     █     █       █     █ █ █ █ █",
    "██████  █     █ █  █  █ █     █ █     █ ██████      █       █     █ █  █  █",
    "█   █   █     █ █   █ █ █     █ █     █ █     █ ███ █       █     █ █     █",
    "█    █  █     █ █    ██ █     █ █     █ █     █ ███ █     █ █     █ █     █",
    "█     █  █████  █     █ ███████ ███████ ██████  ███  █████  ███████ █     █",
  },
  compact = {
    "████  █   █ █   █  ███   ███  ████      ███   ███  █   █",
    "█   █ █   █ ██  █ █   █ █   █ █   █    █   █ █   █ ██ ██",
    "█   █ █   █ ██  █ █   █ █   █ █   █    █     █   █ █ █ █",
    "████  █   █ █ █ █ █   █ █   █ ████     █     █   █ █ █ █",
    "█ █   █   █ █  ██ █   █ █   █ █   █    █     █   █ █   █",
    "█  █  █   █ █  ██ █   █ █   █ █   █ ██ █   █ █   █ █   █",
    "█   █  ███  █   █  ███   ███  ████  ██  ███   ███  █   █",
  },
  tiny = {
    "██  █ █ █ █ ███ ███ ██     ███ ███ █ █",
    "█ █ █ █ ███ █ █ █ █ █ █    █   █ █ ███",
    "██  █ █ █ █ █ █ █ █ ██     █   █ █ █ █",
    "█ █ █ █ █ █ █ █ █ █ █ █    █   █ █ █ █",
    "█ █ ███ █ █ ███ ███ ██   █ ███ ███ █ █",
  },
}
local ORDER = { "banner", "compact", "tiny" }

local GRADIENT_STOPS = {
  { pos = 0.0, rgb = { 255, 255, 255 } }, -- white
  { pos = 0.55, rgb = { 214, 247, 224 } }, -- pale green
  { pos = 1.0, rgb = { 139, 195, 74 } }, -- runoob green
}

local function clamp(v, lo, hi)
  return math.max(lo, math.min(hi, v))
end

local function to_hex(r, g, b)
  local function c(v)
    return math.floor(clamp(v, 0, 255) + 0.5)
  end
  return string.format("#%02x%02x%02x", c(r), c(g), c(b))
end

local function gradient_color(t)
  t = clamp(t or 0, 0, 1)
  local a, b = GRADIENT_STOPS[1], GRADIENT_STOPS[#GRADIENT_STOPS]
  for i = 1, #GRADIENT_STOPS - 1 do
    local s1, s2 = GRADIENT_STOPS[i], GRADIENT_STOPS[i + 1]
    if t >= s1.pos and t <= s2.pos then
      a, b = s1, s2
      break
    end
  end
  local span = math.max(b.pos - a.pos, 1e-6)
  local f = clamp((t - a.pos) / span, 0, 1)
  return to_hex(
    a.rgb[1] + (b.rgb[1] - a.rgb[1]) * f,
    a.rgb[2] + (b.rgb[2] - a.rgb[2]) * f,
    a.rgb[3] + (b.rgb[3] - a.rgb[3]) * f
  )
end

local function chars(str)
  local out = {}
  for _, ch in ipairs(vim.fn.split(str, "\\zs")) do
    out[#out + 1] = ch
  end
  return out
end

local function display_width(str)
  return vim.fn.strdisplaywidth(str)
end

local function variant_width(rows)
  local w = 0
  for _, row in ipairs(rows) do
    w = math.max(w, display_width(row))
  end
  return w
end

local WIDTHS = {}
for name, rows in pairs(ART) do
  WIDTHS[name] = variant_width(rows)
end

local function refresh_highlights(variant, width)
  for x = 1, width do
    local t = width > 1 and (x - 1) / (width - 1) or 0
    vim.api.nvim_set_hl(0, "RunoobLogoInk_" .. variant .. "_" .. x, { fg = gradient_color(t) })
  end
end

--- 生成大标题行（含 extmark spans）
--- @param win_width integer
--- @return { lines: string[], spans: table[][], width: integer, height: integer, with_com: boolean, variant: string }
function M.render(win_width)
  local variant, rows
  for _, name in ipairs(ORDER) do
    if win_width >= WIDTHS[name] + 2 then
      variant = name
      rows = ART[name]
      break
    end
  end
  if not rows then
    variant = "plain"
    rows = { "RUNOOB.COM" }
  end

  local width = variant_width(rows)
  refresh_highlights(variant, width)

  local spans = {}
  for ri, row in ipairs(rows) do
    local row_spans = {}
    local col = 0
    local byte_col = 0
    for _, ch in ipairs(chars(row)) do
      col = col + 1
      local b = #ch
      if ch ~= " " then
        row_spans[#row_spans + 1] = {
          byte_col,
          byte_col + b,
          "RunoobLogoInk_" .. variant .. "_" .. math.min(col, width),
        }
      end
      byte_col = byte_col + b
    end
    spans[ri] = row_spans
  end

  return {
    lines = rows,
    spans = spans,
    width = width,
    height = #rows,
    with_com = true,
    variant = variant,
  }
end

return M
