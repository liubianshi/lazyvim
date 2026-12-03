return {
  { -- junegunn/vim-easy-align: text alignment tool --------------------- {{{3
    "junegunn/vim-easy-align",
    init = function()
      vim.g.easy_align_ignore_groups = {}
      vim.keymap.set({ "n", "x" }, "ga", "<Plug>(EasyAlign)", { desc = "Easy Align" })
    end,
    keys = { "ga" },
    cmd = "EasyAlign",
    event = "VeryLazy",
  },

  { -- stevearc/quicker.nvim: Improved quickfix ------------------------- {{{3
    "stevearc/quicker.nvim",
    event = "FileType qf",
    config = function()
      vim.keymap.set("n", "<leader>uq", function()
        require("quicker").toggle()
      end, {
        desc = "Toggle quickfix",
      })
      vim.keymap.set("n", "<leader>ql", function()
        require("quicker").toggle({ loclist = true })
      end, {
        desc = "Toggle loclist",
      })
      require("quicker").setup({
        keys = {
          {
            ">",
            function()
              require("quicker").expand({ before = 2, after = 2, add_to_existing = true })
            end,
            desc = "Expand quickfix context",
          },
          {
            "<",
            function()
              require("quicker").collapse()
            end,
            desc = "Collapse quickfix context",
          },
        },
      })
    end,
  },
  { -- folke/flash.nvim: Navigate tools --------------------------------- {{{3
    "folke/flash.nvim",
    keys = {
      -- stylua: ignore start
      { "s",     mode = { "n", "x", "o" }, false },
      -- visual 模式的 S 归 nvim-surround（给选区加环绕符），只禁 x 这一条；
      -- normal/operator 的 S 仍是 Flash Treesitter，本 spec 另有 st 提供同一功能。
      { "S",     mode = "x",               false },
      -- ss 与 r 交由 dirichy/flash-any.nvim 统一接管（支持拉丁变体与小鹤双拼）
      { "r",     mode = "o",               false },
      { "R",     mode = { "o", "x" },      function() require("flash").treesitter_search() end, desc = "Flash Treesitter Search", },
      { "<c-s>", mode = { "c" },           function() require("flash").toggle() end,            desc = "Toggle Flash Search",     },
      { "st",    mode = { "n", "x", "o" }, function() require("flash").treesitter() end,        desc = "Flash Treesitter",        },
      -- stylua: ignore end
      {
        "sj",
        mode = { "n", "x", "o" },
        function()
          require("flash").jump({
            search = { mode = "search", max_length = 0, forward = true, wrap = false, multi_window = false },
            label = { before = true, after = false, style = "overlay" },
            pattern = "^\\s*\\zs[^\\s]\\?",
            jump = { pos = "start" },
            highlight = { matches = false },
          })
        end,
        desc = "Flash: Jump to a line forward",
      },
      {
        "sk",
        mode = { "n", "x", "o" },
        function()
          require("flash").jump({
            search = { mode = "search", max_length = 0, forward = false, wrap = false, multi_window = false },
            label = { before = true, after = false, style = "overlay" },
            pattern = "^\\s*\\zs[^\\s]\\?",
            jump = { pos = "start" },
            highlight = { matches = false },
          })
        end,
        desc = "Flash: Jump to a line backward",
      },
      {
        "<M-h>",
        mode = { "n", "i" },
        function()
          local punc = "，。“”「」、：,."
          require("flash").jump({
            search = { mode = "search", forward = false, wrap = false, multi_window = false, max_length = 0 },
            label = { before = true, after = false, style = "overlay" },
            pattern = ("\\(^\\|%s\\|[%s]\\)\\s*\\zs[^%s]\\+"):format("^\\s", punc, punc),
            highlight = { matches = true },
          })
        end,
        desc = "Flash: Jump to phrases backward",
      },
      {
        "<M-l>",
        mode = { "n", "i" },
        function()
          local pos = vim.api.nvim_win_get_cursor(0)
          local punc = "，。“”「」、：,.;；"
          require("flash").jump({
            search = { mode = "search", forward = true, wrap = true, multi_window = false, max_length = 0 },
            label = { before = true, after = false, style = "overlay" },
            pattern = ("\\%%%dl\\(^\\|%s\\|[%s]\\)\\s*\\zs[^%s]\\+"):format(pos[1], "^\\s", punc, punc),
            highlight = { matches = true },
            action = function(match)
              vim.api.nvim_win_call(match.win, function()
                vim.api.nvim_win_set_cursor(match.win, match.pos)
                -- 当前行超长时，跳转的同时断行
                if match.pos[2] <= 60 then
                  return
                end
                local current_line = vim.api.nvim_get_current_line()
                if vim.fn.strdisplaywidth(current_line) <= 100 then
                  return
                end
                if vim.fn.strdisplaywidth(current_line:sub(1, match.pos[2])) > 60 then
                  local keys = vim.api.nvim_replace_termcodes("i<CR><Esc>", true, false, true)
                  vim.api.nvim_feedkeys(keys, "n", false)
                end
              end)
            end,
          })
        end,
        desc = "Flash: Jump to phrases on current line",
      },
    },
    opts = {
      modes = {
        char = {
          enabled = true,
          keys = { "f", "F", "t", "T", [";"] = "|", "," },
          multi_line = false,
          jump_labels = true,
        },
        search = { enabled = false },
      },
      search = {
        multi_window = true,
        exclude = {
          "notify",
          "cmp_menu",
          "noice",
          "flash_prompt",
          "blink-cmp-menu",
          function(win)
            return not vim.api.nvim_win_get_config(win).focusable
          end,
        },
      },
      jump = { autojump = true },
      label = { style = "inline", exclude = "iahl", uppercase = false },
      remote_op = { restore = false },
    },
    specs = {
      {
        "folke/snacks.nvim",
        opts = {
          picker = {
            win = {
              input = {
                keys = {
                  ["<a-s>"] = { "flash", mode = { "n", "i" } },
                  ["s"] = { "flash" },
                },
              },
            },
            actions = {
              flash = function(picker)
                require("flash").jump({
                  pattern = "^",
                  label = { after = { 0, 0 } },
                  highlight = { matches = false },
                  search = {
                    mode = "search",
                    exclude = {
                      function(win)
                        return vim.bo[vim.api.nvim_win_get_buf(win)].filetype ~= "snacks_picker_list"
                      end,
                    },
                  },
                  action = function(match)
                    local idx = picker.list:row2idx(match.pos[1])
                    picker.list:_move(idx, true, true)
                  end,
                })
              end,
            },
          },
        },
      },
    },
  },
  { -- dirichy/flash-any.nvim: Latin + Shuangpin jump ------------------- {{{3
    "dirichy/flash-any.nvim",
    branch = "main",
    version = false,
    event = "VeryLazy",
    dependencies = {
      "folke/flash.nvim",
      "dirichy/flash-any-pinyin.nvim",
    },
    opts = {
      sources = {
        "latin",
        { name = "pinyin", scheme = "flypy" },
      },
      char = true,
    },
    keys = {
      -- stylua: ignore start
      { "ss", mode = { "n", "x", "o" }, function() require("flash-any").jump() end,   desc = "Flash Any",        },
      { "r",  mode = "o",               function() require("flash-any").remote() end, desc = "Remote Flash Any", },
      -- 确保在 VeryLazy 前按下 f/F/t/T 也能按需加载并接管字符跳转
      { "f",  mode = { "n", "x", "o" } },
      { "F",  mode = { "n", "x", "o" } },
      { "t",  mode = { "n", "x", "o" } },
      { "T",  mode = { "n", "x", "o" } },
      -- stylua: ignore end
    },
  },
  { -- chrisgrieser/nvim-origami: Fold with relentless elegance --------- {{{3
    "chrisgrieser/nvim-origami",
    event = "BufReadPost",
    opts = {
      useLspFoldsWithTreesitterFallback = {
        enabled = true,
        foldmethodIfNeitherIsAvailable = "marker",
      },
      autoFold = { enabled = false, kinds = { "comment", "imports" } },
      foldtext = {
        enabled = true,
        padding = { width = 3 },
        lineCount = {
          template = " ────  %d lines", -- `%d` is replaced with the number of folded lines
          hlgroup = "Comment",
        },
        diagnosticsCount = true, -- uses hlgroups and icons from `vim.diagnostic.config().signs`
        gitsignsCount = true, -- requires `gitsigns.nvim`
      },
      pauseFoldsOnSearch = true,
      foldKeymaps = {
        setup = true,
        closeOnlyOnFirstColumn = true,
      },
    },
  },
  { -- chrisgrieser/nvim-early-retirement ------------------------------- {{{3
    "chrisgrieser/nvim-early-retirement",
    config = true,
    event = "VeryLazy",
  },
  { -- ThePrimeagen/harpoon ------------------------------------------- {{{3
    "ThePrimeagen/harpoon",
    -- <leader>h 被个人的 <leader>h* 组（messages / 通知 / cheatsheet /
    -- stata help，共 6 条）变成了前缀，按下要等满 timeoutlen。个人组是习惯键，
    -- 故把 quick menu 往下推一层；<leader>h 随之降为纯组前缀，弹面板不算卡顿。
    keys = {
      { "<leader>h", false },
      {
        "<leader>hh",
        function()
          local harpoon = require("harpoon")
          harpoon.ui:toggle_quick_menu(harpoon:list())
        end,
        desc = "Harpoon Quick Menu",
      },
    },
  },
  { -- kylechui/nvim-surround: Surround selections, stylishly ----------- {{{3
    "kylechui/nvim-surround",
    version = "*",
    event = "VeryLazy",
    ft = { "markdown", "stata" },
    keys = { "ys", "ds", "cs" },
    config = function()
      local surround = require("nvim-surround")
      local config = require("nvim-surround.config")
      local gen_surround = function(left, right)
        if not left or not right then
          return
        end
        return {
          add = { left, right },
          find = function()
            return config.get_selection({ pattern = vim.pesc(left) .. ".-" .. vim.pesc(right) })
          end,
          delete = "^(" .. vim.pesc(left) .. " ?)().-( ?" .. vim.pesc(right) .. ")()$",
        }
      end

      local filetype_opts = {
        markdown = {
          surrounds = {
            ["w"] = gen_surround("[[", "]]"),
            ["h"] = gen_surround("==", "=="),
          },
        },
        stata = {
          surrounds = {
            ["'"] = gen_surround([[`"]], [["']]),
          },
        },
      }

      surround.setup()
      local group_surround = vim.api.nvim_create_augroup("Surround_buffer", { clear = true })
      for type, opt in pairs(filetype_opts) do
        vim.api.nvim_create_autocmd({ "FileType" }, {
          group = group_surround,
          pattern = { type },
          callback = function()
            surround.buffer_setup(opt)
          end,
        })
      end
    end,
  },
  { -- tpope/vim-repeat: repeat operation ------------------------------- {{{3
    "tpope/vim-repeat",
    keys = {
      { ".", mode = { "n", "v", "x" } },
    },
  },
  { -- tpope/vim-rsi: Readline style insertion -------------------------- {{{3
    "tpope/vim-rsi",
    init = function()
      vim.g.rsi_no_meta = 1
    end,
  },
  { -- liubianshi/icon-picker.nvim -------------------------------------- {{{3
    "liubianshi/icon-picker.nvim",
    enabled = true,
    dev = true,
    cmd = { "IconPickerNormal", "IconPickerYank" },
    keys = {
      {
        "<localleader>i",
        "<cmd>IconPickerInsert history nerd_font_v3 alt_font symbols emoji<cr>",
        desc = " Pick Icon and insert it to the buffer",
        mode = "i",
        silent = true,
        noremap = true,
      },
      {
        "<leader>sI",
        "<cmd>IconPickerYank history nerd_font_v3 alt_font symbols emoji<cr>",
        desc = "Pick Icon and yank it to register",
        mode = "n",
        silent = true,
        noremap = true,
      },
    },
    config = function()
      require("icon-picker").setup({ history_path = vim.env.HOME .. "/.config/diySync/uni_history" })
    end,
  },
  { -- gbprod/yanky.nvim: Improved Yank and Put functionalities --------- {{{3
    "gbprod/yanky.nvim",
    dependencies = {
      "folke/snacks.nvim",
    },
    keys = {
      { "<leader>p", false },
      {
        "<leader>sy",
        function()
          --- @diagnostic disable: undefined-field
          Snacks.picker.yanky({
            sort = function(a, b)
              return a.idx < b.idx
            end,
          })
        end,
        desc = "Open Yank History",
      },
    },
    opts = {
      highlight = { timer = 1000 },
      ring = {
        ignore_registers = { "_" },
      },
      textobj = { enabled = true },
    },
  },
  { -- dhruvasagar/vim-table-mode: Table Mode for instant table creation  {{{3
    "dhruvasagar/vim-table-mode",
    ft = { "markdown", "pandoc", "rmd", "org" },
    lazy = false,
    init = function()
      vim.g.table_mode_map_prefix = "<localleader>t"
      vim.g.table_mode_corner = "|"
    end,
    config = function()
      vim.api.nvim_exec2(
        [[
        function! s:isAtStartOfLine(mapping)
          let text_before_cursor = getline('.')[0 : col('.')-1]
          let mapping_pattern = '\V' . escape(a:mapping, '\')
          let comment_pattern = '\V' . escape(substitute(&l:commentstring, '%s.*$', '', ''), '\')
          return (text_before_cursor =~? '^' . ('\v(' . comment_pattern . '\v)?') . '\s*\v' . mapping_pattern . '\v$')
        endfunction
        inoreabbrev <expr> <bar><bar>
          \ <SID>isAtStartOfLine('\|\|') ?
          \ '<c-o>:TableModeEnable<cr><bar><space><bar><left><left>' : '<bar><bar>'
        inoreabbrev <expr> __
          \ <SID>isAtStartOfLine('__') ?
          \ '<c-o>:silent! TableModeDisable<cr>' : '__'
        ]],
        { output = false }
      )
      require("lbs.keymap").wk_reg({
        { "<localleader>t", group = "Table Mode .." },
      })
    end,
  },
  { -- mg979/vim-visual-multi ------------------------------------------- {{{3
    "mg979/vim-visual-multi",
    init = function()
      vim.g.VM_leader = "\\"

      local has_nvim_hlslens, hlslens = pcall(require, "hlslens")
      if not has_nvim_hlslens then
        return
      end
      local overrideLens = function(render, posList, nearest, idx, relIdx)
        local _ = relIdx
        local lnum, col = unpack(posList[idx])

        local text, chunks
        if nearest then
          text = ("[%d/%d]"):format(idx, #posList)
          chunks = { { " ", "Ignore" }, { text, "VM_Extend" } }
        else
          text = ("[%d]"):format(idx)
          chunks = { { " ", "Ignore" }, { text, "HlSearchLens" } }
        end
        render.setVirt(0, lnum - 1, col - 1, chunks, nearest)
      end
      local lensBak
      local config = require("hlslens.config")
      local gid = vim.api.nvim_create_augroup("VMlens", {})
      vim.api.nvim_create_autocmd("User", {
        pattern = { "visual_multi_start", "visual_multi_exit" },
        group = gid,
        callback = function(ev)
          if ev.match == "visual_multi_start" then
            lensBak = config.override_lens
            config.override_lens = overrideLens
          else
            config.override_lens = lensBak
          end
          hlslens.start()
        end,
      })
    end,
    branch = "master",
    keys = {
      {
        "<C-n>",
        desc = "Find Word",
        mode = { "n", "v", "x" },
      },
      { "<A-j>", "<Plug>(VM-Add-Cursor-Down)", desc = "Add Cursors Down" },
      { "<A-k>", "<Plug>(VM-Add-Cursor-Up)", desc = "Add Cursors Up" },
    },
    config = true,
  },
  { -- monaqa/dial.nvim ------------------------------------------------- {{{3
    "monaqa/dial.nvim",
    opts = function(_, opts)
      local augend = require("dial.augend")
      opts.dials_by_ft.r = "r"
      opts.groups.r = {
        augend.constant.new({
          elements = {
            "TRUE",
            "FALSE",
          },
          word = true,
          cyclic = true,
        }),
      }
      return opts
    end,
  },
  {
    "stevearc/aerial.nvim",
    dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-mini/mini.icons" },
    opts = {
      layout = { default_direction = "prefer_left" },
      highlight_on_hover = true,
      close_on_select = true,
      filter_kind = false,
      manage_folds = false,
      show_guides = true,
      autojump = true,
      nerd_font = "auto",
      nav = { autojump = true, preview = true },
      lsp = { diagnostics_trigger_update = true },
      on_attach = function(bufnr)
        -- Jump forwards/backwards with '{' and '}'
        vim.keymap.set("n", "{", "<cmd>AerialPrev<CR>", { buffer = bufnr })
        vim.keymap.set("n", "}", "<cmd>AerialNext<CR>", { buffer = bufnr })
      end,
    },
    keys = {
      { "<localleader>v", "<cmd>AerialToggle!<CR>", desc = "Toggle Aerial" },
    },
  },
}
