-- 章节选择器：优先复用 Snacks picker 的默认模板（左侧列表 + 右侧预览）
local M = {}

local function build_preview(item)
  local lines = {
    "# " .. (item.title or ""),
    "",
    "- 教程: " .. (item.book_title or "-"),
    "- 分类: " .. (item.category and item.category ~= "" and item.category or "-"),
    "- 路径: " .. (item.path or "-"),
    "- 位置: " .. tostring(item.chapter_index or "?") .. " / " .. tostring(item.total or "?"),
    "- URL: " .. (item.url or "-"),
    "",
    "按 <CR> 打开此章节",
  }
  return { text = table.concat(lines, "\n"), ft = "markdown", loc = false }
end

local function prepare_items(items)
  local out = {}
  for _, item in ipairs(items) do
    local copy = vim.deepcopy(item)
    copy.text = table.concat({
      copy.path or "",
      copy.title or "",
      copy.book_title or "",
      copy.category or "",
    }, " ")
    copy.preview = build_preview(copy)
    out[#out + 1] = copy
  end
  return out
end

local function format_item(item)
  local ret = {}
  if item.book_title and item.book_title ~= "" then
    ret[#ret + 1] = { item.book_title .. "  ", "Identifier" }
  end
  ret[#ret + 1] = { item.path or "", "Directory" }
  ret[#ret + 1] = { "  " }
  ret[#ret + 1] = { item.title or "", "Normal" }
  if item.chapter_index and item.total then
    ret[#ret + 1] = { ("  [%d/%d]"):format(item.chapter_index, item.total), "Comment" }
  end
  return ret
end

--- @param opts { title?: string, source?: string, on_select: fun(item: table) }
function M.pick(items, opts)
  opts = opts or {}
  items = prepare_items(items or {})
  if #items == 0 then
    vim.notify("Runoob: 没有可选择的章节", vim.log.levels.WARN, { title = "runoob.nvim" })
    return
  end

  local ok, snacks = pcall(require, "snacks")
  if ok and snacks and snacks.picker then
    snacks.picker({
      title = opts.title or "Runoob Chapters",
      source = opts.source or "runoob_chapters",
      items = items,
      format = format_item,
      preview = "preview",
      confirm = function(picker, item)
        if not item then return end
        picker:close()
        vim.schedule(function()
          pcall(opts.on_select, item)
        end)
      end,
    })
    return
  end

  vim.ui.select(items, {
    prompt = opts.title or "选择章节",
    format_item = function(item)
      return string.format("%s  %s  %s", item.path or "", item.title or "", item.book_title or "")
    end,
  }, function(item)
    if item then
      vim.schedule(function()
        pcall(opts.on_select, item)
      end)
    end
  end)
end

return M
