-- 教程目录 / 章节元数据缓存与异步加载
local http = require("runoob.http")
local html = require("runoob.html")

local M = {}

local CACHE_TTL = 6 * 3600
local CACHE_DIR = vim.fn.stdpath("cache") .. "/runoob"
local CACHE_FILE = CACHE_DIR .. "/catalog.json"
local UA = "Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/123.0"

local state = {
  sections = nil,
  tutorials = {}, -- tutorial_url -> { title, category, chapters }
  disk_loaded = false,
  preload = nil, -- { running, callbacks, done, total, errors }
}

local function load_disk()
  if state.disk_loaded then return end
  state.disk_loaded = true
  local f = io.open(CACHE_FILE, "r")
  if not f then return end
  local raw = f:read("*a")
  f:close()
  local ok, data = pcall(vim.json.decode, raw)
  if not ok or type(data) ~= "table" then return end
  if type(data.time) ~= "number" or (os.time() - data.time) > CACHE_TTL then return end
  if type(data.tutorials) == "table" then
    for url, info in pairs(data.tutorials) do
      if type(info) == "table" and type(info.chapters) == "table" then
        state.tutorials[url] = info
      end
    end
  end
end

local function save_disk()
  local ok, encoded = pcall(vim.json.encode, { time = os.time(), tutorials = state.tutorials })
  if not ok then return end
  vim.fn.mkdir(CACHE_DIR, "p")
  local tmp = CACHE_FILE .. ".tmp"
  local f = io.open(tmp, "w")
  if not f then return end
  f:write(encoded)
  f:close()
  os.rename(tmp, CACHE_FILE)
end

local function fetch_async(url, cb)
  vim.system({
    "curl", "-fsSL", "--max-time", "20", "--connect-timeout", "10",
    "-A", UA, "-e", "https://www.runoob.com/", url,
  }, { text = true }, function(res)
    vim.schedule(function()
      if res.code == 0 and type(res.stdout) == "string" and res.stdout ~= "" then
        cb(res.stdout, nil)
      else
        cb(nil, res.stderr or ("curl exit " .. tostring(res.code)))
      end
    end)
  end)
end

function M.get_index(opts)
  opts = opts or {}
  if state.sections and not opts.force then
    return state.sections
  end
  local page, err = http.get("https://www.runoob.com/", { force = opts.force })
  if not page then
    return nil, err
  end
  local sections = html.parse_index(page)
  if #sections == 0 then
    return nil, "解析教程目录失败"
  end
  state.sections = sections
  return sections
end

local function normalize_tutorial(info)
  if type(info) ~= "table" or type(info.chapters) ~= "table" then return nil end
  return info
end

local function fallback_chapter(tutorial)
  return {
    url = tutorial.url,
    title = tutorial.title or html.path_label(tutorial.url),
    path = html.path_label(tutorial.url),
  }
end

function M.get_tutorial(tutorial_url, title, opts)
  opts = opts or {}
  load_disk()
  if not opts.force and state.tutorials[tutorial_url] then
    return state.tutorials[tutorial_url]
  end
  local page, err = http.get(tutorial_url, { force = opts.force })
  if not page then
    return nil, err
  end
  local chapters, sidebar_title = html.extract_sidebar(page, tutorial_url)
  if #chapters == 0 then
    chapters = { fallback_chapter({ url = tutorial_url, title = title }) }
  end
  local info = {
    title = title,
    sidebar_title = sidebar_title,
    chapters = chapters,
  }
  state.tutorials[tutorial_url] = info
  save_disk()
  return info
end

function M.get_cached_tutorial(tutorial_url)
  load_disk()
  return state.tutorials[tutorial_url]
end

function M.all_tutorials()
  local sections, err = M.get_index()
  if not sections then return nil, err end
  local list = {}
  for _, section in ipairs(sections) do
    for _, tut in ipairs(section.tutorials) do
      list[#list + 1] = {
        url = tut.url,
        title = tut.title,
        desc = tut.desc,
        category = section.title,
      }
    end
  end
  return list
