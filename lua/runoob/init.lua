local http = require("runoob.http")
local html = require("runoob.html")
local images = require("runoob.images")
local logo = require("runoob.logo")
local catalog = require("runoob.catalog")
local sidebar = require("runoob.sidebar")
local chapter_picker = require("runoob.chapter_picker")

local M = {}

local default_opts = {
  keymaps = true,
}

M.config = vim.deepcopy(default_opts)
local state = {
  buffers = {}, -- buf -> { kind = "main"|"page", tutorial, chapter_index, url, title }
  configured = false,
  last_code_file = nil,
}

local MAIN_NS = vim.api.nvim_create_namespace("runoob_main")

local function notify(msg, lvl)
  vim.notify("Runoob: " .. msg, lvl or vim.log.levels.INFO, { title = "runoob.nvim" })
end

local function setup_highlights()
  -- 与启动页白 -> 绿渐变 logo 保持同一套 Runoob 专属色系
  vim.api.nvim_set_hl(0, "RunoobTitle", { fg = "#e8fff0", bold = true })
  vim.api.nvim_set_hl(0, "RunoobHint", { fg = "#c9d8cd" })
  vim.api.nvim_set_hl(0, "RunoobKey", { fg = "#8bc34a", bold = true })
  vim.api.nvim_set_hl(0, "RunoobLogoComText", { fg = "#8bc34a", bold = true })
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

local function display_width(str)
  return vim.fn.strdisplaywidth(str)
end

