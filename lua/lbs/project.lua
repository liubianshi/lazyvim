local M = {}

M.config = {
  detection_methods = { "pattern", "lsp" },
  patterns = {
    ".git",
    "_darcs",
    ".hg",
    ".bzr",
    ".svn",
    ".root",
    ".project",
    "R",
    ".obsidian",
    "Makefile",
    "package.json",
    "namespace",
    "VERSION",
    ".exercism",
  },
  ignore_lsp = {},
  exclude_dirs = { "~", "/tmp", "/tmp/*", "~/Downloads" },
  silent_chdir = false,
}

local initialized = false

local function normalize_dir(dir)
  if not dir or dir == "" then
    return nil
  end
  local norm = vim.fs.normalize(dir)
  if norm ~= "/" then
    norm = norm:gsub("/+$", "")
  end
  return norm
end

-- 将 exclude_dirs 规则展开为 { path, recursive } 列表（同时包含 realpath，兼容 macOS /tmp -> /private/tmp）
local function build_exclude_rules()
  local rules = {}
  local seen = {}

  local function add(p, recursive)
    local norm = normalize_dir(p)
    if not norm then
      return
    end
    local key = (recursive and "R:" or "E:") .. norm
    if not seen[key] then
      seen[key] = true
      rules[#rules + 1] = { path = norm, recursive = recursive }
    end
  end

  for _, raw in ipairs(M.config.exclude_dirs) do
    local recursive = raw:sub(-2) == "/*"
    local base = recursive and raw:sub(1, -3) or raw
    local norm = normalize_dir(base)
    if norm then
      add(norm, recursive)
      local real = vim.uv.fs_realpath(norm)
      if real then
        add(real, recursive)
      end
    end
  end

  return rules
end

local exclude_rules = nil

local function is_excluded(dir)
  local norm = normalize_dir(dir)
  if not norm then
    return true
  end
  exclude_rules = exclude_rules or build_exclude_rules()

  local real = vim.uv.fs_realpath(norm)
  local candidates = { norm }
  if real and real ~= norm then
    candidates[2] = normalize_dir(real)
  end

  for _, cand in ipairs(candidates) do
    for _, rule in ipairs(exclude_rules) do
      if rule.recursive then
        if cand == rule.path or vim.startswith(cand, rule.path .. "/") then
          return true
        end
      else
        if cand == rule.path then
          return true
        end
      end
    end
  end

  return false
end

local function is_normal_file_buf(bufnr)
  local bt = vim.bo[bufnr].buftype
  return bt == "" or bt == "acwrite"
end

function M.find_pattern_root(bufnr)
  bufnr = bufnr or 0
  local matched = nil
  local pattern_set = {}
  for _, p in ipairs(M.config.patterns) do
    pattern_set[p] = true
  end

  local root = vim.fs.root(bufnr, function(name)
    if pattern_set[name] then
      matched = name
      return true
    end
    return false
  end)

  if root then
    return normalize_dir(root), "pattern " .. (matched or "")
  end
  return nil
end

function M.find_lsp_root(bufnr)
  bufnr = bufnr or 0
  local clients = vim.lsp.get_clients({ bufnr = bufnr })
  if #clients == 0 then
    return nil
  end

  for _, client in ipairs(clients) do
    if not vim.tbl_contains(M.config.ignore_lsp, client.name) then
      local root = client.root_dir or (client.config and client.config.root_dir)
      if root and root ~= "" then
        return normalize_dir(root), '"' .. client.name .. '" lsp'
      end
    end
  end

  return nil
end

function M.get_project_root(bufnr)
  bufnr = bufnr or 0
  for _, method in ipairs(M.config.detection_methods) do
    if method == "pattern" then
      local root, desc = M.find_pattern_root(bufnr)
      if root then
        return root, desc
      end
    elseif method == "lsp" then
      local root, desc = M.find_lsp_root(bufnr)
      if root then
        return root, desc
      end
    end
  end
  return nil
end

function M.set_pwd(dir, method)
  local norm = normalize_dir(dir)
  if not norm or is_excluded(norm) then
    return false
  end

  local cwd = normalize_dir(vim.fn.getcwd())
  if cwd ~= norm then
    local ok = pcall(vim.api.nvim_set_current_dir, norm)
    if not ok then
      return false
    end
    if not M.config.silent_chdir then
      vim.notify("Set CWD to " .. norm .. " using " .. (method or "unknown"))
    end
  end
  return true
end

function M.on_buf_enter(bufnr)
  if vim.v.vim_did_enter == 0 then
    return
  end

  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) or not is_normal_file_buf(bufnr) then
    return
  end

  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" then
    return
  end

  local current_dir = normalize_dir(vim.fs.dirname(name))
  if not current_dir or vim.fn.isdirectory(current_dir) == 0 or is_excluded(current_dir) then
    return
  end

  local root, method = M.get_project_root(bufnr)
  if root then
    M.set_pwd(root, method)
  end
end

function M.setup(opts)
  if opts then
    M.config = vim.tbl_deep_extend("force", M.config, opts)
    exclude_rules = nil
  end

  if initialized then
    return
  end

  exclude_rules = build_exclude_rules()

  local group = vim.api.nvim_create_augroup("LBS_Project", { clear = true })

  vim.api.nvim_create_autocmd({ "VimEnter", "BufEnter" }, {
    group = group,
    nested = true,
    desc = "Project: Auto-switch CWD to project root",
    callback = function(ev)
      M.on_buf_enter(ev.buf)
    end,
  })

  if vim.tbl_contains(M.config.detection_methods, "lsp") then
    vim.api.nvim_create_autocmd("LspAttach", {
      group = group,
      desc = "Project: Recalculate project root on LSP attach",
      callback = function(ev)
        if ev.buf == vim.api.nvim_get_current_buf() then
          M.on_buf_enter(ev.buf)
        end
      end,
    })
  end

  vim.api.nvim_create_user_command("ProjectRoot", function()
    M.on_buf_enter(0)
  end, { desc = "Switch CWD to detected project root" })

  initialized = true
end

return M
