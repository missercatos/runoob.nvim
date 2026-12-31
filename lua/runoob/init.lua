local http = require("runoob.http")
local html = require("runoob.html")
local images = require("runoob.images")

local M = {}

local default_opts = {
  keymaps = true,
}

M.config = vim.deepcopy(default_opts)
local state = {
  buffers = {}, -- buf -> { kind = "main"|"page", tutorial, chapter_index, url, title }
  configured = false,
}

local MAIN_NS = vim.api.nvim_create_namespace("runoob_main")

local function notify(msg, lvl)
  vim.notify("Runoob: " .. msg, lvl or vim.log.levels.INFO, { title = "runoob.nvim" })
end

local function setup_highlights()
  vim.api.nvim_set_hl(0, "RunoobLogoWhite", { fg = "#ffffff", bold = true })
  vim.api.nvim_set_hl(0, "RunoobLogoGreen", { fg = "#8bc34a", bold = true })
  vim.api.nvim_set_hl(0, "RunoobTitle", { fg = "#7aa2f7", bold = true })
  vim.api.nvim_set_hl(0, "RunoobHint", { fg = "#a9b1d6" })
  vim.api.nvim_set_hl(0, "RunoobKey", { fg = "#7aa2f7", bold = true })
end

local function buffer_state(buf)
  return state.buffers[buf or vim.api.nvim_get_current_buf()]
end

local function set_reader_opts(buf, filetype)
  vim.bo[buf].readonly = false
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].buflisted = false
  vim.bo[buf].undolevels = -1
  vim.bo[buf].modifiable = true
  vim.bo[buf].filetype = filetype or "runoob"
end

local function finish_readonly(buf)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.bo[buf].readonly = true
end

local function win_opts(win)
  if not (win and vim.api.nvim_win_is_valid(win)) then return end
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].spell = false
  vim.wo[win].list = false
  vim.wo[win].conceallevel = 0
end

local LOGO_FONT = {
  R = { "████ ", "██ ██", "████ ", "██ ██", "██ ██" },
  U = { "██ ██", "██ ██", "██ ██", "██ ██", " ███ " },
  N = { "██  ██", "███ ██", "██ ███", "██  ██", "██  ██" },
  O = { " ███ ", "██ ██", "██ ██", "██ ██", " ███ " },
  B = { "████ ", "██ ██", "████ ", "██ ██", "████ " },
  C = { " ████", "██   ", "██   ", "██   ", " ████" },
  M = { "██   ██", "███ ███", "██ █ ██", "██   ██", "██   ██" },
  ["."] = { "  ", "  ", "  ", "  ", "██" },
}

local function build_word(word, gap)
  local rows = {}
  for i = 1, 5 do rows[i] = "" end
  for idx, ch in ipairs(vim.split(word, "", { plain = true })) do
    local glyph = LOGO_FONT[ch]
    if glyph then
      for i = 1, 5 do
        if idx > 1 then rows[i] = rows[i] .. gap end
        rows[i] = rows[i] .. glyph[i]
      end
    end
  end
  return rows
end

