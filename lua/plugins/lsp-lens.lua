return {
  {
    "VidocqH/lsp-lens.nvim",
    event = "LspAttach",
    opts = {
      enable = true,
      include_declaration = false,
      sections = {
        definition = false,
        references = true,
        implements = true,
        git_authors = false,
      },
    },
    config = function(_, opts)
      require("lsp-lens").setup(opts)

      -- The plugin recomputes on every LspAttach/TextChanged/BufEnter with
      -- no debounce, so right as you finish an edit it can fire before the
      -- LSP has reparsed and briefly show 0/blank counts. Swap its autocmd
      -- for a debounced one (per-buffer) so it waits for typing to settle.
      local lens = require("lsp-lens.lens-util")
      local augroup = vim.api.nvim_create_augroup("lsp_lens", { clear = true })
      local timers = {}
      vim.api.nvim_create_autocmd({ "LspAttach", "TextChanged", "BufEnter", "InsertLeave" }, {
        group = augroup,
        callback = function(args)
          local buf = args.buf
          if timers[buf] then
            timers[buf]:stop()
          end
          local function arm(delay)
            timers[buf] = vim.defer_fn(function()
              timers[buf] = nil
              -- A refresh is ~2 LSP requests per symbol in the file (~90 on a
              -- mid-sized component). Those queue on the same tsserver blink
              -- asks for completions, so firing one while you are typing pushes
              -- the completion popup seconds late. Wait until you are out of
              -- insert mode and settled.
              if vim.api.nvim_get_mode().mode:find("^i") then
                arm(1500)
                return
              end
              lens.procedure(args)
            end, delay)
          end
          arm(1500)
        end,
      })
    end,
  },
}
