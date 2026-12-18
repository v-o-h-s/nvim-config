-- Visual Studio muscle memory for C# (.cs / .razor buffers only).
--
-- F5 is the real thing: it finds the .csproj above the file, runs `dotnet
-- build`, drops any errors into an Error List (Trouble / quickfix), and if the
-- build is clean launches the built .dll under netcoredbg -- no "Path to dll:"
-- prompt like the stock LazyVim dotnet extra. While a debug session runs, F5
-- is Continue, exactly like VS.
--
-- Keys VS uses that this terminal setup cannot have:
--   Ctrl+Shift+B / Ctrl+Shift+F / Ctrl+Shift+H -> kitty grabs them (window
--     move / scrollback), so build is F6 (the VS "C#" keyboard profile key)
--     and search stays on <leader>/ and <leader>sr.
--   Ctrl+K,Ctrl+D / Ctrl+R,R -> Ctrl+K is window-up and Ctrl+R is redo in
--     nvim; making them chord prefixes would put a delay on both. Format is
--     <leader>cf (and on save), rename is F2.
--
-- Terminals send shifted/ctrl F-keys either as <S-F12> (kitty keyboard
-- protocol, which tmux passes through here) or as F13-F60 (legacy xterm
-- encoding: Shift = +12, Ctrl = +24, Ctrl+Shift = +36, Alt = +48). Every
-- F-key below is bound under both names so it works either way.

local function find_up(buf, pattern)
  local file = vim.api.nvim_buf_get_name(buf)
  local start = file ~= "" and vim.fs.dirname(file) or vim.fn.getcwd()
  return vim.fs.find(function(name)
    return name:match(pattern) ~= nil
  end, { path = start, upward = true, limit = 1 })[1]
end

local function find_csproj(buf)
  return find_up(buf, "%.csproj$")
end

local function find_solution(buf)
  return find_up(buf, "%.slnx?$") or find_csproj(buf)
end

-- `File.cs(12,5): error CS1002: ; expected [/x/App.csproj]` -> quickfix item.
-- MSBuild prints each diagnostic twice (once live, once in the summary).
local function parse_build_output(lines)
  local items, seen = {}, {}
  for _, line in ipairs(lines) do
    local file, lnum, col, kind, code, msg =
      line:match("^%s*(.-)%((%d+),(%d+)%): (%a+) (%w+): (.-)%s*%[[^%]]*%]%s*$")
    if file and (kind == "error" or kind == "warning") then
      local key = table.concat({ file, lnum, col, code }, ":")
      if not seen[key] then
        seen[key] = true
        items[#items + 1] = {
          filename = file,
          lnum = tonumber(lnum),
          col = tonumber(col),
          type = kind == "error" and "E" or "W",
          text = code .. ": " .. msg,
        }
      end
    end
  end
  return items
end

local function open_error_list()
  if not pcall(vim.cmd, "Trouble qflist open") then
    vim.cmd("copen")
  end
end

local building = false

