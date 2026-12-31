local M = {}

local cache = {}
local CACHE_TTL = 300 -- seconds

function M.get(url, opts)
  opts = opts or {}
  local cached = cache[url]
  local now = os.time()
  if cached and not opts.force and (now - cached.time) < CACHE_TTL then
    return cached.body
  end
  local cmd = {
    "curl", "-fsSL", "--max-time", "25", "--connect-timeout", "10",
    "-A", "Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/123.0",
    url,
  }
  local body = vim.fn.system(cmd)
  if vim.v.shell_error ~= 0 or type(body) ~= "string" or body == "" then
    return nil, ("请求失败: %s"):format(vim.trim(body or "network error"))
  end
  cache[url] = { time = now, body = body }
  return body
end

function M.clear()
  cache = {}
end

return M
