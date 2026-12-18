-- OpenAI Codex CLI in a right-hand split, laid out like claudecode.lua.
-- Community plugin (not maintained by OpenAI); needs Nvim 0.12+ and `codex` on PATH.
return {
  {
    "nwiizo/codex.nvim",
    config = function()
      require("codex").setup({
        backend = "terminal", -- Codex owns its own approval/conversation UI
        cwd = "root", -- start from the nearest .git root of the active file
        focus_after_send = false, -- keep the cursor in the editor after sending
        terminal = {
          layout = "split",
          split_side = "right",
          split_width_percentage = 0.35,
          auto_insert = true,
          -- Same escape hatch as the Claude terminal. Esc is deliberately NOT
          -- mapped: Codex uses it to cancel UI states and interrupt turns.
          normal_mode_keys = { "<C-s>" },
          window_navigation = {
            left = "<M-h>",
            down = "<M-j>",
            up = "<M-k>",
            right = "<M-l>",
          },
        },
      })

      -- Scrollback ergonomics, mirroring the Claude terminal: a big history and
      -- one keypress (<PageUp>) that leaves terminal mode AND pages up, so you
      -- don't have to know the modal dance. Press i to chat again.
      vim.api.nvim_create_autocmd("User", {
        pattern = "CodexStarted",
        callback = function(ev)
          local buf = ev.data and ev.data.bufnr
          if not buf or not vim.api.nvim_buf_is_valid(buf) then
            return
          end
          vim.bo[buf].scrollback = 100000
          vim.keymap.set(
            "t",
            "<PageUp>",
            "<C-\\><C-n><C-b>",
            { buffer = buf, silent = true, desc = "Codex: scroll up" }
          )
        end,
      })
    end,
    cmd = {
      "Codex",
      "CodexOpen",
      "CodexClose",
      "CodexFocus",
      "CodexStop",
      "CodexResume",
      "CodexContinue",
      "CodexFork",
      "CodexReview",
      "CodexImage",
      "CodexPrompt",
      "CodexSend",
      "CodexSendVisual",
      "CodexAddVisual",
      "CodexAdd",
      "CodexTreeAdd",
      "CodexSendText",
      "CodexDiff",
      "CodexInterrupt",
      "CodexStatus",
      "CodexHealth",
    },
    keys = {
      { "<leader>i", nil, desc = "Codex" },
      -- session
      { "<leader>ic", "<cmd>Codex<cr>", desc = "Codex: toggle" },
      { "<leader>if", "<cmd>CodexFocus<cr>", desc = "Codex: focus / hide" },
      { "<leader>ir", "<cmd>CodexResume<cr>", desc = "Codex: resume (pick session)" },
      { "<leader>iC", "<cmd>CodexContinue<cr>", desc = "Codex: continue last session" },
      { "<leader>ik", "<cmd>CodexFork<cr>", desc = "Codex: fork session" },
      { "<leader>iq", "<cmd>CodexStop<cr>", desc = "Codex: stop process" },
      -- context
      { "<leader>ib", "<cmd>CodexAdd<cr>", desc = "Codex: add current buffer" },
      { "<leader>ie", "<cmd>CodexTreeAdd<cr>", desc = "Codex: add explorer paths" },
      { "<leader>ip", "<cmd>CodexPrompt<cr>", desc = "Codex: prompt" },
      { "<leader>is", ":<C-u>CodexSendVisual<cr>", mode = "v", desc = "Codex: send selection" },
      { "<leader>ia", ":<C-u>CodexAddVisual<cr>", mode = "v", desc = "Codex: add selection (no submit)" },
      -- work
      { "<leader>iv", "<cmd>CodexReview<cr>", desc = "Codex: review changes" },
      { "<leader>id", "<cmd>CodexDiff<cr>", desc = "Codex: show latest diff" },
      { "<leader>ii", "<cmd>CodexInterrupt<cr>", desc = "Codex: interrupt turn" },
      { "<leader>iu", "<cmd>CodexStatus<cr>", desc = "Codex: status" },
      { "<leader>ih", "<cmd>CodexHealth<cr>", desc = "Codex: checkhealth" },
    },
  },
}
