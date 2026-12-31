if vim.g.loaded_runoob_nvim then
  return
end
vim.g.loaded_runoob_nvim = true

vim.api.nvim_create_user_command("Runoob", function(opts)
  local mod = require("runoob")
  if opts.args and opts.args ~= "" then
    mod.open_url(opts.args)
  else
    mod.open_main()
  end
end, { nargs = "?", desc = "打开菜鸟教程内置阅读器" })

vim.api.nvim_create_user_command("RunoobFile", function()
  require("runoob").open_or_create_file()
end, { desc = "Runoob: 打开或新建代码文件" })

vim.api.nvim_create_user_command("RunoobTree", function()
  require("runoob").toggle_sidebar()
end, { desc = "Runoob: 打开/关闭教程书架目录树" })

-- 用户命令必须大写；提供小写缩写
vim.cmd("cnoreabbrev <silent> runoob Runoob")
