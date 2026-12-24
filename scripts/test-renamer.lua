-- Run from the repo root: nvim --headless -u NONE -i NONE -l scripts/test-renamer.lua
local rename = dofile "lua/nvchad/lsp/renamer.lua"
local original_get_clients = vim.lsp.get_clients

local function check(line, encoding, start_char, end_char, expected, wrapped)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { line })
  local range = {
    start = { line = 0, character = start_char },
    ["end"] = { line = 0, character = end_char },
  }
  vim.lsp.get_clients = function()
    return { {
      offset_encoding = encoding,
      supports_method = function() return true end,
      request = function(_, _, _, cb)
        cb(nil, wrapped and { range = range } or range)
      end,
    } }
  end

  local ok, err = pcall(rename)
  vim.lsp.get_clients = original_get_clients
  assert(ok, err)
  local prompt = vim.api.nvim_get_current_buf()
  local text = vim.api.nvim_buf_get_lines(prompt, 0, 1, false)[1]
  assert(text == " " .. expected, "Unexpected rename text: " .. tostring(text))
  vim.api.nvim_buf_delete(prompt, { force = true })
end

check("struct Foo;", "utf-8", 7, 10, "Foo", false)
check("😀 café", "utf-8", 5, 10, "café", true)
check("😀 café", "utf-16", 3, 7, "café", false)
check("😀 café", "utf-32", 2, 6, "café", true)
print "PASS: rename range extraction (ASCII, UTF-8, UTF-16, UTF-32)"
