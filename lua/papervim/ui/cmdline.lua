local utils = require "papervim.ui.utils"

local buf = vim.api.nvim_create_buf(false, true)

---@type integer?
local win

vim.api.nvim_create_autocmd("VimResized", {
  callback = function()
    if not win then return end
    vim.api.nvim_win_set_width(win, vim.go.columns)
  end,
  group = utils.group,
})

---@return integer
local function get_win()
  if not win then
    win = vim.api.nvim_open_win(buf, false, {
      relative = 'editor',
      row = vim.go.lines,
      col = 0,
      width = vim.go.columns,
      height = 1,
      style = "minimal",
    })
    vim.wo[win].conceallevel = 3
  end
  return win
end

local last_indent = 0
local prompt_mark
local conceal_mark
local last_prompt
local last_confirm

return {
  ---@param content content_entry[]
  ---@param pos integer cursor position
  ---@param firstc string
  ---@param prompt string
  ---@param indent integer
  ---@param _level integer
  ---@param hl integer highlight of prompt
  cmdline_show = function(content, pos, firstc, prompt, indent, _level, hl)
    local confirm = utils.confirm_msg.take()
    if confirm then last_confirm = confirm end
    if not confirm and prompt ~= last_prompt then
      last_confirm = nil
    end
    last_prompt = prompt
    last_indent = indent

    local win = get_win()

    ---@type [string, integer | string][]
    local prompt_virt_text = {}
    local concealed_prefix = nil
    if firstc == ":" then
      vim.treesitter.start(buf, "vim")
      local text = utils.concat_content(content)
      local is_lua = text:match "^%s*lua%s+" or text:match "^%s*luado%s+" or text:match "^%s*="
      if is_lua then vim.treesitter.get_parser(buf, "lua") end
      prompt_virt_text = { is_lua and { "  ", "MiniIconsGreen" } or { "  ", "MiniIconsCyan" } }
    elseif firstc == "=" then
      vim.treesitter.start(buf, "vim")
      prompt_virt_text = { { "  ", "MiniIconsCyan" }, { "=", "Operator" } }
      concealed_prefix = "eval "
    else
      vim.treesitter.stop(buf)
      if last_confirm then
        prompt_virt_text = vim.tbl_map(function(entry)
          local _, text, hl = unpack(entry)
          return { text, hl }
        end, last_confirm)
        table.insert(prompt_virt_text, { " ", 0 })
      end
      table.insert(prompt_virt_text, { firstc == "" and prompt or firstc, hl })
    end

    local cursor = utils.cursor(buf)
    cursor.append((' '):rep(indent))
    if concealed_prefix then
      cursor.append(concealed_prefix)
      vim.api.nvim_buf_set_extmark(buf, utils.ns, 0, indent, {
        end_col = #concealed_prefix,
        conceal = "",
        id = conceal_mark
      })
    end
    cursor.render(content)
    cursor.append ' '
    prompt_mark = vim.api.nvim_buf_set_extmark(buf, utils.ns, 0, 0, {
      virt_text = prompt_virt_text,
      virt_text_pos = "inline",
      right_gravity = false,
      id = prompt_mark,
    })
    vim.api.nvim_win_set_cursor(win, { 1, pos + indent })
    vim.api.nvim__redraw {
      win = win,
      cursor = true,
      flush = true,
    }
  end,
  ---@param pos integer
  ---@param _level integer
  cmdline_pos = function(pos, _level)
    if win then
      vim.api.nvim_win_set_cursor(win, { 1, pos + last_indent })
      vim.api.nvim__redraw {
        win = win,
        cursor = true,
        flush = true,
      }
    end
  end,
  ---@param _level integer
  ---@param _abort boolean
  cmdline_hide = function(_level, _abort)
    if win then
      vim.api.nvim_win_hide(win)
      win = nil
    end
  end,
  ---@param _lines content_entry[][]
  cmdline_block_show = function(_lines) end,
  ---@param _line content_entry[]
  cmdline_block_append = function(_line) end,
  cmdline_block_hide = function() end,
}
