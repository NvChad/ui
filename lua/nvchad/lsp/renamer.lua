local lsp = vim.lsp
local api = vim.api

local function get_line_byte_from_position(position, position_encoding)
  if vim.pos and vim.pos.lsp then
    return vim.pos.lsp(0, position, position_encoding).col
  end

  -- Compatibility with Neovim versions predating vim.pos.lsp.
  return lsp.util._get_line_byte_from_position(0, position, position_encoding)
end

local function get_text_at_range(range, position_encoding)
  return api.nvim_buf_get_text(
    0,
    range.start.line,
    get_line_byte_from_position(range.start, position_encoding),
    range["end"].line,
    get_line_byte_from_position(range["end"], position_encoding),
    {}
  )[1]
end

local function get_symbol_to_rename(cb)
  local cword = vim.fn.expand "<cword>"
  local clients = lsp.get_clients { bufnr = 0, method = "textDocument/rename" }

  if #clients == 0 then
    cb(cword)
    return
  end

  -- Prefer clients that support prepareRename
  table.sort(clients, function(a, b)
    return a:supports_method "textDocument/prepareRename" and not b:supports_method "textDocument/prepareRename"
  end)

  local client = clients[1]

  if client:supports_method "textDocument/prepareRename" then
    local params = lsp.util.make_position_params(0, client.offset_encoding)

    client:request("textDocument/prepareRename", params, function(err, result, _, _)
      if err or not result then
        cb(cword)
      end

      local symbol_text = cword

      if result.placeholder then
        symbol_text = result.placeholder
      elseif result.start then
        symbol_text = get_text_at_range(result, client.offset_encoding)
      elseif result.range then
        symbol_text = get_text_at_range(result.range, client.offset_encoding)
      end

      cb(symbol_text)
    end, 0)
  else
    cb(cword)
  end
end

local function apply_rename(err, result, ctx)
  local loaded = vim.tbl_filter(api.nvim_buf_is_loaded, api.nvim_list_bufs())
  lsp.handlers["textDocument/rename"](err, result, ctx)

  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and not vim.tbl_contains(loaded, buf) then
      api.nvim_buf_call(buf, function() vim.cmd "silent noautocmd write" end)
      api.nvim_buf_delete(buf, {})
    end
  end
end

return function(opts)
  get_symbol_to_rename(function(to_rename)
    local buf = api.nvim_create_buf(false, true)

    local default_opts = {
      border = "single",
      right_padding = 15,
      title = "Rename",
      title_hl_group = "@comment.danger",
      border_hl_group = "Removed",
      show_original = true,
      allow_normal = false,
    }
    opts = vim.tbl_deep_extend("force", default_opts, opts or {})

    local winopts = {
      height = 1,
      style = "minimal",
      border = opts.border,
      row = 1,
      col = 1,
      relative = "cursor",
      width = #to_rename + opts.right_padding,
      title = { { " " .. opts.title .. " ", opts.title_hl_group } },
      title_pos = "center",
    }

    local win = api.nvim_open_win(buf, true, winopts)
    vim.wo[win].winhl = "Normal:Normal,FloatBorder:" .. opts.border_hl_group
    api.nvim_set_current_win(win)

    vim.bo[buf].buftype = "prompt"
    vim.fn.prompt_setprompt(buf, "")

    if opts.show_original then
      api.nvim_buf_set_lines(buf, 0, -1, true, { " " .. to_rename })
    else
      api.nvim_buf_set_lines(buf, 0, -1, true, { " " })
    end

    vim.api.nvim_input "A"

    vim.keymap.set("i", "<C-w>", function()
      api.nvim_input "<c-s-w>"
    end, { buffer = buf })

    local modes

    if opts.allow_normal then
      modes = { "n" }
    else
      modes = { "n", "i" }
    end

    vim.keymap.set(modes, "<Esc>", function()
      api.nvim_buf_delete(buf, { force = true })
    end, { buffer = buf })

    vim.fn.prompt_setcallback(buf, function(text)
      local newName = vim.trim(text)
      api.nvim_buf_delete(buf, { force = true })

      if #newName > 0 and newName ~= to_rename then
        local params = lsp.util.make_position_params(0, "utf-8")
        params = vim.tbl_extend("force", params, { newName = newName })
        lsp.buf_request(0, "textDocument/rename", params, apply_rename)

        vim.schedule(function()
          vim.cmd "stopinsert"
        end)
      end
    end)
  end)
end
