---@alias content_entry [_, string, integer]

local ns = vim.api.nvim_create_namespace("papervim_ui")
local group = vim.api.nvim_create_augroup("papervim.ui", { clear = true })

---@param buf integer
local function cursor(buf)
  local row = 0
  local col = 0
  ---@param text string
  ---@param hl? integer | string
  local function append(text, hl)
    local lines = vim.split(text, "\n", {})
    vim.api.nvim_buf_set_text(buf, row, col, row, -1, { lines[1] })
    vim.api.nvim_buf_set_lines(buf, row + 1, -1, false, vim.list_slice(lines, 2))
    local end_row = row + #lines - 1
    local end_col = #lines[#lines]
    if #lines == 1 then end_col = col + end_col end
    if hl then
      vim.api.nvim_buf_set_extmark(buf, ns, row, col, {
        end_row = end_row,
        end_col = end_col,
        hl_group = hl,
      })
    end
    row = end_row
    col = end_col
  end
  return {
    append = append,
    ---@param content content_entry[]
    render = function(content)
      for _, entry in ipairs(content) do
        local _, text, hl = unpack(entry)
        append(text, hl)
      end
    end,
    row = function() return row end,
    col = function() return col end,
  }
end

local margin = 0.12
---@param buf? integer
---@return integer buf, integer win
local function float(buf)
  local buf = buf or vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = math.ceil(vim.go.columns * (1 - 2 * margin)),
    height = math.ceil(vim.go.lines * (1 - 2 * margin)),
    col = math.floor(vim.go.columns * margin),
    row = math.floor(vim.go.lines * margin),
    style = "minimal",
  })
  vim.api.nvim_set_option_value("bufhidden", "wipe", { buf = buf })
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  vim.api.nvim_buf_set_keymap(buf, "n", "", "<cmd>q<cr>", {})
  vim.api.nvim_create_autocmd("WinLeave", {
    callback = function()
      vim.api.nvim_win_close(win, true)
    end,
    once = true,
    buf = buf,
  })
  vim.api.nvim_create_autocmd("VimResized", {
    callback = function()
      vim.api.nvim_win_set_config(win, {
        relative = "editor",
        width = math.ceil(vim.go.columns * (1 - 2 * margin)),
        height = math.ceil(vim.go.lines * (1 - 2 * margin)),
        col = math.floor(vim.go.columns * margin),
        row = math.floor(vim.go.lines * margin),
      })
    end,
    group = group,
    buf = buf,
  })
  return buf, win
end

local confirm_msg = nil

return {
  ---@param content content_entry[]
  ---@return string
  concat_content = function(content)
    return vim.iter(content):map(function(entry) return entry[2] end):join('')
  end,
  ns = ns,
  cursor = cursor,
  float = float,
  confirm_msg = {
    ---@param msg content_entry[]
    set = function(msg) confirm_msg = msg end,
    ---@return content_entry[]?
    take = function()
      local res = confirm_msg
      confirm_msg = nil
      return res
    end,
  },
  group = group,
}