local function build_main_content(win)
  local width = vim.api.nvim_win_get_width(win)
  local height = vim.api.nvim_win_get_height(win)
  local content, spans = {}, {}

  local function add_line(text, extras)
    content[#content + 1] = text
    local row = #content - 1
    for _, sp in ipairs(extras or {}) do
      spans[#spans + 1] = { row = row, start_col = sp[1], end_col = sp[2], hl = sp[3] }
    end
  end

  local logos = logo.render(width)
  local logo_pad = math.max(0, math.floor((width - logos.width) / 2))
  local pad_str = string.rep(" ", logo_pad)
  for i, line in ipairs(logos.lines) do
    local line_spans = {}
    for _, sp in ipairs(logos.spans[i] or {}) do
      line_spans[#line_spans + 1] = { sp[1] + #pad_str, sp[2] + #pad_str, sp[3] }
    end
    add_line(pad_str .. line, line_spans)
  end

  add_line("")

  local title = logos.with_com and "菜鸟教程 · 内置联网电子书阅读器"
    or "菜鸟教程 · RUNOOB.COM · 内置联网电子书阅读器"
  local title_pad = math.max(0, math.floor((width - display_width(title)) / 2))
  local title_spans = {}
  local com_start = title:find(".COM", 1, true)
  if com_start then
    title_spans[#title_spans + 1] = {
      com_start - 1 + #string.rep(" ", title_pad),
      com_start - 1 + 4 + #string.rep(" ", title_pad),
      "RunoobLogoComText",
    }
  end
  add_line(string.rep(" ", title_pad) .. title, title_spans)

  add_line("")

  local hints = {
    { "p", "选择教程" },
    { "<space>e", "教程书架（目录树）" },
    { "<space>ff", "当前教程章节" },
    { "<space>fF", "全部教程章节" },
    { "<space>rc", "打开 / 新建代码文件" },
    { "<space>fq", "大终端（居中浮窗）" },
    { "<space>ft", "底部终端" },
    { "<space>k", "编译并运行当前文件" },
    { "Shift+h/l", "上一章 / 下一章" },
    { ":q", "退出（只读，不保存）" },
  }
  local hint_lines = {}
  local max_w = 0
  for _, h in ipairs(hints) do
    local prefix = h[1]
    local pad = "  "
    local text = "  " .. prefix .. string.rep(" ", 12 - #prefix) .. pad .. h[2]
    hint_lines[#hint_lines + 1] = { text = text, key_len = 2 + #prefix, width = display_width(text) }
    max_w = math.max(max_w, display_width(text))
  end
  local hint_pad = math.max(0, math.floor((width - max_w) / 2))
  for _, h in ipairs(hint_lines) do
    local line = string.rep(" ", hint_pad) .. h.text
    add_line(line, {
      { hint_pad, hint_pad + h.key_len, "RunoobKey" },
      { hint_pad + h.key_len, #line, "RunoobHint" },
    })
  end

  local top_pad = math.max(0, math.floor((height - #content) / 2))
  local lines = {}
  for i = 1, top_pad do lines[i] = "" end
  for i, l in ipairs(content) do lines[top_pad + i] = l end
  for _, sp in ipairs(spans) do
    sp.row = sp.row + top_pad
  end
  return lines, spans
end

local function render_main(buf, win)
  buf = buf or vim.api.nvim_get_current_buf()
  win = win or vim.api.nvim_get_current_win()
  if not (win and vim.api.nvim_win_is_valid(win)) then return end
  local lines, spans = build_main_content(win)

  set_reader_opts(buf, "runoob")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  finish_readonly(buf)
  win_opts(win)
  vim.wo[win].wrap = false
  vim.wo[win].linebreak = false
  vim.wo[win].sidescrolloff = 0

  vim.api.nvim_buf_clear_namespace(buf, MAIN_NS, 0, -1)
  for _, sp in ipairs(spans) do
    pcall(vim.api.nvim_buf_set_extmark, buf, MAIN_NS, sp.row, sp.start_col, {
      end_row = sp.row,
      end_col = sp.end_col,
      hl_group = sp.hl,
    })
  end
  state.buffers[buf] = { kind = "main" }
  vim.bo[buf].filetype = "runoob"
  vim.b[buf].runoob_buffer = true
  M.attach_maps(buf, true)
end

local main_refresh_scheduled = false
local function schedule_render_main_all()
  if main_refresh_scheduled then return end
  main_refresh_scheduled = true
  vim.schedule(function()
    main_refresh_scheduled = false
    for buf, st in pairs(state.buffers) do
      if st.kind == "main" and vim.api.nvim_buf_is_valid(buf) then
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
          if vim.api.nvim_win_is_valid(win) then
            render_main(buf, win)
          end
        end
      end
    end
  end)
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
  vim.b[buf].runoob_buffer = true
  vim.b[buf].runoob_url = url
  M.attach_maps(buf, false)
  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_win_set_cursor, win, { 1, 0 })
  end
  images.render(buf, win)
  sidebar.update_current(buf, url, tutorial)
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
  local sections, err = catalog.get_index()
  if not sections then
    notify("无法访问菜鸟教程（需要联网）: " .. tostring(err or ""), vim.log.levels.WARN)
    return
  end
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

local function chapter_items_for_tutorial(tutorial)
  local items = {}
  local chapters = tutorial and tutorial.chapters or {}
  local total = #chapters
  for i, ch in ipairs(chapters) do
    items[#items + 1] = {
      url = ch.url,
      path = ch.path or html.path_label(ch.url),
      title = ch.title or "",
      book_title = tutorial.title or "",
      category = tutorial.category or "",
      chapter_index = i,
      total = total,
    }
  end
  return items
end

function M.pick_chapter_current()
  local target_buf = vim.api.nvim_get_current_buf()
  local target_win = vim.api.nvim_get_current_win()
  local st = buffer_state(target_buf)
  if not st or st.kind ~= "page" or not st.tutorial or #(st.tutorial.chapters or {}) == 0 then
    notify("当前没有打开的教程，请先按 p 选择教程", vim.log.levels.WARN)
    return
  end
  local items = chapter_items_for_tutorial(st.tutorial)
  chapter_picker.pick(items, {
    title = "Runoob: " .. (st.tutorial.title or "当前教程"),
    source = "runoob_chapters",
    on_select = function(item)
      if not vim.api.nvim_buf_is_valid(target_buf) then return end
      local win = pick_valid_win(target_buf, target_win)
      if not win then return end
      render_chapter(target_buf, win, st.tutorial, item.url, item.chapter_index)
    end,
  })
end

function M.pick_chapter_all()
  local target_buf = vim.api.nvim_get_current_buf()
  local target_win = vim.api.nvim_get_current_win()
  local started = false
  local function show(all, errors)
    if not all or #all == 0 then
      notify("无法加载全部章节: " .. table.concat(errors or { "unknown error" }, "; "), vim.log.levels.WARN)
      return
    end
    if errors and #errors > 0 then
      notify(("有 %d 个教程章节获取失败，已跳过"):format(#errors), vim.log.levels.WARN)
    end
    chapter_picker.pick(all, {
      title = "Runoob: 全部章节",
      source = "runoob_all_chapters",
      on_select = function(item)
        local info = catalog.get_cached_tutorial(item.tutorial_url)
        local chapters = info and info.chapters or {
          { url = item.url, title = item.title, path = item.path },
        }
        local tutorial = {
          title = item.book_title,
          url = item.tutorial_url,
          chapters = chapters,
          category = item.category,
        }
        local idx = item.chapter_index
        for i, ch in ipairs(chapters) do
          if ch.url == item.url then
            idx = i
            break
          end
        end
        local buf = vim.api.nvim_buf_is_valid(target_buf) and target_buf or vim.api.nvim_get_current_buf()
        local win = pick_valid_win(buf, target_win) or vim.api.nvim_get_current_win()
        local st = buffer_state(buf)
        if not st then
          M.open_url(item.url)
          return
        end
        render_chapter(buf, win, tutorial, item.url, idx)
      end,
    })
  end
  catalog.preload_all(function(all, errors)
    if not started then
      started = true
    end
    show(all, errors)
  end, function(done, total)
    if done == 0 and total > 0 then
      notify(("正在加载全部教程章节（%d 本教程）..."):format(total), vim.log.levels.INFO)
    end
  end)
end

function M.pick_chapter()
  M.pick_chapter_current()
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

local function ark_call(method, ...)
  local ok, run = pcall(require, "arkvim.run")
  if ok and run and type(run[method]) == "function" then
    return run[method](...)
  end
  notify("arkvim.run 不可用，无法执行 " .. method, vim.log.levels.WARN)
end

local function last_code_dir()
  if state.last_code_file and vim.fn.filereadable(state.last_code_file) == 1 then
    return vim.fn.fnamemodify(state.last_code_file, ":h")
  end
  return nil
end

local function refresh_which_key(buf, attempt)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local ok_buf, Buf = pcall(require, "which-key.buf")
  if ok_buf then
    local ok = pcall(Buf.get, { buf = buf, mode = "n", update = true })
    if ok then return end
  end
  if (attempt or 0) < 12 then
    vim.defer_fn(function()
      refresh_which_key(buf, (attempt or 0) + 1)
    end, 350)
  end
end

function M.toggle_sidebar(buf, win)
  if not state.configured then M.setup() end
  buf = buf or vim.api.nvim_get_current_buf()
  win = win or vim.api.nvim_get_current_win()
  local st = buffer_state(buf)
  local tutorial = st and st.kind == "page" and st.tutorial or nil
  sidebar.toggle(buf, win, tutorial)
end

function M.attach_maps(buf, is_main)
  vim.b[buf].runoob_buffer = true
  local function map(lhs, rhs, desc)
    vim.keymap.set("n", lhs, rhs, { buffer = buf, silent = true, nowait = true, desc = desc })
  end
  if is_main then
    map("p", function()
      M.pick_tutorial()
    end, "选择教程")
  end
  map("<leader>e", function()
    M.toggle_sidebar()
  end, "Runoob 书架")
  map("<leader>ff", function()
    M.pick_chapter_current()
  end, "当前教程章节")
  map("<leader>fF", function()
    M.pick_chapter_all()
  end, "全部教程章节")
  map("<leader>fq", function()
    local dir = last_code_dir()
    if dir then
      ark_call("terminal_float", { dir = dir })
    else
      ark_call("terminal_float")
    end
  end, "大终端（居中浮窗）")
  map("<leader>ft", function()
    local dir = last_code_dir()
    if dir then
      ark_call("terminal_bottom", { dir = dir })
    else
      ark_call("terminal_bottom")
    end
  end, "底部终端")
  map("<leader>k", function()
    if state.last_code_file and vim.fn.filereadable(state.last_code_file) == 1 then
      ark_call("compile_file", state.last_code_file)
    elseif state.last_code_file then
      notify("上次打开的代码文件不存在: " .. state.last_code_file, vim.log.levels.WARN)
    else
      notify("当前在阅读页，请先按 <space>rc 打开或新建代码文件", vim.log.levels.WARN)
    end
  end, "编译并运行")
  map("<leader>rc", function()
    M.open_or_create_file()
  end, "打开 / 新建代码文件")
  map("<S-h>", function()
    M.switch_chapter(-1)
  end, "上一章")
  map("<S-l>", function()
    M.switch_chapter(1)
  end, "下一章")

  if not vim.b[buf].arkvim_runoob_wk_groups then
    local ok, wk = pcall(require, "which-key")
    if ok then
      vim.b[buf].arkvim_runoob_wk_groups = true
      pcall(function()
        wk.add({
          { "<leader>f", group = "runoob", buffer = buf },
          { "<leader>r", group = "runoob", buffer = buf },
        })
      end)
    end
  end
  vim.schedule(function()
    refresh_which_key(buf, 0)
  end)
end

local function normalize_url(url)
  url = vim.trim(url or "")
  if url == "" then return nil end
  if url:match("^https?://") then return url end
  if url:match("^//") then return "https:" .. url end
  if url:sub(1, 1) ~= "/" then url = "/" .. url end
  return "https://www.runoob.com" .. url
end

local function new_reader_buffer(win)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(win, buf)
  return buf
end

local FILE_TYPES = {
  { label = "C", ext = "c", ft = "c" },
  { label = "C++", ext = "cpp", ft = "cpp" },
  { label = "Python", ext = "py", ft = "python" },
  { label = "Java", ext = "java", ft = "java" },
  { label = "Rust", ext = "rs", ft = "rust" },
  { label = "Go", ext = "go", ft = "go" },
  { label = "C#", ext = "cs", ft = "cs" },
  { label = "JavaScript", ext = "js", ft = "javascript" },
  { label = "TypeScript", ext = "ts", ft = "typescript" },
  { label = "HTML", ext = "html", ft = "html" },
  { label = "CSS", ext = "css", ft = "css" },
  { label = "Lua", ext = "lua", ft = "lua" },
  { label = "Shell", ext = "sh", ft = "sh" },
  { label = "Kotlin", ext = "kt", ft = "kotlin" },
  { label = "Zig", ext = "zig", ft = "zig" },
  { label = "Markdown", ext = "md", ft = "markdown" },
  { label = "纯文本", ext = "txt", ft = "text" },
}

local function expand_path(path)
  path = vim.trim(path or "")
  if path == "" then return nil end
  local expanded = vim.fn.expand(path)
  return vim.fn.fnamemodify(expanded, ":p")
end

local function open_file_in_side(reader_buf, reader_win, path, ft)
  local target_path = expand_path(path)
  if not target_path then
    notify("无效的文件路径", vim.log.levels.WARN)
    return
  end
  if ft == nil then
    local detected = vim.filetype.match({ filename = target_path })
    ft = detected
  end
  local rwin = reader_buf and pick_valid_win(reader_buf, reader_win) or nil
  local code_win
  if rwin and vim.api.nvim_buf_is_valid(reader_buf) and buffer_state(reader_buf) then
    vim.api.nvim_set_current_win(rwin)
    vim.cmd("rightbelow vsplit")
    code_win = vim.api.nvim_get_current_win()
    vim.cmd("edit " .. vim.fn.fnameescape(target_path))
  else
    vim.cmd("edit " .. vim.fn.fnameescape(target_path))
    code_win = vim.api.nvim_get_current_win()
  end
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = ""
  vim.bo[buf].modifiable = true
  vim.bo[buf].readonly = false
  vim.bo[buf].buflisted = true
  if ft and ft ~= "" then
    vim.bo[buf].filetype = ft
  end
  win_opts(code_win)
  vim.wo[code_win].wrap = true
  vim.wo[code_win].number = true
  vim.wo[code_win].relativenumber = true
  state.last_code_file = target_path
  vim.api.nvim_set_current_win(code_win)
  notify("已打开代码文件: " .. vim.fn.fnamemodify(target_path, ":~") .. "  （<space>k 编译运行 / <space>ft 终端）")
end

function M.open_or_create_file()
  if not state.configured then M.setup() end
  local reader_buf = vim.api.nvim_get_current_buf()
  local reader_win = vim.api.nvim_get_current_win()
  local is_reader = buffer_state(reader_buf) ~= nil
  if not is_reader then
    reader_buf, reader_win = nil, nil
  end

  local function open_existing()
    vim.ui.input({
      prompt = "文件路径（支持 ~/...）: ",
      default = "~/",
      completion = "file",
    }, function(input)
      if not input or vim.trim(input) == "" then return end
      local path = expand_path(input)
      if not path then return end
      if vim.fn.filereadable(path) ~= 1 and vim.fn.isdirectory(path) ~= 1 then
        notify("文件不存在: " .. path, vim.log.levels.WARN)
        return
      end
      open_file_in_side(reader_buf, reader_win, path, nil)
    end)
  end

  local function create_new()
    vim.ui.select(FILE_TYPES, {
      prompt = "选择新建文件的类型",
      format_item = function(item)
        return string.format("%-12s (.%s)", item.label, item.ext)
      end,
    }, function(spec)
      if not spec then return end
      vim.ui.input({
        prompt = "文件所在目录（支持 ~/...）: ",
        default = vim.fn.getcwd(),
      }, function(dir_input)
        if dir_input == nil then return end
        local dir = expand_path(dir_input)
        if not dir then dir = vim.fn.getcwd() end
        vim.ui.input({
          prompt = "文件名（可省略扩展名）: ",
          default = "main",
        }, function(name_input)
          if not name_input or vim.trim(name_input) == "" then return end
          local name = vim.trim(name_input)
          if vim.fn.fnamemodify(name, ":e") == "" then
            name = name .. "." .. spec.ext
          end
          local path = dir .. "/" .. name
          vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
          if vim.fn.filereadable(path) == 0 then
            local f = io.open(path, "w")
            if f then f:close() end
          end
          open_file_in_side(reader_buf, reader_win, path, spec.ft)
        end)
      end)
    end)
  end

  vim.ui.select({
    { label = "新建文件", value = "new" },
    { label = "打开已有文件", value = "open" },
  }, {
    prompt = "打开 / 新建代码文件",
    format_item = function(item) return item.label end,
  }, function(choice)
    if not choice then return end
    vim.schedule(function()
      if choice.value == "new" then
        create_new()
      else
        open_existing()
      end
    end)
  end)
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

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(default_opts), opts or {})
  setup_highlights()
  images.setup()
  sidebar.setup({
    open_chapter = function(reader_buf, tutorial, chapter, idx)
      if not (vim.api.nvim_buf_is_valid(reader_buf) and buffer_state(reader_buf)) then
        M.open_url(chapter.url)
        return
      end
      local win = pick_valid_win(reader_buf, nil)
      if not win then return end
      render_chapter(reader_buf, win, tutorial, chapter.url, idx)
    end,
  })
  local grp = vim.api.nvim_create_augroup("runoob_buffers", { clear = true })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = grp,
    callback = function(ev)
      state.buffers[ev.buf] = nil
      sidebar.on_reader_closed(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd({ "VimResized", "WinResized", "ColorScheme" }, {
    group = grp,
    callback = function()
      schedule_render_main_all()
    end,
  })
  if M.config.keymaps then
    vim.keymap.set("n", "<leader>rr", function()
      M.open_main()
    end, { silent = true, desc = "Runoob 阅读器" })
    vim.keymap.set("n", "<leader>rc", function()
      M.open_or_create_file()
    end, { silent = true, desc = "打开/新建代码文件" })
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
