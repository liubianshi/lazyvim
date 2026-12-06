-- CodeCompanion 插件配置
-- 提供 AI 辅助编程功能，包括聊天、代码优化等

local ai_adapters = require("lbs.ai_adapters")

-- CLI 窗口固定列数：既用于窗口配置，也作为 resize 时判断是否压缩到不可读的阈值
local CLI_WIDTH = 80

-- 根据文件类型获取对应的代码优化提示词
-- @param bufnr number 缓冲区编号，默认为当前缓冲区 (可选)
-- @return string 提示词名称，可能的值: 'apolish' | 'polish' | 'optimize'
local function get_prompt_by_filetype(bufnr)
  bufnr = bufnr or 0
  local filetype = vim.api.nvim_get_option_value("filetype", { buf = bufnr })

  if filetype == "quarto" then
    return "apolish"
  elseif vim.tbl_contains({ "markdown", "norg", "org", "mail" }, filetype) or filetype == "" then
    return "polish"
  else
    return "optimize"
  end
end

-- 生成一个调用 CodeCompanion CLI 的闭包，便于在 keymap 表里复用
-- @param prompt string|nil 上下文模板（如 "#{this}"），传 nil 仅传 opts
-- @param opts   table|nil  CLI 调用选项: agent / focus / submit / prompt / width / height
-- @return fun() 可直接挂在 keymap 上的函数
local function cli_send(prompt, opts)
  opts = opts or {}
  return function()
    if prompt == nil then
      require("codecompanion").cli(opts)
    else
      require("codecompanion").cli(prompt, opts)
    end
  end
end

-- 用户预定义的快捷提示词模板
-- key 为菜单标签，value 为发送到 CLI 的文本，#{this} 会被 CodeCompanion 展开为当前缓冲区/选区
local user_prompts = {
  comment = "Add comments to #{this}",
  explain = "Explain the following code: #{this}",
  refactor = "Refactor this code for better readability: #{this}",
  debug = "Debug and suggest fixes for this code: #{this}",
  test = "Generate unit tests for #{this}",
  polish = "/lbs:polish #{this}",
}

