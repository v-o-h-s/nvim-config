-- "viewed 3/12" for the review open in this tab, or "" when there is none.
local function octo_progress()
  local reviews = package.loaded["octo.reviews"]
  local review = reviews and reviews.get_current_review()
  local files = review and review.layout and review.layout.files
  if not files or #files == 0 then
    return ""
  end
  local viewed = 0
  for _, f in ipairs(files) do
    if f.viewed_state == "VIEWED" then
      viewed = viewed + 1
    end
  end
  local left = #files - viewed
  return string.format("󰈈 viewed %d/%d%s", viewed, #files, left == 0 and " ✓ done" or (" · " .. left .. " left"))
end

-- Toggle "viewed" on the file currently shown in the review diff.
-- Octo's built-in toggle uses the file-panel cursor (wrong file / crash when panel hidden).
local function octo_toggle_viewed()
  local ok, reviews = pcall(require, "octo.reviews")
  local layout = ok and reviews.get_current_layout()
  if not layout then
    vim.notify("No Octo review running. Run :Octo review start first.", vim.log.levels.WARN)
    return
  end
  local file = layout:get_current_file()
  if layout.file_panel:is_focused() then
    file = layout.file_panel:get_file_at_cursor() or file
  end
  if not file then
    vim.notify("No file selected in review", vim.log.levels.WARN)
    return
  end
  local was = file.viewed_state
  file:toggle_viewed()
  -- toggle_viewed is async; report once GitHub has answered
  vim.defer_fn(function()
    local p = octo_progress()
    vim.notify((was == "VIEWED" and "Unviewed: " or "Viewed: ") .. file.path .. (p ~= "" and ("\n" .. p) or ""))
  end, 1200)
end

-- One-key submit, no summary popup. Octo's Review:submit reads the summary
-- from the *current* buffer, so run it from an empty scratch float.
local function octo_submit(event)
  local reviews = require("octo.reviews")
  local review = reviews.get_current_review()
  if not review or review.id == -1 then
    vim.notify("No review in progress. Space P R to resume.", vim.log.levels.WARN)
    return
  end
  -- GitHub rejects an empty COMMENT / REQUEST_CHANGES review ("You need to
  -- leave a comment indicating the requested changes"): need a saved comment.
  if event ~= "APPROVE" then
    local pending = review.file_comments or 0
    for _, thread in pairs(review.threads or {}) do
      for _, c in ipairs(thread.comments and thread.comments.nodes or {}) do
        if c.pullRequestReview and c.pullRequestReview.state == "PENDING" and vim.trim(c.body or "") ~= "" then
          pending = pending + 1
        end
      end
    end
    if pending == 0 then
      vim.notify(
        "No saved comments in this review.\nAfter Space P a, type the comment and :w to save it,\nor use Space P S to submit with a summary.",
        vim.log.levels.WARN
      )
      return
    end
  end
  local buf = vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor", width = 30, height = 1, row = 1, col = 1, style = "minimal", border = "rounded",
  })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
  review:submit(event)
  vim.notify("Submitting review (" .. event .. ")...")
  vim.defer_fn(function()
    pcall(vim.api.nvim_win_close, win, true)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end, 5000)
end

