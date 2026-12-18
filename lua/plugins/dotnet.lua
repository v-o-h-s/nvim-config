-- C# / .NET: Roslyn (the same language server as Visual Studio / C# Dev Kit)
-- via seblyng/roslyn.nvim, replacing OmniSharp from the LazyVim dotnet extra.
--
-- The dotnet extra is still imported (treesitter, csharpier, netcoredbg, neotest
-- adapter); only its LSP side is switched off here.
return {
  -- Turn off the old C# servers. csharp_ls is installed in Mason, so without
  -- this mason-lspconfig auto-enables it alongside whatever else is running.
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        omnisharp = { enabled = false },
        csharp_ls = { enabled = false },
        -- nvim-lspconfig's own config for the same Mason package; roslyn.nvim
        -- starts it instead, so leaving this on runs Roslyn twice.
        roslyn_ls = { enabled = false },
      },
    },
  },
  { "Hoffs/omnisharp-extended-lsp.nvim", enabled = false },

  {
    "mason-org/mason.nvim",
    opts = { ensure_installed = { "roslyn-language-server" } },
  },

  {
    "seblyng/roslyn.nvim",
    ft = { "cs", "razor" },
    opts = {
      -- Pick the solution next to the file automatically; :Roslyn target to switch.
      broad_search = true,
      lock_target = true,
    },
    config = function(_, opts)
      vim.lsp.config("roslyn", {
        settings = {
          ["csharp|completion"] = {
            -- The Visual Studio experience: types from namespaces you have not
            -- imported yet, `using` added on accept.
            dotnet_show_completion_items_from_unimported_namespaces = true,
            dotnet_show_name_completion_suggestions = true,
            dotnet_provide_regex_completions = true,
          },
          ["csharp|background_analysis"] = {
            -- Whole-solution analysis is the expensive part on a slow CPU;
            -- open files only is what keeps it responsive.
            dotnet_analyzer_diagnostics_scope = "openFiles",
            dotnet_compiler_diagnostics_scope = "openFiles",
          },
          ["csharp|inlay_hints"] = {
            csharp_enable_inlay_hints_for_implicit_object_creation = true,
            csharp_enable_inlay_hints_for_implicit_variable_types = true,
            csharp_enable_inlay_hints_for_lambda_parameter_types = true,
            csharp_enable_inlay_hints_for_types = true,
            dotnet_enable_inlay_hints_for_parameters = true,
            dotnet_suppress_inlay_hints_for_parameters_that_match_argument_name = true,
            dotnet_suppress_inlay_hints_for_parameters_that_match_method_intent = true,
          },
          ["csharp|code_lens"] = {
            dotnet_enable_references_code_lens = false, -- lsp-lens already shows reference counts
          },
          ["csharp|symbol_search"] = {
            dotnet_search_reference_assemblies = true,
          },
        },
      })
      require("roslyn").setup(opts)
    end,
  },

  -- Parameter-info popup while typing arguments (Visual Studio's signature help).
  {
    "saghen/blink.cmp",
    opts = {
      signature = { enabled = true },
    },
  },

  -- build / run / restore in a terminal split (tests: <leader>t*, debug: <leader>d*)
  {
    "folke/snacks.nvim",
    keys = {
      { "<leader>Nb", function() Snacks.terminal("dotnet build") end, desc = "dotnet build" },
      { "<leader>Nr", function() Snacks.terminal("dotnet run") end, desc = "dotnet run" },
      { "<leader>Nw", function() Snacks.terminal("dotnet watch") end, desc = "dotnet watch" },
      { "<leader>NR", function() Snacks.terminal("dotnet restore") end, desc = "dotnet restore" },
      { "<leader>Nt", function() Snacks.terminal("dotnet test") end, desc = "dotnet test (all)" },
      { "<leader>NT", "<cmd>Roslyn target<cr>", desc = "Pick solution (Roslyn)" },
      { "<leader>Nx", "<cmd>lsp restart roslyn<cr>", desc = "Restart Roslyn" },
    },
  },
  { "folke/which-key.nvim", opts = { spec = { { "<leader>N", group = ".NET" } } } },
}