local function render_main(buf, win)
  buf = buf or vim.api.nvim_get_current_buf()
  win = win or vim.api.nvim_get_current_win()
  local left = build_word("RUNOOB", " ")
  local right = build_word(".COM", " ")
  local gap = "    "
  local lines, logo_ranges = {}, {}
  for i = 1, 5 do
    local line = left[i] .. gap .. right[i]
    lines[#lines + 1] = line
    logo_ranges[#logo_ranges + 1] = {
      row = i - 1,
      left_len = #left[i],
      green_start = #left[i] + #gap,
      total_len = #line,
    }
  end
  lines[#lines + 1] = ""
  local title_line = #lines + 1
  lines[#lines + 1] = "菜鸟教程 · 内置联网电子书阅读器"
  lines[#lines + 1] = ""

  local key_ranges = {}
  local function hint(key, desc)
    local prefix = "  " .. key
    local pad = math.max(2, 16 - #prefix)
    lines[#lines + 1] = prefix .. string.rep(" ", pad) .. desc
    key_ranges[#key_ranges + 1] = { row = #lines - 1, key_start = 2, key_end = #prefix }
  end
  hint("p", "选择教程")
  hint("<space>ff", "选择章节")
  hint("<space>rc", "左右分屏：左侧阅读 / 右侧写代码")
  hint("Shift+h/l", "上一章 / 下一章")
  hint(":q", "退出阅读器（只读，不保存）")
  lines[#lines + 1] = ""

  set_reader_opts(buf, "runoob")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  finish_readonly(buf)
  win_opts(win)

  vim.api.nvim_buf_clear_namespace(buf, MAIN_NS, 0, -1)
  for _, r in ipairs(logo_ranges) do
    pcall(vim.api.nvim_buf_set_extmark, buf, MAIN_NS, r.row, 0, {
      end_row = r.row, end_col = r.left_len, hl_group = "RunoobLogoWhite",
    })
    pcall(vim.api.nvim_buf_set_extmark, buf, MAIN_NS, r.row, r.green_start, {
      end_row = r.row, end_col = r.total_len, hl_group = "RunoobLogoGreen",
    })
  end
  pcall(vim.api.nvim_buf_set_extmark, buf, MAIN_NS, title_line - 1, 0, {
    end_row = title_line - 1,
    end_col = #"菜鸟教程 · 内置联网电子书阅读器",
    hl_group = "RunoobTitle",
  })
  for _, r in ipairs(key_ranges) do
    pcall(vim.api.nvim_buf_set_extmark, buf, MAIN_NS, r.row, r.key_start, {
      end_row = r.row, end_col = r.key_end, hl_group = "RunoobKey",
    })
    pcall(vim.api.nvim_buf_set_extmark, buf, MAIN_NS, r.row, r.key_end, {
      end_row = r.row, end_col = #lines[r.row + 1], hl_group = "RunoobHint",
    })
  end
  state.buffers[buf] = { kind = "main" }
  vim.bo[buf].filetype = "runoob"
  M.attach_maps(buf, true)
end

local function fetch_page(url)
  local body, err = http.get(url)
  if not body then return nil, err end
  return body
end

local function render_chapter(buf, win, tutorial, url, chapter_index)
  buf = buf or vim.api.nvim_get_current_buf()
  win = win or vim.api.nvim_get_current_win()
  local page, err = fetch_page(url)
  if not page then
    notify("加载失败: " .. tostring(err or url), vim.log.levels.WARN)
    return false
  end
  local article = html.extract_article(page)
  local lines = html.to_markdown(article, url)
  local title = html.extract_title(page)
  if #lines == 0 then
    lines = { "# " .. title, "", "（页面内容为空）" }
  end

  local chapters, sidebar_title = html.extract_sidebar(page, url)
  if not tutorial then
    tutorial = {
      title = sidebar_title ~= "" and sidebar_title or title,
      url = url,
      chapters = chapters,
    }
  elseif not tutorial.chapters or #tutorial.chapters == 0 then
    tutorial.chapters = chapters
  end
  local idx = chapter_index
  if not idx then
    for i, ch in ipairs(tutorial.chapters or {}) do
      if ch.url == url then
        idx = i
        break
      end
    end
    idx = idx or 1
  end

  set_reader_opts(buf, "markdown")
  vim.api.nvim_buf_clear_namespace(buf, MAIN_NS, 0, -1)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  finish_readonly(buf)
  win_opts(win)
  state.buffers[buf] = {
    kind = "page",
    tutorial = tutorial,
    chapter_index = idx,
    url = url,
    title = tutorial.chapters[idx] and tutorial.chapters[idx].title or title,
  }
  vim.bo[buf].filetype = "markdown"
  vim.b[buf].runoob_url = url
  M.attach_maps(buf, false)
  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_win_set_cursor, win, { 1, 0 })
  end
  images.render(buf, win)
  return true
end

local function open_tutorial(buf, win, tutorial_url)
  local page, err = fetch_page(tutorial_url)
  if not page then
    notify("加载教程失败: " .. tostring(err or tutorial_url), vim.log.levels.WARN)
    return false
  end
  local chapters, tutorial_title = html.extract_sidebar(page, tutorial_url)
  if #chapters == 0 then
    chapters = {
      { url = tutorial_url, title = html.extract_title(page), path = html.path_label(tutorial_url) },
    }
  end
  local idx = 1
  for i, ch in ipairs(chapters) do
    if ch.url == tutorial_url then
      idx = i
      break
    end
  end
  local tutorial = {
    title = tutorial_title ~= "" and tutorial_title or html.extract_title(page),
    url = tutorial_url,
    chapters = chapters,
  }
  return render_chapter(buf, win, tutorial, chapters[idx].url, idx)
end

local function fetch_index()
  local page, err = fetch_page("https://www.runoob.com/")
  if not page then
    notify("无法访问菜鸟教程（需要联网）: " .. tostring(err or ""), vim.log.levels.WARN)
    return nil
  end
  local sections = html.parse_index(page)
  if #sections == 0 then
    notify("解析教程目录失败", vim.log.levels.WARN)
    return nil
  end
  return sections
end

local function pick_valid_win(buf, win)
  if win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
    return win
  end
  local wins = vim.fn.win_findbuf(buf)
  if wins and wins[1] and vim.api.nvim_win_is_valid(wins[1]) then
    return wins[1]
  end
  local cur = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_is_valid(cur) then return cur end
  return nil
end

function M.pick_tutorial()
  local target_buf = vim.api.nvim_get_current_buf()
  local target_win = vim.api.nvim_get_current_win()
  local sections = fetch_index()
  if not sections then return end
  vim.ui.select(sections, {
    prompt = "选择教程分类",
    format_item = function(item)
      return item.title .. "  (" .. #item.tutorials .. ")"
    end,
  }, function(section)
    if not section then return end
    vim.ui.select(section.tutorials, {
      prompt = "选择教程",
      format_item = function(item)
        return item.title .. (item.desc ~= "" and ("  — " .. item.desc) or "")
      end,
    }, function(item)
      if not item then return end
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(target_buf) and buffer_state(target_buf) then
          local win = pick_valid_win(target_buf, target_win)
          if win then
            open_tutorial(target_buf, win, item.url)
            return
          end
        end
        M.open_url(item.url)
      end)
    end)
  end)
end

function M.pick_chapter()
  local buf = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  local st = buffer_state(buf)
  local chapters = st and st.tutorial and st.tutorial.chapters or nil
  if not chapters or #chapters == 0 then
    notify("还没有打开教程，请先按 p 选择教程", vim.log.levels.WARN)
    return
  end
  vim.ui.select(chapters, {
    prompt = "选择章节",
    format_item = function(ch)
      return string.format("%-42s %s", ch.path or "", ch.title or "")
    end,
  }, function(ch)
    if not ch then return end
    local idx
    for i, c in ipairs(chapters) do
      if c == ch or c.url == ch.url then
        idx = i
        break
      end
    end
    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(buf) then return end
      local target_win = pick_valid_win(buf, win)
      if not target_win then return end
      render_chapter(buf, target_win, st.tutorial, ch.url, idx)
    end)
  end)
end

function M.switch_chapter(dir)
  local buf = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  local st = buffer_state(buf)
  if not st or st.kind ~= "page" or not st.tutorial then
    notify("当前没有打开的教程章节", vim.log.levels.WARN)
    return
  end
  local chapters = st.tutorial.chapters or {}
  if #chapters == 0 then return end
  local idx = math.max(1, math.min(st.chapter_index or 1, #chapters))
  local next_idx = idx + dir
  if next_idx < 1 or next_idx > #chapters then
    notify(dir > 0 and "已经是最后一章" or "已经是第一章", vim.log.levels.INFO)
    return
  end
  local ch = chapters[next_idx]
  vim.schedule(function()
    if not vim.api.nvim_buf_is_valid(buf) then return end
    local target_win = pick_valid_win(buf, win)
    if not target_win then return end
    render_chapter(buf, target_win, st.tutorial, ch.url, next_idx)
  end)
end

function M.attach_maps(buf, is_main)
  local function map(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  if is_main then
    map("p", function()
      M.pick_tutorial()
    end, "选择教程")
  end
  map("<leader>ff", function()
    M.pick_chapter()
  end, "选择章节")
  map("<leader>rc", function()
    M.open_split()
  end, "左侧阅读 / 右侧写代码 分屏")
  map("<S-h>", function()
    M.switch_chapter(-1)
  end, "上一章")
  map("<S-l>", function()
    M.switch_chapter(1)
  end, "下一章")
end

local function new_reader_buffer(win)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(win, buf)
  return buf
end

local function normalize_url(url)
  url = vim.trim(url or "")
  if url == "" then return nil end
  if url:match("^https?://") then return url end
  if url:match("^//") then return "https:" .. url end
  if url:sub(1, 1) ~= "/" then url = "/" .. url end
  return "https://www.runoob.com" .. url
end

function M.open_main(opts)
  opts = opts or {}
  if not state.configured then M.setup() end
  if not opts.in_window then
    vim.cmd("tabnew")
  end
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_get_current_buf()
  render_main(buf, win)
  if opts.url and opts.url ~= "" then
    local url = normalize_url(opts.url)
    if url then
      open_tutorial(buf, win, url)
    end
  end
  return buf
end

function M.open_url(url)
  if not state.configured then M.setup() end
  local normalized = normalize_url(url)
  if not normalized then
    notify("无效的 URL", vim.log.levels.WARN)
    return
  end
  vim.cmd("tabnew")
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_get_current_buf()
  render_main(buf, win)
  open_tutorial(buf, win, normalized)
end

-- 在左侧打开阅读器 / 从阅读器打开右侧普通 nvim 编辑区
function M.open_split()
  if not state.configured then M.setup() end
  local cur_buf = vim.api.nvim_get_current_buf()
  local cur_ft = vim.bo[cur_buf].filetype
  local is_reader = cur_ft == "runoob" or buffer_state(cur_buf) ~= nil
  if is_reader then
    -- 当前在阅读器：右侧新开普通可编辑 buffer
    vim.cmd("rightbelow vsplit")
    local win = vim.api.nvim_get_current_win()
    local code_buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_win_set_buf(win, code_buf)
    vim.bo[code_buf].buftype = ""
    vim.bo[code_buf].modifiable = true
    vim.bo[code_buf].readonly = false
    win_opts(win)
    vim.wo[win].wrap = true
    vim.wo[win].number = true
    vim.wo[win].relativenumber = true
    pcall(vim.cmd, "wincmd =")
    vim.api.nvim_set_current_win(win)
    notify("右侧已打开普通编辑区，可以开始写代码（Ctrl-w h 切回阅读器）", vim.log.levels.INFO)
  else
    -- 当前是普通代码窗口：在左侧打开阅读器
    vim.cmd("topleft vsplit")
    local win = vim.api.nvim_get_current_win()
    local buf = new_reader_buffer(win)
    render_main(buf, win)
    pcall(vim.cmd, "wincmd =")
    vim.api.nvim_set_current_win(win)
    notify("左侧已打开菜鸟教程阅读器，[p] 选择教程", vim.log.levels.INFO)
  end
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(default_opts), opts or {})
  setup_highlights()
  images.setup()
  local grp = vim.api.nvim_create_augroup("runoob_buffers", { clear = true })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = grp,
    callback = function(ev)
      state.buffers[ev.buf] = nil
    end,
  })
  if M.config.keymaps then
    vim.keymap.set("n", "<leader>rr", function()
      M.open_main()
    end, { silent = true, desc = "Runoob 阅读器" })
    vim.keymap.set("n", "<leader>rc", function()
      M.open_split()
    end, { silent = true, desc = "Runoob 阅读器 + 代码分屏" })
  end
  vim.cmd("cnoreabbrev <silent> runoob Runoob")
  state.configured = true
end

function M.is_reader(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local ft = vim.bo[buf].filetype
  return ft == "runoob" or (ft == "markdown" and state.buffers[buf] ~= nil)
end

return M
