-------------------------------------
-- title: pdf.lua
-- abstract: use Neovim as pdf reader (need pdftotext binaries)
-- author: Kevin
-- date: 16 Dec 2026, 16:32
-------------------------------------

local M = {
  pdf_cache = {}
}

---Read file and load buffer
---@private
---@param cache_file string file already created to load and show in buffer
local function read_file(cache_file)
  local command = ("bdelete | edit %s | set readonly | set filetype=text"):format(cache_file)
  vim.cmd(command)
end

---Load pdf file using <pdftotext> shell command
---@param file string pdf file to be displayed
function M.load_pdf(file)
  if vim.g[file] == 1 then return end

  local pdf_file = vim.fn.escape(vim.fn.expand(file), "'")
  local pdf_cache_file = ""

  if M.pdf_cache[pdf_file] ~= nil then
    pdf_cache_file = M.pdf_cache[pdf_file]
    read_file(pdf_cache_file)
  else
    local temp_file = ("%s_%s.txt"):format(vim.fn.tempname(), vim.fn.fnamemodify(file, ":t:r"))
    pdf_cache_file = vim.fn.escape(temp_file, "'")
    local shell_command = ("pdftotext -nopgbrk -layout '%s' '%s'"):format(pdf_file, pdf_cache_file)
    vim.fn.system(shell_command, {})

    read_file(pdf_cache_file)
    M.pdf_cache[pdf_file] = pdf_cache_file
  end

  vim.g[file] = 1
end

---Convert from markdown to pdf, using pandoc
---@param cmd? string extra command args
function M.convert_md_to_pdf(cmd)
  if vim.bo.ft ~= 'markdown' then
    local err_msg = "TOpdf: fileType < %s > not supported" .. vim.bo.ft
    vim.notify(err_msg, vim.log.levels.ERROR, { title = "PDF export" })
    return
  end

  assert(vim.fn.executable 'pandoc' == 1, "TOpdf: pandoc binary is required")

  local file_path = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":p")
  local pdf_out_path = vim.fn.fnamemodify(file_path, ":r") .. ".pdf"
  local dir_file_path = vim.fs.dirname(file_path)
  local extra_args = cmd and cmd ~= "" and vim.split(cmd, "%s+", { trimempty = true }) or {}
  for index, arg in ipairs(extra_args) do
    if arg:match("^%-%-engine=") then
      extra_args[index] = arg:gsub("^%-%-engine=", "--pdf-engine=")
    elseif arg == "--engine" then
      extra_args[index] = "--pdf-engine"
    end
  end
  local mermaid_filter = vim.fn.stdpath("data") .. "/.venv/bin/pandoc-mermaid"
  local mermaid_cli = vim.fs.joinpath(vim.fn.stdpath("config"), "lua", "lib", "mermaid-cli")
  local data_dir = vim.fn.stdpath("data")

  assert(vim.fn.executable(mermaid_filter) == 1, "TOpdf: pandoc-mermaid filter is required")
  assert(vim.fn.executable(mermaid_cli) == 1, "TOpdf: Mermaid CLI wrapper is required")

  local args = {
    "pandoc",
    "-V", "geometry:margin=1.5cm",
    "--lua-filter", vim.fs.joinpath(data_dir, "parse-html.lua"),
    "--template", vim.fs.joinpath(data_dir, "keisvogel.latex"),
    "-f", "gfm+alerts",
    '--filter', mermaid_filter,
    "--lua-filter", vim.fs.joinpath(vim.fn.stdpath("config"), "lua", "lib", "resize-mermaid.lua"),
    '-M', 'toc-no-title=true',
    '-M', 'mermaid-format=png',
    '-M', 'mermaid-scale=1',
    "--resource-path", dir_file_path,
    file_path,
    "-o", pdf_out_path,
    "--syntax-highlighting", "tango",
  }

  if next(extra_args) then
    vim.list_extend(args, extra_args)
  end

  local source = table.concat(vim.fn.readfile(file_path, "b"), "\n")
  local fingerprint = vim.fn.sha256(source .. "\0" .. table.concat(args, "\0"))
  local temp_dir = vim.fs.joinpath(
    vim.uv.os_tmpdir(),
    "nvim-pandoc",
    vim.fn.sha256(file_path),
    os.date("%Y-%m-%d")
  )
  local cache_marker = vim.fs.joinpath(temp_dir, "input.sha256")

  if vim.fn.filereadable(pdf_out_path) == 1
      and vim.fn.readfile(cache_marker)[1] == fingerprint then
    vim.notify("TOpdf: unchanged PDF already generated today")
    vim.ui.open(pdf_out_path)
    return
  end

  if vim.fn.mkdir(temp_dir, "p") ~= 1 and vim.fn.isdirectory(temp_dir) ~= 1 then
    vim.notify("TOpdf: could not create temporary directory: " .. temp_dir, vim.log.levels.ERROR,
      { title = "TOpdf: export" })
    return
  end

  vim.notify("TOpdf: starting conversion...")
  vim.system(args, { text = true, cwd = temp_dir, env = { MERMAID_BIN = mermaid_cli } }, function(obj)
    vim.schedule(function()
      if obj.code ~= 0 then
        local output = obj.stderr ~= "" and obj.stderr or obj.stdout
        vim.notify(("TOpdf: pandoc exited with code %d\n%q"):format(obj.code, output), vim.log.levels.ERROR,
          { title = "TOpdf: export" })
        return
      end

      if vim.fn.writefile({ fingerprint }, cache_marker) ~= 0 then
        vim.notify("TOpdf: could not update temporary cache marker", vim.log.levels.WARN,
          { title = "TOpdf: export" })
      end

      if obj.stdout ~= "" then
        vim.notify("TOpdf: stdout => " .. obj.stdout)
      end

      vim.notify("TOpdf: conversion complete")
      vim.ui.open(pdf_out_path)
    end)
  end)
end

return M