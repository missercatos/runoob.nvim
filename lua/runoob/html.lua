local M = {}

local entities = {
  amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ",
  copy = "©", reg = "®", trade = "™", hellip = "…", mdash = "—", ndash = "–",
  ldquo = "“", rdquo = "”", lsquo = "‘", rsquo = "’", middot = "·",
  times = "×", divide = "÷", plusmn = "±", deg = "°", bull = "•",
  laquo = "«", raquo = "»", larr = "←", rarr = "→", uarr = "↑", darr = "↓",
  le = "≤", ge = "≥", ne = "≠", la = "∠", sum = "∑", prod = "∏", radic = "√",
  infin = "∞", alpha = "α", beta = "β", gamma = "γ", delta = "δ", pi = "π",
  sup2 = "²", sup3 = "³", frac12 = "½", frac14 = "¼", frac34 = "¾",
}

local function decode(s)
  if not s then return "" end
  s = s:gsub("&#x(%x+);", function(h) return vim.fn.nr2char(tonumber(h, 16) or 32) end)
  s = s:gsub("&#(%d+);", function(d) return vim.fn.nr2char(tonumber(d) or 32) end)
  s = s:gsub("&(%a+);", function(name)
    return entities[name] or ("&" .. name .. ";")
  end)
  return s
end

local function strip_tags(s)
  s = decode(s or "")
  s = s:gsub("<[^>]->", "")
  return s
end

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clean_inline(s)
  return trim(decode(s or ""):gsub("%s+", " "))
end

local function strip_noise(page)
  page = page:gsub("<!%-%-.-%-%->", "")
  page = page:gsub("<script[^>]*>.-</script>", "")
  page = page:gsub("<style[^>]*>.-</style>", "")
  page = page:gsub("<noscript[^>]*>.-</noscript>", "")
  page = page:gsub("<iframe[^>]*>.-</iframe>", "")
  page = page:gsub("<svg[^>]*>.-</svg>", "")
  return page
end