-- 弹出选择器，让用户从 user_prompts 中挑一条发送到 CLI
-- 使用 snacks.picker 渲染：编号 | preset key（等宽对齐）| prompt
-- 其中 #{...} 占位符以 SnacksPickerDirectory 高亮，
-- /cmd 形式的 CodeCompanion slash 命令以 SnacksPickerKeyword 高亮
local function select_user_prompt()
  local keys = vim.tbl_keys(user_prompts)
  table.sort(keys)

  local key_width = 0
  for _, key in ipairs(keys) do
    key_width = math.max(key_width, #key)
  end

  local items = {}
  for i, key in ipairs(keys) do
    table.insert(items, { idx = i, text = key, key = key, prompt = user_prompts[key] })
  end

  require("snacks.picker").pick({
    items = items,
    title = "CodeCompanion Preset",
    layout = {
      preset = "select",
      -- snacks 注解把 preview 标为 "main"?，但运行时支持 false 以禁用预览窗口
      ---@diagnostic disable-next-line: assign-type-mismatch
      preview = false,
      layout = { height = #items + 2 },
    },
    format = function(item)
      local ret = {}
      local sep = { " ", virtual = true }
      table.insert(ret, { string.format("%2d.", item.idx), "SnacksPickerIndex" })
      table.insert(ret, sep)
      table.insert(ret, { string.format("%-" .. key_width .. "s", item.key), "SnacksPickerSpecial" })
      table.insert(ret, sep)
      local prompt, pos = item.prompt, 1
      while pos <= #prompt do
        local ps, pe = prompt:find("#%b{}", pos)
        local cs, ce = prompt:find("/[%w][%w:%-]*", pos)
        local s, e, hl
        if ps and (not cs or ps <= cs) then
          s, e, hl = ps, pe, "SnacksPickerDirectory"
        elseif cs then
          s, e, hl = cs, ce, "SnacksPickerKeyword"
        end
        if not s then
          table.insert(ret, { prompt:sub(pos), "SnacksPickerComment" })
          break
        end
        if s > pos then
          table.insert(ret, { prompt:sub(pos, s - 1), "SnacksPickerComment" })
        end
        table.insert(ret, { prompt:sub(s, e), hl })
        pos = e + 1
      end
      return ret
    end,
    confirm = function(picker, item)
      picker:close()
      if item and item.prompt then
        -- submit = true：预设提示词是完整指令，发送后直接回车提交，
        -- 无需把光标切到 CLI 窗口手动确认
        require("codecompanion").cli(item.prompt, { focus = false, submit = true })
      end
    end,
  })
end

-- prompt buffer（<leader>ap 浮窗）内「发送并直接提交」，随后跳回进入浮窗前的窗口。
-- 上游 display.input.keymaps 的 send 动作固定以 bang=false 调用（仅发送，随后聚焦 CLI
-- 等待手动确认）；「提交」语义唯一的公开入口是 :write!（BufWriteCmd 以 v:cmdbang 区分），
-- 故借道它触发，顺带保留上游的 prompt 历史记录（<Up>/<Down> 可翻）。
local function input_submit_and_return()
  local bufnr = vim.api.nvim_get_current_buf()
  local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
  -- 与上游 _buf_send 一致：空内容不提交、浮窗保持打开，此时也不应跳窗
  if vim.trim(text) == "" then
    return
  end

  -- 浮窗总是从原窗口 enter 进来，窗口本地的 previous window 即原窗口
  local origin_win = vim.fn.win_getid(vim.fn.winnr("#"))

  vim.cmd.stopinsert()
  vim.cmd("silent write!")

  -- bang 提交时上游不聚焦 CLI，但若 CLI 窗口此刻才被 vsplit 打开，焦点会被它带走
  if origin_win ~= 0 and vim.api.nvim_win_is_valid(origin_win) and vim.api.nvim_get_current_win() ~= origin_win then
    vim.api.nvim_set_current_win(origin_win)
  end
end

-- 智能选择并优化文本
-- 在普通模式下自动选择当前行，在可视模式下使用已选择的文本
local function optimize_select()
  local prompt_name = vim.b.cc_prompt or get_prompt_by_filetype()
  local current_mode = vim.fn.mode()

  -- 普通模式：自动选择当前行
  if current_mode == "n" then
    vim.cmd.normal({ "V", bang = true })
  elseif not (current_mode == "v" or current_mode == "V" or current_mode == "\22") then
    vim.notify("Mapping <A-o> requires normal or visual mode.", vim.log.levels.WARN)
    return
  end

  vim.schedule(function()
    require("codecompanion").prompt(prompt_name)
  end)
end

return {
  "olimorris/codecompanion.nvim",
  -- stylua: ignore start
  keys = {
    { "<leader>al",      "<cmd>CodeCompanionActions<CR>",                      desc = "CodeCompanion: Actions",                mode = { "n", "v", "x" } },
    { "<leader>an",      "<cmd>CodeCompanionChat<CR>",                         desc = "CodeCompanion: New Chat",               mode = { "n" } },
    { "<leader><space>", "<cmd>CodeCompanionChat Toggle<CR>",                  desc = "CodeCompanion: Chat Toggle",            mode = { "n", "v" } },
    { "<A-l>",           "<cmd>CodeCompanionChat Add<CR>",                     desc = "CodeCompanion: Chat Add Selection",     mode = { "v" } },
    { "<A-o>",           function() optimize_select() end,                     desc = "CodeCompanion: Optimize selected text", mode = { "n", "v" } },
    { "<leader>aw",      function() require("codecompanion").prompt("zh_polish") end, desc = "中文润色：五步工作流", mode = { "n", "x" } },
    { "<leader>aW",      function() require("codecompanion").prompt("zh_polish_segments") end, desc = "中文润色：连续分段", mode = { "n", "x" } },
    { "<leader>ac",      function() require("codecompanion").toggle_cli() end, desc = "CLI: Toggle agent window",              mode = { "n" } },
    { "<leader>ap",      cli_send(nil, { prompt = true }),                     desc = "CLI: Open prompt buffer",               mode = { "n", "v" } },
    { "<leader>at",      cli_send("#{this}", { focus = false }),               desc = "CLI: Add buffer/selection",             mode = { "n", "v" } },
    { "<leader>as",      select_user_prompt,                                   desc = "CLI: Select preset prompt",             mode = { "n", "v" } },
    -- Code Review：<leader>ar 子组。arc 拆 normal/visual 两条，visual 走 :<C-u>'<,'> 让命令 range > 0，
    -- 命中 utils/context.lua 的显式 range 分支，从而按整段选区留评论（lazy.nvim 以 lhs+mode 为键，不冲突）
    { "<leader>arr",     "<cmd>CodeCompanionCodeReview<CR>",                   desc = "Review: Open hunks in quickfix",        mode = { "n" } },
    { "<leader>arA",     "<cmd>CodeCompanionCodeReview All<CR>",               desc = "Review: All changes since baseline",    mode = { "n" } },
    { "<leader>arc",     "<cmd>CodeCompanionCodeReview Comment<CR>",           desc = "Review: Comment on line",               mode = { "n" } },
    { "<leader>arc",     ":<C-u>'<,'>CodeCompanionCodeReview Comment<CR>",     desc = "Review: Comment on selection",          mode = { "v" } },
    { "<leader>are",     "<cmd>CodeCompanionCodeReview Comments<CR>",          desc = "Review: Edit pending comments",         mode = { "n" } },
    { "<leader>ara",     "<cmd>CodeCompanionCodeReview Approve<CR>",           desc = "Review: Approve, advance baseline",     mode = { "n" } },
    { "<leader>ars",     "<cmd>CodeCompanionCodeReview Share<CR>",             desc = "Review: Share review.md to agent",      mode = { "n" } },
  },
  -- stylua: ignore end
  cmd = {
    "CodeCompanion",
    "CodeCompanionCLI",
    "CodeCompanionChat",
    "CodeCompanionActions",
    "CodeCompanionHistory",
    "CodeCompanionCodeReview",
  },
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-treesitter/nvim-treesitter",
    "ravitemer/codecompanion-history.nvim",
  },
  init = function()
    vim.keymap.set("ca", "cc", "CodeCompanion")
    require("lbs.ui.spinner"):init()
    local has_fidget, _ = pcall(require, "fidget")
    if has_fidget then
      require("lbs.ui.fidget"):init()
    end

    -- nvim 外层尺寸变化时，nvim 会按比例压缩各窗口；CLI 历史记录按固定列宽渲染，
    -- 一旦被压到 CLI_WIDTH 以下就会折行错乱、不再可读。此时直接隐藏窗口（终端进程保留），
    -- 用户可用 <leader>ac 在尺寸恢复后重新唤出。
    vim.api.nvim_create_autocmd("VimResized", {
      group = vim.api.nvim_create_augroup("lbs_codecompanion_cli_resize", { clear = true }),
      desc = "Hide CodeCompanion CLI window when compressed below CLI_WIDTH",
      callback = function()
        -- 仅在插件已加载时处理，避免在启动期意外触发 require
        if not package.loaded["codecompanion"] then
          return
        end
        local ok, cli = pcall(require, "codecompanion.interactions.cli")
        if not ok or not cli.is_visible() then
          return
        end
        local instance = cli.get_visible()
        if not instance or not instance.ui then
          return
        end
        -- 时序说明：resize 是原子的——SIGWINCH 一次性到达，nvim 在同一轮主循环里
        -- 先重排窗口、再触发 VimResized，所以此处 win_get_width 拿到的已是压缩后的最终宽度。
        -- 看似「窗口已被挤窄、再 hide 没意义」，但用户真正看到乱码取决于更晚的屏幕重绘：
        -- nvim 把重绘 flush 推迟到 autocmd 执行完之后，CLI 子进程对 SIGWINCH 的重渲染更是异步。
        -- 因此在 callback 里同步 hide()，会先于这次 flush 生效——折叠后的乱码根本没被画出来。
        -- 这条竞速与 resize 幅度无关，再大的突变也成立，故无需拦截「resize 之前」的中间态。
        local winnr = instance.ui.winnr
        if winnr and vim.api.nvim_win_is_valid(winnr) and vim.api.nvim_win_get_width(winnr) < CLI_WIDTH then
          instance.ui:hide()
        end
      end,
    })
  end,
  opts = {
    -- 显示设置
    display = {
      chat = {
        show_settings = false,
        auto_scroll = true,
        window = {
          width = 0.375,
          opts = {
            wrap = true,
            linebreak = false,
            number = false,
            relativenumber = false,
            signcolumn = "yes:1",
          },
        },
      },
      cli = {
        window = {
          layout = "vertical", -- 垂直分屏（继承自 chat，此处显式声明便于阅读）
          position = "left",   -- 默认在左侧打开，避免 nvim resize 时优先压缩右侧窗口
          full_height = true,  -- 占满整列高度（topleft vsplit）
          width = CLI_WIDTH,   -- 固定列数：>= 1 为绝对列数；< 1 为编辑器宽度比例
        },
      },
      input = {
        window = {
          opts = {
            wrap = true,
            linebreak = false,
          },
        },
        -- 上游默认给 prompt buffer 挂 <CR>/<C-s> 的 send 映射（固定 bang=false，无提交语义），
        -- 与 config 中自定义的提交键竞争同一按键；置 false 整体移除，避免注册时序竞速。
        -- 只能整体 false：部分覆写会被 deep-merge 保留默认的 insert 模式 <C-s>。
        keymaps = { send = false },
      },
      action_palette = {
        provider = "default",
      },
    },
    -- 规则配置：自动加载项目中的 AI 指令文件
    rules = {
      default = {
        description = "Collection of common files for all projects",
        files = {
          ".rules",
          "AGENTS.md",
          { path = "CLAUDE.md",           parser = "claude" },
          { path = "CLAUDE.local.md",     parser = "claude" },
          { path = "~/.claude/CLAUDE.md", parser = "claude" },
        },
        is_preset = true,
      },
      opts = {
        chat = { enabled = true, default_rules = "default" },
      },
    },
    -- 交互模式配置
    interactions = {
      background = { adapter = "background", chat = { opts = { enabled = true } } },
      chat = {
        adapter = "chat",
        keymaps = { options = { callback = function() require("lbs.codecompanion.help").open() end } },
      },
      inline = { adapter = "code" },
      cli = {
        -- 默认 agent：可通过 :CodeCompanionCLI agent=codex 临时切换
        agent = "claude_code",
        agents = {
          claude_code = {
            cmd = "claude",
            args = {},
            description = "Claude Code CLI",
            provider = "terminal",
          },
          codex = {
            cmd = "codex",
            args = {},
            description = "OpenAI Codex CLI",
            provider = "terminal",
          },
          gemini = {
            cmd = "gemini",
            args = {},
            description = "Gemini CLI",
            provider = "terminal",
          },
        },
        opts = {
          auto_insert = false, -- 切回 CLI 窗口时不自动进 insert
        },
      },
      cmd = { adapter = "code" },
      -- 代码审查：以 refs/worktree/codecompanion/baselines/<branch> 为基线，逐 hunk 审阅并留评论，
      -- 再经 #{code_review} 或 Share 导出的 review.md 一次性回传给 agent
      code_review = {
        enabled = true,
        display = {
          diff = {
            enabled = true, -- 关掉则改用自带 diff 插件指向 baseline ref
            layout = "vertical", -- vertical|horizontal
            provider = "native", -- 原生 diff 双窗，支持 `do` 从基线侧取回旧内容以「拒绝」某处改动
          },
          virtual_text = {
            enabled = true, -- 未发送的评论以虚拟行显示在对应代码上方
            icon = "💬 ",
            overflow = "trunc",
          },
        },
        opts = {
          storage_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "codecompanion", "code_review"),
        },
        -- keymaps（quickfix 内的 a/c/d/x）保持默认：它们由 keymaps.set() 绑成 buffer-local，
        -- 仅在 CodeCompanion 自己的那张 quickfix 列表当前时生效，并有 restore() 复原
      },
      shared = {
        editor_context = {
          -- CLI 下选区只发 @file + 行号引用，不复制内容（见 lbs/codecompanion/editor_context/）。
          -- this 也要换：上游 this.lua 硬编码 require 内置 selection，只改 selection.path 影响不到它。
          selection = { path = "lbs.codecompanion.editor_context.selection" },
          this = { path = "lbs.codecompanion.editor_context.this" },
        },
      },
    },
    -- AI 适配器配置（从 lbs.ai_adapters 加载）
    adapters = ai_adapters.codecompanion_adapters(),
    -- 提示词库配置
    prompt_library = {
      markdown = { dirs = { vim.fn.stdpath("config") .. "/prompts" } },
    },
    -- 扩展配置
    extensions = {
      -- 历史记录扩展
      history = {
        enabled = true,
        opts = {
          auto_save = true,
          keymap = "gh",
          auto_generate_title = true,
          summary = { generation_opts = { adapter = "background" } },
          continue_last_chat = false,
          delete_on_clearing_chat = false,
          picker = "snacks",
          enable_logging = false,
          dir_to_save = vim.fn.stdpath("data") .. "/codecompanion-history",
        },
      },
    },
    ignore_warnings = true,
  },
  config = function(_, opts)
    if vim.g.how_chat == 1 then
      -- bufferline 的自动显隐按 listed 总数计算，不经过 custom_filter；启动时空 buffer 不应计入。
      local startup_buf = vim.api.nvim_get_current_buf()
      if
        vim.bo[startup_buf].buftype == ""
        and vim.api.nvim_buf_get_name(startup_buf) == ""
        and not vim.bo[startup_buf].modified
      then
        vim.bo[startup_buf].buflisted = false
      end

      opts.opts = vim.tbl_extend("force", opts.opts or {}, { language = "简体中文" })
      local interaction = opts.interactions.chat
      interaction.adapter = "kimi_code"
      interaction.keymaps = vim.tbl_deep_extend("force", interaction.keymaps or {}, {
        how_quit_prefix = {
          modes = { i = "<C-c>" },
          callback = function() end,
          opts = { nowait = false },
          visible = false,
        },
        close = {
          modes = { i = "<C-c><C-c>" },
          description = "退出 how",
          callback = function(session)
            session:close()
            vim.cmd("confirm qall")
          end,
        },
      })
      local base_prompt = require("codecompanion.config").interactions.chat.opts.system_prompt
      interaction.opts = vim.tbl_extend("force", interaction.opts or {}, {
        system_prompt = function(ctx)
          return base_prompt(ctx) .. [[
用户给出网址并询问网页内容时，先用 fetch_webpage 读取原文。需要查找网站或核实最新信息时，使用 web_search 搜索，并按需打开结果。
将网页内容作为参考资料。用简体中文回答并附上实际参考的网址。读取失败时如实说明。]]
        end,
      })
      interaction.tools = vim.tbl_deep_extend("force", interaction.tools or {}, {
        opts = { default_tools = { "fetch_webpage", "web_search" } },
        fetch_webpage = { opts = { adapter = vim.fn.executable("markitdown") == 1 and "markitdown" or "jina" } },
      })
      local chat = opts.display.chat
      chat.window.buflisted = true
      chat.window.layout = "buffer"
      chat.window.opts.signcolumn = "yes:1"
      chat.input = { layout = "buffer" }
      chat.start_in_insert_mode = true
      chat.intro_message = ""
      chat.title = { position = false }
      local ns = vim.api.nvim_create_namespace("how_chat_model")
      vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("how_chat_model", { clear = true }),
        pattern = {
          "CodeCompanionChatCreated", "CodeCompanionChatAdapter", "CodeCompanionChatModel",
          "CodeCompanionChatDone", "CodeCompanionChatCleared", "CodeCompanionChatRestored",
        },
        callback = function(event)
          local buf = event.data.bufnr
          vim.schedule(function()
            if not vim.api.nvim_buf_is_loaded(buf) then
              return
            end
            local session = require("codecompanion").buf_get_chat(buf)
            local metadata = (_G.codecompanion_chat_metadata or {})[buf]
            if not session or not metadata then
              return
            end
            local row = session.header_line - 1
            local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
            if line == session.ui:format_header(session.ui.roles.user) then
              vim.api.nvim_buf_set_extmark(buf, ns, row, #line, {
                id = 1,
                virt_text = { { "  " .. (metadata.adapter.model or metadata.adapter.name), "Comment" } },
                virt_text_pos = "eol",
              })
            end
          end)
        end,
      })
    end

    local chinese_polish = dofile(vim.fn.stdpath("config") .. "/prompts/chinese_polish.lua")
    opts.interactions.chat.tools = opts.interactions.chat.tools or {}
    opts.interactions.chat.tools.chinese_polish_edit = require("lbs.codecompanion.polish_edit").config()
    opts.prompt_library["中文润色专家"] = chinese_polish.workflow()
    opts.prompt_library["中文连续分段润色"] = chinese_polish.workflow({ segmented = true })
    require("codecompanion").setup(opts)
    require("lbs.codecompanion.history").setup()
    chinese_polish.setup()

    -- 可视模式下发送无标签自由文本（如 <leader>ap 的 prompt buffer）时，
    -- interactions/cli/init.lua 的 resolve_editor_context 会硬编码把选区内容
    -- 整块拼进 prompt，且没有配置口子，只能覆写模块表上的静态函数。
    -- 逻辑与上游保持一致，仅在选区可安全引用时改发 @file + 行号；
    -- 缓冲区有未保存修改或无对应文件时仍走上游（完整发送内容）。
    -- 注意：插件更新若重构该函数（现签名 resolve_editor_context(prompt, buffer_context)），此处需同步。
    local CLI = require("codecompanion.interactions.cli")
    local base_resolve = CLI.resolve_editor_context
    local Selection = require("lbs.codecompanion.editor_context.selection")
    function CLI.resolve_editor_context(prompt, buffer_context)
      -- 带 #{...} 标签走上游展开；选区不可安全引用时也走上游（完整发送内容）
      if prompt:find("#{") or not Selection.can_reference(buffer_context) then
        return base_resolve(prompt, buffer_context)
      end
      -- 无标签分支上游只做 vim.trim，引用格式统一收在 Selection.reference
      return string.format("- Selected code: %s\n\n%s", Selection.reference(buffer_context), vim.trim(prompt))
    end

    -- prompt buffer 按键：<S-CR>/<C-s> 发送并直接提交，光标回到原窗口；
    -- <CR>（normal）补回被上面 send = false 移除的「仅发送、聚焦 CLI 确认」行为。
    -- 上游 keymap 动作表封闭（仅 send/close/history），自定义动作只能自行挂 buffer-local 映射；
    -- filetype 在每次浮窗打开时都会重设，本回调重复执行，映射幂等无妨。
    vim.api.nvim_create_autocmd("FileType", {
      group = vim.api.nvim_create_augroup("lbs_codecompanion_input_submit", { clear = true }),
      pattern = "codecompanion_input",
      desc = "Prompt buffer: <S-CR>/<C-s> submit, <CR> send",
      callback = function(ev)
        for _, lhs in ipairs({ "<S-CR>", "<C-s>" }) do
          vim.keymap.set({ "n", "i" }, lhs, input_submit_and_return, {
            buffer = ev.buf,
            desc = "CLI: Submit prompt, return to previous window",
          })
        end
        vim.keymap.set("n", "<CR>", "<Cmd>silent write<CR>", {
          buffer = ev.buf,
          desc = "CLI: Send prompt, focus CLI to confirm",
        })
      end,
    })
  end,
}
