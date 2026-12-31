-- Runoob 教程书架：左侧目录树（分类 → 教程/书 → 章节）
local catalog = require("runoob.catalog")

local M = {}

local NS = vim.api.nvim_create_namespace("runoob_sidebar")
local state = {
  sidebars = {}, -- reader_buf -> sidebar state
  hooks = {},
  configured = false,
}

local function notify(msg, lvl)
  vim.notify("Runoob: " .. msg, lvl or vim.log.levels.INFO, { title = "runoob.nvim" })
end

local function setup_highlights()
  vim.api.nvim_set_hl(0, "RunoobTreeCategory", { link = "Directory", default = true })
  vim.api.nvim_set_hl(0, "RunoobTreeBook", { link = "Title", default = true })
  vim.api.nvim_set_hl(0, "RunoobTreeChapter", { link = "Normal", default = true })
  vim.api.nvim_set_hl(0, "RunoobTreeCurrent", { link = "Visual", default = true })
  vim.api.nvim_set_hl(0, "RunoobTreeTitle", { link = "Title", default = true })
end

local function set_lines(buf, lines)
  local old_mod = vim.bo[buf].modifiable
  local old_ro = vim.bo[buf].readonly
  local old_modified = vim.bo[buf].modified
  vim.bo[buf].readonly = false
  vim.bo[buf].modifiable = true
  vim.bo[buf].undolevels = -1
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].undolevels = -1
  vim.bo[buf].modifiable = old_mod
  vim.bo[buf].modified = old_modified
  vim.bo[buf].readonly = old_ro
end

local function find_section_for_tutorial(sections, tutorial_url)
  if not tutorial_url then return nil end
  for _, section in ipairs(sections or {}) do
    for _, tut in ipairs(section.tutorials or {}) do
      if tut.url == tutorial_url then
        return section, tut
      end
    end
  end
  return nil
end