local function normalize_path(path)
  local parts = {}
  for seg in path:gmatch("[^/]+") do
    if seg == ".." then
      table.remove(parts)
    elseif seg ~= "." and seg ~= "" then
      parts[#parts + 1] = seg
    end
  end
  return "/" .. table.concat(parts, "/")
end

function M.resolve_url(base, href)
  if not href then return nil end
  href = trim(decode(href))
  if href == "" or href:match("^javascript:") or href:match("^#") then
    return nil
  end
  if href:match("^https?://") then
    return href
  end
  if href:match("^//") then
    return "https:" .. href
  end
  local scheme, host, path = base:match("^(https?)://([^/]+)(/.*)$")
  if not scheme then return href end
  local clean = href:gsub("#.*$", "")
  local query = clean:match("%?.*$")
  if query then clean = clean:sub(1, -#query - 1) end
  local full
  if clean:sub(1, 1) == "/" then
    full = normalize_path(clean)
  else
    local dir = path:gsub("[^/]*$", "")
    full = normalize_path(dir .. clean)
  end
  return scheme .. "://" .. host .. full .. (query or "")
end

function M.extract_article(page)
  page = strip_noise(page)
  local s, e = page:find('<div[^>]-class="article%-body"[^>]*>')
  if not s then
    return page
  end
  local inner_start = e + 1
  local pos = inner_start
  local depth = 1
  while true do
    local a = page:find("<div", pos, true)
    local b = page:find("</div>", pos, true)
    if not b then
      return page:sub(inner_start)
    end
    if a and a < b and page:sub(a + 4, a + 4):match("[%s>]") then
      depth = depth + 1
      pos = a + 4
    else
      depth = depth - 1
      if depth == 0 then
        return page:sub(inner_start, b - 1)
      end
      pos = b + 6
    end
  end
end

function M.extract_title(page)
  local t = page:match("<title>(.-)</title>")
  return trim(strip_tags(t or "Runoob"))
end

function M.parse_index(page)
  local sections = {}
  local positions = {}
  local pos = 1
  while true do
    local s, e, id = page:find('<div class="codelist[^"]*" data%-rnb%-section="([^"]+)"', pos)
    if not s then break end
    positions[#positions + 1] = { s = s, e = e, id = id }
    pos = e + 1
  end
  for i, p in ipairs(positions) do
    local next_s = positions[i + 1] and positions[i + 1].s or (#page + 1)
    local block = page:sub(p.s, next_s - 1)
    local h2 = block:match("<h2>(.-)</h2>") or p.id
    local category = clean_inline(strip_tags(h2))
    local tutorials = {}
    local seen = {}
    local apos = 1
    while true do
      local a, b = block:find('<a class="item%-top[^"]*"', apos)
      if not a then break end
      local ae = block:find("</a>", b, true)
      if not ae then break end
      local chunk = block:sub(a, ae + 3)
      local href = chunk:match('href="([^"]+)"')
      local h4 = chunk:match("<h4>(.-)</h4>")
      local strong = chunk:match("<strong>(.-)</strong>")
      if href then
        local url = M.resolve_url("https://www.runoob.com/", href)
        if url and not seen[url] then
          seen[url] = true
          tutorials[#tutorials + 1] = {
            url = url,
            title = clean_inline(strip_tags(h4 or "")),
            desc = clean_inline(strip_tags(strong or "")),
            category = category,
          }
        end
      end
      apos = ae + 4
    end
    if #tutorials > 0 then
      sections[#sections + 1] = { id = p.id, title = category, tutorials = tutorials }
    end
  end
  return sections
end

function M.path_label(url)
  local host, path = url:match("^https?://([^/]+)(/.*)$")
  _ = host
  if not path then return url end
  path = path:gsub("%.html$", ""):gsub("%.htm$", "")
  return path
end

function M.extract_sidebar(page, base_url)
  page = strip_noise(page)
  local start = page:find('class="left%-column"')
  if not start then return {}, nil end
  local stop = page:find('<div class="col middle%-column"', start) or (#page + 1)
  local region = page:sub(start, stop - 1)
  local tutorial_title = clean_inline(strip_tags(region:match("<span>(.-)</span>") or ""))
  local design_start = region:find('class="design" id="leftcolumn"')
  local list_region = design_start and region:sub(design_start) or region
  local chapters, seen = {}, {}
  for attrs, inner in list_region:gmatch("<a([^>]*)>(.-)</a>") do
    local href = attrs:match('href="([^"]+)"')
    if href then
      local url = M.resolve_url(base_url, href)
      local lower_url = url and url:lower() or ""
      local is_quiz = lower_url:find("quiz", 1, true) ~= nil
      if url and not seen[url] and not is_quiz then
        local title = attrs:match('title="([^"]*)"') or inner
        title = clean_inline(strip_tags(title))
        if title == "" then title = M.path_label(url) end
        if not title:find("测验", 1, true) then
          seen[url] = true
          chapters[#chapters + 1] = {
            url = url,
            title = title,
            path = M.path_label(url),
          }
        end
      end
    end
  end
  return chapters, tutorial_title
end

local function attr(attrs, name)
  if not attrs then return nil end
  local v = attrs:match(name .. '="([^"]*)"') or attrs:match(name .. "='([^']*)'")
  return v and decode(v) or nil
end

local function class_has(attrs, needle)
  local c = attr(attrs, "class") or ""
  return c:find(needle, 1, true) ~= nil
end

local tags_inline_empty = { span = true, font = true, i = true, b = true, code = true, em = true, strong = true }

function M.to_markdown(html, base_url)
  html = strip_noise(html)

  local lines = {}
  local line = ""
  local pre_stack = {}
  local pre_text = ""
  local links = {}
  local lists = {}
  local heading = nil
  local skip_link = 0
  local in_table = false
  local table_rows = {}
  local current_row = nil
  local cell_buf = nil

  local function flush_line()
    if line ~= "" then
      local text = trim(line)
      if not text:match("^#+$") then
        lines[#lines + 1] = text
      end
      line = ""
    end
  end

  local function ensure_blank()
    flush_line()
    if #lines > 0 and lines[#lines] ~= "" then
      lines[#lines + 1] = ""
    end
  end

  local function write(s)
    if s == "" or skip_link > 0 then return end
    if cell_buf ~= nil then
      cell_buf = cell_buf .. s
    elseif #links > 0 then
      links[#links].buf = links[#links].buf .. s
    else
      line = line .. s
    end
  end

  local function write_text(s)
    write(s)
  end

  local function close_pre_if_done()
    if #pre_stack == 0 then
      pre_text = pre_text:gsub("\r\n", "\n"):gsub("^\n+", ""):gsub("\n+$", "")
      ensure_blank()
      lines[#lines + 1] = "```"
      for _, l in ipairs(vim.split(pre_text, "\n", { plain = true })) do
        lines[#lines + 1] = (l:gsub("[ \t]+$", ""))
      end
      lines[#lines + 1] = "```"
      lines[#lines + 1] = ""
      pre_text = ""
    end
  end

  local function flush_table()
    if not in_table then return end
    ensure_blank()
    for ri, row in ipairs(table_rows) do
      local cells = {}
      for _, c in ipairs(row) do
        cells[#cells + 1] = clean_inline(c):gsub("|", "\\|")
      end
      lines[#lines + 1] = "| " .. table.concat(cells, " | ") .. " |"
      if ri == 1 then
        local seps = {}
        for _ = 1, #cells do seps[#seps + 1] = "---" end
        lines[#lines + 1] = "| " .. table.concat(seps, " | ") .. " |"
      end
    end
    lines[#lines + 1] = ""
    in_table = false
    table_rows = {}
    current_row = nil
    cell_buf = nil
  end

  local pos = 1
  local len = #html
  while pos <= len do
    local lt = html:find("<", pos, true)
    if not lt then
      local text = html:sub(pos)
      if #pre_stack > 0 then
        pre_text = pre_text .. decode(text)
      elseif in_table and cell_buf ~= nil then
        cell_buf = cell_buf .. text
      else
        write_text(decode(text):gsub("%s+", " "))
      end
      break
    end
    if lt > pos then
      local text = html:sub(pos, lt - 1)
      if #pre_stack > 0 then
        pre_text = pre_text .. decode(text)
      elseif in_table and cell_buf ~= nil then
        cell_buf = cell_buf .. text
      elseif skip_link == 0 then
        write_text(decode(text):gsub("%s+", " "))
      end
    end
    local gt = html:find(">", lt + 1, true)
    if not gt then break end
    local raw = html:sub(lt + 1, gt - 1)
    pos = gt + 1
    local closing = raw:match("^%s*/")
    local tag = (raw:match("^%s*/?%s*([%w%d]+)") or ""):lower()
    local attrs = raw:gsub("^%s*/?%s*[%w%d]+", ""):gsub("/%s*$", "")
    local self_close = raw:match("/%s*$") ~= nil

    if #pre_stack > 0 then
      if tag == "br" then
        pre_text = pre_text .. "\n"
      elseif closing then
        if tag == "pre" or tag == "div" then
          if #pre_stack > 0 then table.remove(pre_stack) end
          close_pre_if_done()
        end
      elseif not self_close then
        if tag == "pre" or tag == "div" then
          table.insert(pre_stack, tag)
        end
      end
    elseif in_table then
      if tag == "table" then
        if closing then flush_table() end
      elseif tag == "tr" then
        if closing then
          if current_row then table_rows[#table_rows + 1] = current_row end
          current_row = nil
        else
          current_row = {}
        end
      elseif tag == "td" or tag == "th" then
        if closing then
          if current_row then current_row[#current_row + 1] = cell_buf or "" end
          cell_buf = nil
        else
          cell_buf = ""
        end
      elseif tag == "br" then
        if cell_buf then cell_buf = cell_buf .. " " end
      elseif tags_inline_empty[tag] then
        -- ignore
      end
    elseif closing then
      if tag:match("^h[1-6]$") then
        ensure_blank()
        heading = nil
      elseif tag == "p" then
        ensure_blank()
      elseif tag == "div" then
        ensure_blank()
      elseif tag == "li" then
        flush_line()
      elseif tag == "ul" or tag == "ol" then
        table.remove(lists)
        ensure_blank()
      elseif tag == "blockquote" then
        ensure_blank()
        write("") -- noop
      elseif tag == "a" then
        if skip_link > 0 then
          skip_link = skip_link - 1
        else
          local link = table.remove(links)
          if link then
            local text = clean_inline(link.buf)
            if link.href and text ~= "" then
              write(("[%s](%s)"):format(text, link.href))
            elseif text ~= "" then
              write(text)
            end
          end
        end
      elseif tag == "strong" or tag == "b" then
        write("**")
      elseif tag == "em" or tag == "i" then
        write("*")
      elseif tag == "code" and not pre_stack[1] then
        write("`")
      end
    else
      if tag:match("^h[1-6]$") then
        ensure_blank()
        heading = tonumber(tag:sub(2))
        line = string.rep("#", heading) .. " "
      elseif tag == "p" then
        ensure_blank()
      elseif tag == "div" then
        if class_has(attrs, "example_code") or class_has(attrs, "hl-main") then
          pre_stack = { "div" }
          pre_text = ""
        elseif class_has(attrs, "archive-list") then
          -- skip? handled by noise/tail
        else
          ensure_blank()
        end
      elseif tag == "pre" then
        pre_stack = { "pre" }
        pre_text = ""
      elseif tag == "br" then
        if cell_buf ~= nil then
          cell_buf = cell_buf .. " "
        elseif line ~= "" then
          line = line .. " "
        end
      elseif tag == "hr" then
        ensure_blank()
        lines[#lines + 1] = "---"
        lines[#lines + 1] = ""
      elseif tag == "ul" or tag == "ol" then
        ensure_blank()
        table.insert(lists, { ordered = tag == "ol", index = 0 })
      elseif tag == "li" then
        local depth = math.max(0, #lists - 1)
        local list = lists[#lists] or { ordered = false, index = 0 }
        list.index = list.index + 1
        flush_line()
        line = string.rep("  ", depth) .. (list.ordered and (list.index .. ". ") or "- ")
      elseif tag == "table" then
        in_table = true
        table_rows = {}
        current_row = nil
        cell_buf = nil
      elseif tag == "img" then
        local src = attr(attrs, "src")
        local alt = attr(attrs, "alt") or "image"
        if src and not src:match("^data:") then
          local url = M.resolve_url(base_url, src)
          if url then
            write(("![%s](%s)"):format(clean_inline(alt), url))
          end
        end
      elseif tag == "a" then
        if not self_close then
          local href = attr(attrs, "href")
          local cls = attr(attrs, "class") or ""
          local resolved = href and M.resolve_url(base_url, href) or nil
          if cls:find("showbtn", 1, true) or (href and (href:find("/try/", 1, true) or href:find("runcode", 1, true))) then
            skip_link = skip_link + 1
          elseif #links == 0 then
            table.insert(links, { href = resolved, buf = "" })
          end
        end
      elseif tag == "strong" or tag == "b" then
        write("**")
      elseif tag == "em" or tag == "i" then
        write("*")
      elseif tag == "code" then
        write("`")
      end
    end
  end

  if in_table then flush_table() end
  if #pre_stack > 0 then
    pre_stack = {}
    close_pre_if_done()
  end
  ensure_blank()

  -- collapse multiple blank lines
  local cleaned = {}
  for _, l in ipairs(lines) do
    l = l:gsub("%s+$", "")
    if l ~= "" or (#cleaned > 0 and cleaned[#cleaned] ~= "") then
      cleaned[#cleaned + 1] = l
    end
  end
  while #cleaned > 0 and cleaned[1] == "" do table.remove(cleaned, 1) end
  while #cleaned > 0 and cleaned[#cleaned] == "" do table.remove(cleaned) end

  -- 过滤正文中穿插的测验 / 笔记 / 在线工具 / 参考手册等非正文小节
  local skip_words = { "测验", "笔记", "在线工具", "参考手册" }
  local filtered = {}
  local skip_level = nil
  local in_fence = false
  for _, l in ipairs(cleaned) do
    if l:match("^```") then
      in_fence = not in_fence
      if not skip_level then filtered[#filtered + 1] = l end
    elseif not in_fence and l:match("^(#+)%s") then
      local hashes, title = l:match("^(#+)%s*(.*)$")
      local lv = #hashes
      if skip_level and lv <= skip_level then skip_level = nil end
      if not skip_level then
        local drop = false
        for _, kw in ipairs(skip_words) do
          if title:find(kw, 1, true) then
            drop = true
            break
          end
        end
        if drop then
          skip_level = lv
        else
          filtered[#filtered + 1] = l
        end
      end
    elseif not skip_level then
      filtered[#filtered + 1] = l
    end
  end
  while #filtered > 0 and filtered[#filtered] == "" do table.remove(filtered) end
  while #filtered > 0 and filtered[1] == "" do table.remove(filtered, 1) end
  return filtered
end

return M