local function build(target, on_success)
  if not target then
    return vim.notify("No .csproj / .sln above this file", vim.log.levels.WARN, { title = "Build" })
  end
  if building then
    return vim.notify("A build is already running", vim.log.levels.WARN, { title = "Build" })
  end
  building = true
  vim.cmd("silent! wall") -- VS saves everything before it builds
  local name = vim.fn.fnamemodify(target, ":t")
  vim.notify("Building " .. name .. " …", vim.log.levels.INFO, { title = "Build", id = "vs_build" })

  vim.system(
    { "dotnet", "build", target, "--nologo", "-clp:NoSummary" },
    { text = true, env = { DOTNET_CLI_UI_LANGUAGE = "en" } },
    function(res)
      vim.schedule(function()
        building = false
        local items = parse_build_output(vim.split((res.stdout or "") .. "\n" .. (res.stderr or ""), "\n"))
        local errors, warnings = 0, 0
        for _, it in ipairs(items) do
          if it.type == "E" then errors = errors + 1 else warnings = warnings + 1 end
        end
        vim.fn.setqflist({}, " ", { title = "Error List — " .. name, items = items })

        if res.code == 0 then
          local msg = "Build succeeded" .. (warnings > 0 and (" — " .. warnings .. " warning(s)") or "")
          vim.notify(msg, vim.log.levels.INFO, { title = "Build", id = "vs_build" })
          if on_success then on_success() end
        else
          local msg = ("Build failed — %d error(s), %d warning(s)"):format(errors, warnings)
          if #items == 0 then
            -- Not a compiler error (restore failure, missing SDK…): show the tail.
            local out = vim.split(vim.trim((res.stdout or "") .. (res.stderr or "")), "\n")
            msg = msg .. "\n" .. table.concat(vim.list_slice(out, math.max(1, #out - 8)), "\n")
          end
          vim.notify(msg, vim.log.levels.ERROR, { title = "Build", id = "vs_build" })
          if #items > 0 then open_error_list() end
        end
      end)
    end
  )
end

-- bin/Debug/<tfm>/<AssemblyName>.dll, newest wins (several TFMs / RIDs).
local function find_dll(csproj)
  local dir = vim.fs.dirname(csproj)
  local name = vim.fn.fnamemodify(csproj, ":t:r")
  local ok, lines = pcall(vim.fn.readfile, csproj)
  if ok then
    name = table.concat(lines, "\n"):match("<AssemblyName>%s*(.-)%s*</AssemblyName>") or name
  end
  local dlls = vim.fn.glob(dir .. "/bin/Debug/**/" .. name .. ".dll", false, true)
  table.sort(dlls, function(a, b)
    return vim.fn.getftime(a) > vim.fn.getftime(b)
  end)
  return dlls[1]
end

local function debug_start_or_continue()
  local dap = require("dap")
  if dap.session() then
    return dap.continue()
  end
  local csproj = find_csproj(0)
  if not csproj then
    return dap.continue() -- fall back to the configuration picker
  end
  build(csproj, function()
    local dll = find_dll(csproj)
    if not dll then
      return vim.notify("Built, but no .dll found under bin/Debug", vim.log.levels.ERROR, { title = "Debug" })
    end
    dap.run({
      type = "netcoredbg",
      name = "Debug " .. vim.fn.fnamemodify(dll, ":t"),
      request = "launch",
      program = dll,
      cwd = vim.fs.dirname(csproj),
      env = { ASPNETCORE_ENVIRONMENT = "Development", DOTNET_ENVIRONMENT = "Development" },
    })
  end)
end

local function run_without_debugging()
  local csproj = find_csproj(0)
  if not csproj then
    return vim.notify("No .csproj above this file", vim.log.levels.WARN, { title = "Run" })
  end
  vim.cmd("silent! wall")
  -- Keep the window after the program exits, like VS's "Press any key".
  Snacks.terminal("dotnet run --project " .. vim.fn.shellescape(csproj), { auto_close = false })
end

-- Ctrl+. goes through your own <leader>ca so the "+ rename after extract"
-- wrapper from code-action-rename.lua still applies.
local function quick_actions()
  local keys = vim.keycode("<leader>ca")
  if vim.fn.mode() == "i" then
    vim.cmd("stopinsert")
    vim.schedule(function() vim.api.nvim_feedkeys(keys, "m", false) end)
  else
    vim.api.nvim_feedkeys(keys, "m", false)
  end
end

local function diag(count)
  return function()
    vim.diagnostic.jump({ count = count, float = true })
  end
end

-- { modes, { key names… }, action, description }
local function keymaps()
  local dap = function(fn, ...)
    local args = { ... }
    return function() require("dap")[fn](unpack(args)) end
  end
  return {
    -- navigation
    { "n", { "<F12>" }, function() Snacks.picker.lsp_definitions() end, "Go to Definition" },
    { "n", { "<M-F12>", "<F60>" }, "<Cmd>Lspsaga peek_definition<CR>", "Peek Definition" },
    { "n", { "<C-F12>", "<F36>" }, function() Snacks.picker.lsp_implementations() end, "Go to Implementation" },
    { "n", { "<S-F12>", "<F24>" }, "<Cmd>Lspsaga finder<CR>", "Find All References" },
    { "n", { "<C-t>" }, function() Snacks.picker.lsp_workspace_symbols() end, "Go to All (symbols)" },
    { "n", { "<C-,>" }, function() Snacks.picker.smart() end, "Go to File" },
    { "n", { "<C-->" }, "<C-o>", "Navigate Backward" },
    { "n", { "<C-S-->" }, "<C-i>", "Navigate Forward" },
    -- editing
    { { "n", "x", "i" }, { "<C-.>", "<M-CR>" }, quick_actions, "Quick Actions (Ctrl+.)" },
    { "n", { "<F2>" }, "<Cmd>Lspsaga rename<CR>", "Rename" },
    { "i", { "<C-S-Space>" }, vim.lsp.buf.signature_help, "Parameter Info" },
    -- error list
    { "n", { "<F8>" }, diag(1), "Next Error" },
    { "n", { "<S-F8>", "<F20>" }, diag(-1), "Previous Error" },
    -- build / run
    { "n", { "<F6>" }, function() build(find_solution(0)) end, "Build Solution" },
    { "n", { "<S-F6>", "<F18>" }, function() build(find_csproj(0)) end, "Build Project" },
    { "n", { "<C-F5>", "<F29>" }, run_without_debugging, "Start Without Debugging" },
    -- debugger
    { "n", { "<F5>" }, debug_start_or_continue, "Start Debugging / Continue" },
    { "n", { "<S-F5>", "<F17>" }, dap("terminate"), "Stop Debugging" },
    { "n", { "<C-S-F5>", "<F41>" }, dap("restart"), "Restart Debugging" },
    { "n", { "<F9>" }, dap("toggle_breakpoint"), "Toggle Breakpoint" },
    { "n", { "<C-F9>", "<F33>" }, function()
      require("dap").set_breakpoint(vim.fn.input("Breakpoint condition: "))
    end, "Conditional Breakpoint" },
    { { "n", "x" }, { "<S-F9>", "<F21>" }, function() require("dapui").eval() end, "QuickWatch" },
    { "n", { "<F10>" }, dap("step_over"), "Step Over" },
    { "n", { "<C-F10>", "<F34>" }, dap("run_to_cursor"), "Run To Cursor" },
    { "n", { "<F11>" }, dap("step_into"), "Step Into" },
    { "n", { "<S-F11>", "<F23>" }, dap("step_out"), "Step Out" },
  }
end

return {
  {
    "LazyVim/LazyVim",
    init = function()
      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("visual_studio_keys", { clear = true }),
        pattern = { "cs", "razor" },
        callback = function(ev)
          for _, m in ipairs(keymaps()) do
            for _, lhs in ipairs(m[2]) do
              vim.keymap.set(m[1], lhs, m[3], { buffer = ev.buf, desc = "VS: " .. m[4] })
            end
          end
        end,
      })
    end,
  },

  -- IntelliSense feel: Tab commits the highlighted item like VS does (falls
  -- through to snippet-jump, then a real Tab), and 2-letter snippets such as
  -- `cw`, `if`, `do` show up without Ctrl+Space even though everything else
  -- still waits for 3 characters (see blink.lua for why).
  {
    "saghen/blink.cmp",
    opts = {
      keymap = {
        ["<Tab>"] = { "accept", "snippet_forward", "fallback" },
      },
      sources = {
        providers = {
          snippets = { min_keyword_length = 2 },
        },
      },
    },
  },
}