-- GitHub only accepts review comments on lines inside a diff hunk (changed
-- lines + ~3 context). If the selection sticks out of a hunk, trim it to the
-- part inside; if nothing is inside, say which lines are commentable.
local function clamp_to_hunk(review)
  local utils = require("octo.utils")
  local split = utils.get_split_and_path(vim.api.nvim_get_current_buf())
  local file = review.layout and review.layout:get_current_file()
  local ranges = file and (split == "RIGHT" and file.right_comment_ranges or split == "LEFT" and file.left_comment_ranges)
  if not ranges or #ranges == 0 then
    return true -- not in a diff buffer; let octo report it
  end
  local mode = vim.fn.mode()
  local visual = mode == "v" or mode == "V" or mode == "\22"
  local l1, l2 = vim.fn.line("."), vim.fn.line(".")
  if visual then
    l1, l2 = math.min(vim.fn.line("v"), l2), math.max(vim.fn.line("v"), l2)
  end
  local best, best_len
  for _, r in ipairs(ranges) do
    if r[1] <= l1 and r[2] >= l2 then
      return true -- already fully inside a hunk
    end
    local s, e = math.max(r[1], l1), math.min(r[2], l2)
    if e >= s and (not best_len or e - s > best_len) then
      best, best_len = { s, e }, e - s
    end
  end
  if not best then
    local list = {}
    for _, r in ipairs(ranges) do
      list[#list + 1] = r[1] .. "-" .. r[2]
    end
    vim.notify("GitHub only allows comments inside changed hunks.\nCommentable lines here: " .. table.concat(list, ", "), vim.log.levels.WARN)
    return false
  end
  -- reselect only the overlapping lines
  vim.cmd("normal! \27")
  vim.api.nvim_win_set_cursor(0, { best[1], 0 })
  vim.cmd("normal! V")
  vim.api.nvim_win_set_cursor(0, { best[2], 0 })
  vim.notify(string.format("Selection trimmed to lines %d-%d (GitHub only allows comments inside the diff hunk)", best[1], best[2]))
  return true
end

local function octo_comment(suggestion)
  local reviews = require("octo.reviews")
  local review = reviews.get_current_review()
  if not review then
    vim.notify("No review open here. Open the repo, then Space P R (resume) or Space P s (start).", vim.log.levels.WARN)
    return
  end
  if not clamp_to_hunk(review) then
    return
  end
  reviews.add_review_comment(suggestion)
end

-- Comment on the whole file shown in the review (GitHub "file comment").
-- Octo has no command for it, so add the thread to the pending review directly.
local function octo_file_comment()
  local reviews = require("octo.reviews")
  local review = reviews.get_current_review()
  if not review or review.id == -1 then
    vim.notify("No review in progress. Space P s to start one.", vim.log.levels.WARN)
    return
  end
  local file = review.layout and review.layout:get_current_file()
  if review.layout and review.layout.file_panel:is_focused() then
    file = review.layout.file_panel:get_file_at_cursor() or file
  end
  if not file then
    vim.notify("No file selected in review", vim.log.levels.WARN)
    return
  end
  vim.ui.input({ prompt = "Comment on " .. file.path .. ": " }, function(body)
    if not body or vim.trim(body) == "" then
      return
    end
    local query = "mutation($id:ID!,$path:String!,$body:String!){addPullRequestReviewThread(input:"
      .. "{pullRequestReviewId:$id,path:$path,body:$body,subjectType:FILE}){thread{id}}}"
    vim.system({ "gh", "api", "graphql", "-f", "query=" .. query, "-f", "id=" .. review.id,
      "-f", "path=" .. file.path, "-f", "body=" .. body }, { text = true }, vim.schedule_wrap(function(r)
      if r.code ~= 0 then
        vim.notify("File comment failed:\n" .. (r.stderr or ""), vim.log.levels.ERROR)
        return
      end
      review.file_comments = (review.file_comments or 0) + 1
      vim.notify("File comment added to review: " .. file.path .. "\nSubmit with Space P C")
    end))
  end)
end

-- PR/issue bodies often carry HTML (<details>, <summary>, <ul>, <li>, <b>,
-- <code>, <br>...), which octo shows as raw tags. Hide the known tags and
-- style what they wrap: <summary> becomes a bold "▸ Title —", <li> a "• ",
-- <b>/<code>/<i>/<a> get the markdown bold/code/italic/link highlights.
-- Unknown tags (e.g. List<int>) and anything in backticks or fences stay as-is.
local html_ns = vim.api.nvim_create_namespace("octo_html")
local HTML_HL = {
  b = "@markup.strong", strong = "@markup.strong",
  i = "@markup.italic", em = "@markup.italic",
  code = "@markup.raw.markdown_inline", kbd = "@markup.raw.markdown_inline", tt = "@markup.raw.markdown_inline",
  a = "@markup.link.label", u = "Underlined", ins = "Underlined",
  s = "@markup.strikethrough", del = "@markup.strikethrough", strike = "@markup.strikethrough",
  summary = "Title",
  h1 = "@markup.heading", h2 = "@markup.heading", h3 = "@markup.heading",
  h4 = "@markup.heading", h5 = "@markup.heading", h6 = "@markup.heading",
}
local HTML_HIDE = {
  details = true, ul = true, ol = true, li = true, p = true, div = true, span = true,
  br = true, hr = true, sub = true, sup = true, blockquote = true, img = true, pre = true,
}
-- inline text shown in place of a tag: [name] = open, ["/name"] = close
local HTML_VIRT = {
  summary = { "▸ ", "Title" },
  ["/summary"] = { " — ", "Comment" },
  li = { "  • ", "@markup.list" },
  br = { " ", "Normal" },
  hr = { "────────", "Comment" },
  img = { "[image]", "Comment" },
}

local function render_html(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, html_ns, 0, -1)
  local function mark(row, col, opts)
    opts.priority = opts.priority or 200
    pcall(vim.api.nvim_buf_set_extmark, buf, html_ns, row, col, opts)
  end
  local open = {} -- stack of { name, row, col } for highlighted tags
  local in_fence = false
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local row = i - 1
    if line:match("^%s*```") or line:match("^%s*~~~") then
      in_fence = not in_fence
    elseif not in_fence then
      -- `inline code` spans: tags inside them are text, not HTML
      local ticks = {}
      for a, b in line:gmatch("()`[^`]*`()") do
        ticks[#ticks + 1] = { a, b }
      end
      local function in_ticks(pos)
        for _, t in ipairs(ticks) do
          if pos > t[1] and pos < t[2] then
            return true
          end
        end
        return false
      end
      for a, b in line:gmatch("()<!%-%-.-%-%->()") do
        if not in_ticks(a) then
          mark(row, a - 1, { end_col = b - 1, conceal = "" })
        end
      end
      local spaced = false
      for s, close, name, e in line:gmatch("()<(/?)(%a%w*)[^<>]*>()") do
        name = name:lower()
        if (HTML_HL[name] or HTML_HIDE[name]) and not in_ticks(s) then
          local opts = { end_col = e - 1, conceal = "" }
          local virt = HTML_VIRT[close .. name]
          if virt then
            opts.virt_text = { virt }
            opts.virt_text_pos = "inline"
          end
          mark(row, s - 1, opts)
          -- a new <details>/<summary> block at line start: blank line above
          if close == "" and (name == "details" or name == "summary") and not spaced
            and row > 0 and line:sub(1, s - 1):match("^%s*$") then
            mark(row, 0, { virt_lines = { { { "" } } }, virt_lines_above = true })
            spaced = true
          end
          if HTML_HL[name] then
            if close == "" then
              open[#open + 1] = { name = name, row = row, col = e - 1 }
            else
              for k = #open, 1, -1 do
                if open[k].name == name then
                  local o = table.remove(open, k)
                  mark(o.row, o.col, { end_row = row, end_col = s - 1, hl_group = HTML_HL[name] })
                  break
                end
              end
            end
          end
        end
      end
    end
  end
end

-- Octo writes into the current buffer; from the read-only dashboard that
-- fails with E21 ("Failed action: ..."). Swap it for an empty buffer first.
local function octo_cmd(cmd)
  return function()
    if not vim.bo.modifiable and vim.bo.filetype ~= "octo" and not vim.bo.filetype:match("^Octo") then
      vim.cmd("enew")
    end
    vim.cmd(cmd)
  end
end

return {
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      opts.sections = opts.sections or {}
      opts.sections.lualine_x = opts.sections.lualine_x or {}
      table.insert(opts.sections.lualine_x, 1, {
        octo_progress,
        cond = function() return octo_progress() ~= "" end,
        color = { fg = "#f6c177", gui = "bold" },
      })
    end,
  },
  {
  "pwntester/octo.nvim",
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-telescope/telescope.nvim",
    "sindrets/diffview.nvim",
  },
  cmd = { "Octo", "OctoViewed" },
  event = "VeryLazy",
  config = function()
    require("octo").setup({
      enable_git_status = true,
      default_to_clipboard = true,
      picker = "telescope",
      use_local_fs = true,
      -- default 5000ms: on a slow/lossy hotspot `gh auth status` alone takes
      -- longer, and every Octo action dies with "Failed action: ..."
      timeout = 30000,
    })
    vim.api.nvim_create_user_command("OctoViewed", octo_toggle_viewed, { desc = "Octo: toggle file viewed" })
    -- readable PR/issue bodies: wrap prose, conceal HTML tags
    local read_group = vim.api.nvim_create_augroup("octo_readable", { clear = true })
    vim.api.nvim_create_autocmd("FileType", {
      group = read_group,
      pattern = "octo",
      callback = function(ev)
        vim.api.nvim_create_autocmd({ "BufEnter", "TextChanged", "InsertLeave" }, {
          group = read_group,
          buffer = ev.buf,
          callback = function()
            vim.schedule(function() render_html(ev.buf) end)
          end,
        })
        vim.schedule(function()
          render_html(ev.buf)
          for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
            vim.wo[win].wrap = true
            vim.wo[win].linebreak = true
            vim.wo[win].breakindent = true
            vim.wo[win].conceallevel = 2
            vim.wo[win].concealcursor = "nc"
          end
        end)
      end,
    })
    -- octo renders the body async after FileType; re-run once content lands
    vim.api.nvim_create_autocmd("User", {
      group = read_group,
      pattern = "OctoBufferLoaded",
      callback = function()
        local buf = vim.api.nvim_get_current_buf()
        vim.schedule(function() render_html(buf) end)
      end,
    })
    -- octo:// buffers are virtual; swap files left by a crash make every
    -- later render die with E325 ATTENTION in nvim_buf_set_lines.
    -- Octo also makes a placeholder buffer named "octo/null" (no octo://
    -- prefix), which got a real swap file and an E325 prompt in every
    -- other nvim that opened a PR.
    local function is_octo(name)
      return name:match("^octo://") or name:match("octo/null$")
    end
    -- SwapExists doesn't fire when nvim_buf_set_name renames a buffer, so
    -- the E325 prompt can't be answered from an autocmd: make octo's
    -- placeholder buffer swapless before it gets its name (copy of
    -- octo.reviews.file-entry._get_null_buffer + swapfile = false).
    local file_entry = require("octo.reviews.file-entry")
    file_entry._get_null_buffer = function()
      local msg = "Loading ..."
      local bn = file_entry._null_buffer[msg]
      if bn and vim.api.nvim_buf_is_valid(bn) then
        return bn
      end
      local nbn = vim.api.nvim_create_buf(false, false)
      vim.bo[nbn].swapfile = false
      vim.api.nvim_buf_set_lines(nbn, 0, -1, false, { msg })
      local bufname = require("octo.utils").path_join({ "octo", "null" })
      vim.bo[nbn].modified = false
      vim.bo[nbn].modifiable = false
      if not pcall(vim.api.nvim_buf_set_name, nbn, bufname) then
        require("octo.utils").wipe_named_buffer(bufname)
        vim.api.nvim_buf_set_name(nbn, bufname)
      end
      file_entry._null_buffer[msg] = nbn
      return nbn
    end
    local group = vim.api.nvim_create_augroup("octo_noswap", { clear = true })
    vim.api.nvim_create_autocmd("SwapExists", {
      group = group,
      callback = function(ev)
        if is_octo(ev.match) then
          vim.v.swapchoice = "e" -- edit anyway, no prompt
        end
      end,
    })
    vim.api.nvim_create_autocmd({ "BufNew", "BufFilePost", "BufEnter" }, {
      group = group,
      callback = function(ev)
        if not is_octo(vim.api.nvim_buf_get_name(ev.buf)) then
          return
        end
        if vim.bo[ev.buf].swapfile then
          vim.bo[ev.buf].swapfile = false
        end
        -- review diff sides are read-only: format-on-save there dies with
        -- "Formatter LSP failed: Buffer is not 'modifiable'"
        vim.b[ev.buf].autoformat = false
      end,
    })
  end,
  keys = {
    { "<leader>go", octo_cmd("Octo pr list"), desc = "PR list" },
    { "<leader>Pc", octo_cmd("Octo pr create"), desc = "PR create" },
    { "<leader>Pk", octo_cmd("Octo pr checkout"), desc = "PR checkout" },
    { "<leader>Ps", octo_cmd("Octo review start"), desc = "Review start" },
    { "<leader>PR", octo_cmd("Octo review resume"), desc = "Review resume" },
    { "<leader>PS", "<cmd>Octo review submit<cr>", desc = "Review submit (with summary)" },
    { "<leader>PC", function() octo_submit("COMMENT") end, desc = "Submit review now (comment)" },
    { "<leader>PA", function() octo_submit("APPROVE") end, desc = "Submit review now (approve)" },
    { "<leader>PX", function() octo_submit("REQUEST_CHANGES") end, desc = "Submit review now (request changes)" },
    { "<leader>Pm", "<cmd>Octo pr merge<cr>", desc = "PR merge" },
    { "<leader>Pv", octo_toggle_viewed, desc = "Toggle file viewed" },
    { "<leader>Pa", function() octo_comment(false) end, mode = { "n", "x" }, desc = "Add review comment" },
    { "<leader>Pf", octo_file_comment, desc = "Comment on whole file" },
    { "<leader>Pg", function() octo_comment(true) end, mode = { "n", "x" }, desc = "Add review suggestion" },
    { "<leader>gi", octo_cmd("Octo issue list"), desc = "Issues" },
  },
},
}
