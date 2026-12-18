-- "sharp": grey UI + coloured code (colors/sharp.lua), square borders.
-- The previous rose-pine glass setup is in theme-glass.lua.bak.
local c = {
  bg = "#141414", bg1 = "#1b1b1b", bg3 = "#2d2d2d", line = "#333333",
  fg0 = "#f2f2f2", fg = "#cfcfcf", fg1 = "#a6a6a6", fg2 = "#7a7a7a", fg3 = "#555555",
}

local lualine_theme = {
  normal = { a = { fg = c.bg, bg = "#cfcfcf", gui = "bold" }, b = { fg = c.fg, bg = c.bg3 }, c = { fg = c.fg2, bg = c.bg1 } },
  insert = { a = { fg = c.bg, bg = "#98c379", gui = "bold" } },
  visual = { a = { fg = c.bg, bg = "#c3a6e6", gui = "bold" } },
  replace = { a = { fg = c.bg, bg = "#e06c75", gui = "bold" } },
  command = { a = { fg = c.bg, bg = "#f0a875", gui = "bold" } },
  inactive = { a = { fg = c.fg3, bg = c.bg1 }, b = { fg = c.fg3, bg = c.bg1 }, c = { fg = c.fg3, bg = c.bg1 } },
}

return {
  { "LazyVim/LazyVim", opts = { colorscheme = "sharp" } },

  -- square status line, no powerline arrows
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      opts.options = opts.options or {}
      opts.options.theme = lualine_theme
      opts.options.section_separators = { left = "", right = "" }
      opts.options.component_separators = { left = "│", right = "│" }
    end,
  },

  -- square borders for the floats that don't follow 'winborder'
  {
    "folke/noice.nvim",
    opts = {
      views = {
        cmdline_popup = { border = { style = "single" } },
        popupmenu = { border = { style = "single" } },
        confirm = { border = { style = "single" } },
        mini = { win_options = { winblend = 0 } },
      },
      presets = { lsp_doc_border = true },
    },
  },
  { "folke/which-key.nvim", opts = { win = { border = "single" } } },
  {
    "saghen/blink.cmp",
    opts = {
      completion = {
        menu = { border = "single" },
        documentation = { window = { border = "single" } },
      },
      signature = { window = { border = "single" } },
    },
  },
}