end

function M.get_chapters(tutorial)
  local url = type(tutorial) == "table" and tutorial.url or tutorial
  local title = type(tutorial) == "table" and tutorial.title or nil
  local info, err = M.get_tutorial(url, title)
  if not info then return nil, err end
  return info.chapters
end

local function build_all_chapters(tutorials)
  local all = {}
  for _, tut in ipairs(tutorials) do
    local info = state.tutorials[tut.url]
    if info and type(info.chapters) == "table" and #info.chapters > 0 then
      local book_title = info.title or tut.title
      for i, ch in ipairs(info.chapters) do
        all[#all + 1] = {
          url = ch.url,
          path = ch.path or html.path_label(ch.url),
          title = ch.title or "",
          book_title = book_title,
          category = tut.category or "",
          tutorial_url = tut.url,
          chapter_index = i,
          total = #info.chapters,
        }
      end
    else
      all[#all + 1] = {
        url = tut.url,
        path = html.path_label(tut.url),
        title = tut.title,
        book_title = tut.title,
        category = tut.category or "",
        tutorial_url = tut.url,
        chapter_index = 1,
        total = 1,
      }
    end
  end
  return all
end

--- 加载所有教程的章节列表（并发 curl，结果落盘缓存）
--- @param cb fun(chapters: table[], errors: string[])
--- @param progress_cb? fun(done: integer, total: integer)
function M.preload_all(cb, progress_cb)
  load_disk()
  local tutorials, err = M.all_tutorials()
  if not tutorials then
    cb(nil, { tostring(err or "无法获取教程目录") })
    return
  end

  -- 如果已有进行中的 preload，挂到同一个任务上
  if state.preload and state.preload.running then
    state.preload.callbacks[#state.preload.callbacks + 1] = { cb = cb, progress = progress_cb }
    if progress_cb then progress_cb(state.preload.done, state.preload.total) end
    return
  end

  local queue = {}
  for _, tut in ipairs(tutorials) do
    if not state.tutorials[tut.url] then
      queue[#queue + 1] = tut
    end
  end

  local task = {
    running = true,
    callbacks = { { cb = cb, progress = progress_cb } },
    done = 0,
    total = #queue,
    errors = {},
  }
  state.preload = task

  local function finish()
    task.running = false
    save_disk()
    local all = build_all_chapters(tutorials)
    local callbacks = task.callbacks
    state.preload = nil
    for _, entry in ipairs(callbacks) do
      pcall(entry.cb, all, task.errors)
    end
  end

  if #queue == 0 then
    finish()
    return
  end

  if progress_cb then progress_cb(0, #queue) end

  local active = 0
  local function next_task()
    while active < 12 and #queue > 0 do
      local tut = table.remove(queue, 1)
      active = active + 1
      fetch_async(tut.url, function(body, ferr)
        active = active - 1
        task.done = task.done + 1
        if body then
          local chapters, sidebar_title = html.extract_sidebar(body, tut.url)
          if #chapters == 0 then
            chapters = { fallback_chapter(tut) }
          end
          state.tutorials[tut.url] = {
            title = tut.title,
            sidebar_title = sidebar_title,
            chapters = chapters,
          }
        else
          task.errors[#task.errors + 1] = tostring(tut.title or tut.url) .. ": " .. tostring(ferr or "fetch failed")
        end
        for _, entry in ipairs(task.callbacks) do
          if entry.progress then pcall(entry.progress, task.done, task.total) end
        end
        if active == 0 and #queue == 0 then
          finish()
        else
          next_task()
        end
      end)
    end
  end
  next_task()
end

function M.clear()
  state.sections = nil
  state.tutorials = {}
  state.disk_loaded = false
  pcall(os.remove, CACHE_FILE)
end

function M.cache_file()
  return CACHE_FILE
end

return M