local function render(st)
  if not (st and st.buf and vim.api.nvim_buf_is_valid(st.buf)) then return end
  local lines, meta = {}, {}
  local highlight_ranges = {}
  local current_line = nil

  for _, section in ipairs(st.sections or {}) do
    local cexpanded = st.expanded_categories[section.id] ~= false
    local prefix = (cexpanded and "▾ " or "▸ ") .. " "
    local line = prefix .. section.title .. (" (%d)"):format(#section.tutorials)
    lines[#lines + 1] = line
    meta[#meta + 1] = { kind = "category", section = section }
    highlight_ranges[#highlight_ranges + 1] = {
      row = #lines - 1,
      col = #prefix,
      end_col = #line,
      hl = "RunoobTreeCategory",
    }
    if cexpanded then
      for _, tut in ipairs(section.tutorials or {}) do
        local bexpanded = st.expanded_tutorials[tut.url] == true
        local bprefix = "  " .. (bexpanded and "▾ " or "▸ ") .. " "
        local bline = bprefix .. tut.title
        lines[#lines + 1] = bline
        meta[#meta + 1] = {
          kind = "book",
          tutorial = tut,
          category = section.title,
        }
        highlight_ranges[#highlight_ranges + 1] = {
          row = #lines - 1,
          col = #bprefix,
          end_col = #bline,
          hl = "RunoobTreeBook",
        }
        if bexpanded then
          local info = st.book_chapters[tut.url]
          local chapters = info and info.chapters or {}
          for idx, ch in ipairs(chapters) do
            local cprefix = "       "
            local cline = cprefix .. ch.title
            lines[#lines + 1] = cline
            meta[#meta + 1] = {
              kind = "chapter",
              tutorial = tut,
              category = section.title,
              chapter = ch,
              index = idx,
              chapters = chapters,
            }
            if st.current_url and ch.url == st.current_url then
              current_line = #lines
              highlight_ranges[#highlight_ranges + 1] = {
                row = #lines - 1,
                col = #cprefix,
                end_col = #cline,
                hl = "RunoobTreeCategory",
              }
            end
          end
        end
      end
    end
  end

  if #lines == 0 then
    lines = { "（没有教程目录）" }
    meta = { { kind = "empty" } }
  end

  set_lines(st.buf, lines)
  st.lines = lines
  st.meta = meta

  vim.api.nvim_buf_clear_namespace(st.buf, NS, 0, -1)
  if current_line then
    pcall(vim.api.nvim_buf_set_extmark, st.buf, NS, current_line - 1, 0, {
      end_row = current_line - 1,
      end_col = #lines[current_line],
      line_hl_group = "RunoobTreeCurrent",
    })
  end
  for _, r in ipairs(highlight_ranges) do
    pcall(vim.api.nvim_buf_set_extmark, st.buf, NS, r.row, r.col, {
      end_row = r.row,
      end_col = r.end_col,
      hl_group = r.hl,
    })
  end
end

local function current_meta(st)
  local win = st.win
  if not (win and vim.api.nvim_win_is_valid(win)) then return nil end
  local row = vim.api.nvim_win_get_cursor(win)[1]
  return st.meta[row], row
end

local function load_book(st, tut)
  if st.book_chapters[tut.url] then
    return st.book_chapters[tut.url]
  end
  local info, err = catalog.get_tutorial(tut.url, tut.title)
  if not info then
    notify("加载教程章节失败: " .. tostring(err or tut.title), vim.log.levels.WARN)
    return nil
  end
  st.book_chapters[tut.url] = info
  return info
end

local function activate_node(st)
  local meta, row = current_meta(st)
  if not meta then return end
  if meta.kind == "category" then
    st.expanded_categories[meta.section.id] = st.expanded_categories[meta.section.id] == false
    render(st)
    if st.win and vim.api.nvim_win_is_valid(st.win) then
      vim.api.nvim_win_set_cursor(st.win, { math.min(row, #st.lines), 0 })
    end
  elseif meta.kind == "book" then
    local tut = meta.tutorial
    if st.expanded_tutorials[tut.url] then
      st.expanded_tutorials[tut.url] = false
      render(st)
      if st.win and vim.api.nvim_win_is_valid(st.win) then
        vim.api.nvim_win_set_cursor(st.win, { math.min(row, #st.lines), 0 })
      end
    else
      local info = load_book(st, tut)
      if not info then return end
      st.expanded_tutorials[tut.url] = true
      render(st)
      if st.win and vim.api.nvim_win_is_valid(st.win) then
        -- 展开后把光标移到该书的第一个章节
        local next_row = math.min(row + 1, #st.lines)
        vim.api.nvim_win_set_cursor(st.win, { next_row, 0 })
      end
    end
  elseif meta.kind == "chapter" then
    local tutorial = {
      title = meta.tutorial.title,
      url = meta.tutorial.url,
      chapters = meta.chapters,
      category = meta.category,
    }
    if state.hooks.open_chapter then
      state.hooks.open_chapter(st.reader_buf, tutorial, meta.chapter, meta.index)
    end
    st.current_url = meta.chapter.url
    render(st)
    local rw = st.reader_win
    if rw and vim.api.nvim_win_is_valid(rw) then
      vim.api.nvim_set_current_win(rw)
    end
  end
end

local function collapse_node(st)
  local meta, row = current_meta(st)
  if not meta then return end
  if meta.kind == "book" and st.expanded_tutorials[meta.tutorial.url] then
    st.expanded_tutorials[meta.tutorial.url] = false
    render(st)
    if st.win and vim.api.nvim_win_is_valid(st.win) then
      vim.api.nvim_win_set_cursor(st.win, { math.min(row, #st.lines), 0 })
    end
  elseif meta.kind == "category" and st.expanded_categories[meta.section.id] ~= false then
    st.expanded_categories[meta.section.id] = false
    render(st)
    if st.win and vim.api.nvim_win_is_valid(st.win) then
      vim.api.nvim_win_set_cursor(st.win, { math.min(row, #st.lines), 0 })
    end
  end
end

local function find_sidebar_win(reader_buf)
  local target = vim.api.nvim_get_current_win()
  local tab = vim.api.nvim_win_get_tabpage(target)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tab)) do
    if vim.api.nvim_win_is_valid(win) and vim.w[win].runoob_sidebar_reader == reader_buf then
      return win
    end
  end
  return nil
end

local function attach_sidebar_maps(st)
  local buf = st.buf
  local function map(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  map("<CR>", function() activate_node(st) end, "展开/打开")
  map("l", function() activate_node(st) end, "展开/打开")
  map("h", function() collapse_node(st) end, "收起")
  map("q", function() M.close(st.reader_buf) end, "关闭书架")
  map("<leader>e", function() M.close(st.reader_buf) end, "关闭 Runoob 书架")
  map("<Tab>", function()
    if st.reader_win and vim.api.nvim_win_is_valid(st.reader_win) then
      vim.api.nvim_set_current_win(st.reader_win)
    end
  end, "切换到阅读器")
  map("r", function()
    local sections, err = catalog.get_index({ force = true })
    if not sections then
      notify("刷新书架失败: " .. tostring(err or ""), vim.log.levels.WARN)
      return
    end
    st.sections = sections
    for _, section in ipairs(sections) do
      if st.expanded_categories[section.id] == nil then
        st.expanded_categories[section.id] = true
      end
    end
    render(st)
    notify("书架目录已刷新")
  end, "刷新书架")
end

local function focus_cursor_to_current(st)
  if not (st.win and vim.api.nvim_win_is_valid(st.win)) then return end
  local target = 1
  if st.current_url then
    for i, m in ipairs(st.meta or {}) do
      if m.kind == "chapter" and m.chapter and m.chapter.url == st.current_url then
        target = i
        break
      end
    end
  end
  pcall(vim.api.nvim_win_set_cursor, st.win, { target, 0 })
end

function M.close(reader_buf)
  local st = state.sidebars[reader_buf]
  if not st then return end
  state.sidebars[reader_buf] = nil
  if st.win and vim.api.nvim_win_is_valid(st.win) then
    pcall(vim.api.nvim_win_close, st.win, true)
  end
  if st.reader_win and vim.api.nvim_win_is_valid(st.reader_win) then
    pcall(vim.api.nvim_set_current_win, st.reader_win)
  end
end

function M.on_reader_closed(reader_buf)
  if state.sidebars[reader_buf] then
    M.close(reader_buf)
  end
end

--- 从阅读器窗口打开/关闭书架目录树
function M.toggle(reader_buf, reader_win, current_tutorial)
  if not state.configured then
    M.setup()
  end
  reader_buf = reader_buf or vim.api.nvim_get_current_buf()
  reader_win = reader_win or vim.api.nvim_get_current_win()
  if not (reader_win and vim.api.nvim_win_is_valid(reader_win)) then return end

  local existing = state.sidebars[reader_buf]
  if existing and existing.win and vim.api.nvim_win_is_valid(existing.win) then
    M.close(reader_buf)
    return
  end
  state.sidebars[reader_buf] = nil

  local sections, err = catalog.get_index()
  if not sections then
    notify("无法加载教程书架（需要联网）: " .. tostring(err or ""), vim.log.levels.WARN)
    return
  end

  local st = {
    reader_buf = reader_buf,
    reader_win = reader_win,
    sections = sections,
    expanded_categories = {},
    expanded_tutorials = {},
    book_chapters = {},
    current_url = vim.b[reader_buf] and vim.b[reader_buf].runoob_url or nil,
  }
  -- 默认展开所有分类，书列表像目录树一样直接可见
  for _, section in ipairs(sections) do
    st.expanded_categories[section.id] = true
  end

  -- 若当前正在阅读某本教程，自动展开所在分类与那本书
  if current_tutorial and current_tutorial.url then
    local section, tut = find_section_for_tutorial(sections, current_tutorial.url)
    if section and tut then
      st.expanded_categories[section.id] = true
      local info = catalog.get_cached_tutorial(tut.url) or {
        title = current_tutorial.title or tut.title,
        chapters = current_tutorial.chapters or {},
      }
      if info then
        st.book_chapters[tut.url] = info
        st.expanded_tutorials[tut.url] = true
      end
    end
  end

  -- 在阅读器左侧打开垂直分屏
  vim.api.nvim_set_current_win(reader_win)
  vim.cmd("topleft vsplit")
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(win, buf)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].buflisted = false
  vim.bo[buf].readonly = true
  vim.bo[buf].modifiable = false
  vim.bo[buf].filetype = "runoob-sidebar"
  vim.b[buf].runoob_buffer = true
  vim.b[buf].runoob_sidebar = true
  vim.w[win].runoob_sidebar_reader = reader_buf
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = true
  vim.wo[win].winfixwidth = true
  vim.wo[win].winbar = "%#RunoobTreeTitle#  Runoob 书架 %=%*"
  local width = math.max(28, math.min(38, math.floor(vim.o.columns * 0.28)))
  pcall(vim.api.nvim_win_set_width, win, width)

  st.buf = buf
  st.win = win
  state.sidebars[reader_buf] = st
  attach_sidebar_maps(st)
  render(st)
  focus_cursor_to_current(st)
  vim.api.nvim_set_current_win(win)

  vim.api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    buffer = buf,
    once = true,
    callback = function()
      if state.sidebars[reader_buf] and state.sidebars[reader_buf].buf == buf then
        state.sidebars[reader_buf] = nil
      end
    end,
  })
end

--- 阅读器切换章节后同步当前高亮
function M.update_current(reader_buf, url, tutorial)
  local st = state.sidebars[reader_buf]
  if not st then return end
  st.current_url = url
  if tutorial and tutorial.url then
    local section, tut = find_section_for_tutorial(st.sections, tutorial.url)
    if section and tut then
      st.expanded_categories[section.id] = true
      st.book_chapters[tutorial.url] = {
        title = tutorial.title or tut.title,
        chapters = tutorial.chapters or {},
      }
      st.expanded_tutorials[tutorial.url] = true
    end
  end
  local cur_win = st.win and vim.api.nvim_win_is_valid(st.win) and vim.api.nvim_win_get_cursor(st.win)[1] or nil
  render(st)
  if cur_win and st.win and vim.api.nvim_win_is_valid(st.win) and cur_win <= #st.lines then
    pcall(vim.api.nvim_win_set_cursor, st.win, { cur_win, 0 })
  end
end

function M.is_open(reader_buf)
  local st = state.sidebars[reader_buf or vim.api.nvim_get_current_buf()]
  return st ~= nil and st.win and vim.api.nvim_win_is_valid(st.win)
end

function M.setup(opts)
  opts = opts or {}
  state.hooks.open_chapter = opts.open_chapter or state.hooks.open_chapter
  setup_highlights()
  if state.configured then return end
  state.configured = true
end

return M
