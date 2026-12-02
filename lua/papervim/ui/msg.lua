local utils = require "papervim.ui.utils"

local showcmd = ""

---@diagnostic disable-next-line: duplicate-set-field
function _G.showcmd()
  return showcmd
end

---@class papervim.ui.item
---@field buf integer
---@field win integer
---@field timer uv.uv_timer_t
---@field line integer
---@field height integer

---@alias kind ""
--- | "empty"
--- | "confirm"
--- | "emsg"
--- | "echo"
--- | "echoerr"
--- | "completion"
--- | "list_cmd"
--- | "lua_error"
--- | "lua_print"
--- | "progress"
--- | "quickfix"
--- | "rpc_error"
--- | "search_cmd"
--- | "search_count"
--- | "shell_cmd"
--- | "shell_err"
--- | "undo"
--- | "verbose"
--- | "wildlist"
--- | "wmsg"

---@alias trigger "" | "typed_cmd"

local bg = {
  emsg = "Error",
  echoerr = "Error",
  lua_error = "Error",
  rpc_error = "Error",
  shell_err = "Error",
  wmsg = "Warn",
  progress = "Ok"
}

---@param x integer
---@param y integer
---@param t integer
local mix = function(x, y, t)
  local r1 = bit.band(bit.rshift(x, 16), 0xFF)
  local g1 = bit.band(bit.rshift(x, 8), 0xFF)
  local b1 = bit.band(x, 0xFF)

  local r2 = bit.band(bit.rshift(y, 16), 0xFF)
  local g2 = bit.band(bit.rshift(y, 8), 0xFF)
  local b2 = bit.band(y, 0xFF)

  local r = math.floor(r1 + (r2 - r1) * t)
  local g = math.floor(g1 + (g2 - g1) * t)
  local b = math.floor(b1 + (b2 - b1) * t)

  return bit.bor(
    0,
    bit.lshift(r, 16),
    bit.lshift(g, 8),
    b
  )
end

local function set_highlights()
  for _, type in ipairs { "Error", "Warn", "Info", "Hint", "Ok" } do
    local vt = vim.api.nvim_get_hl(0, { name = "DiagnosticVirtualText" .. type, link = false })
    if vt.fg and vt.bg then
      vim.api.nvim_set_hl(0, "Msg" .. type, { fg = vt.fg, bg = vt.bg })
    else
      local hl = vim.api.nvim_get_hl(0, { name = "Diagnostic" .. type, link = false })
      local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
      local bg
      if normal.bg and hl.fg then
        bg = mix(normal.bg, hl.fg, 0.1)
      end
      vim.api.nvim_set_hl(0, "Msg" .. type, { fg = hl.fg, bg = bg })
    end
  end
end

vim.api.nvim_create_autocmd("ColorScheme", {
  callback = set_highlights,
  group = utils.group,
  desc = "ui highlights",
})
set_highlights()

local header = "▌"
local header_width = vim.fn.strdisplaywidth(header)

local timeout = 3500
local max_width = 65
local max_height = 30

---@type table<integer | string, papervim.ui.item>
local storage = {}

local line_occupied = {}

---@param height integer
---@param line integer
---@return integer? step
local function next_line(line, height)
  for i = line, line + height - 1 do
    if line_occupied[i] then
      return i
    end
  end
end

---@param height integer
---@return integer
local function alloc_line(height)
  if height >= max_height then return 1 end
  local line = 1
  while line < max_height do
    local next_line = next_line(line, height)
    if not next_line then
      for i = line, line + height - 1 do
        line_occupied[i] = true
      end
      return line
    end
    line = next_line + 1
  end

  line_occupied = {}
  return alloc_line(height)
end

---@param height integer
---@param line integer
local function dealloc_line(line, height)
  for i = line, line + height - 1 do
    line_occupied[i] = nil
  end
end

---@param id integer | string
---@param force boolean
local function delete_item(id, force)
  local item = storage[id]
  if not item then return end
  if force or vim.api.nvim_get_current_win() ~= item.win then
    if vim.api.nvim_win_is_valid(item.win) then
      vim.api.nvim_win_close(item.win, true)
    end
    if vim.api.nvim_buf_is_valid(item.buf) then
      vim.api.nvim_buf_delete(item.buf, { force = true })
    end
    item.timer:close()
    dealloc_line(item.line, item.height)
    storage[id] = nil
    if vim.tbl_isempty(storage) then storage = {} end
  else
    item.timer:stop()
    item.timer:start(timeout, 0, function()
      vim.schedule(function() delete_item(id, false) end)
    end)
  end
end

---@param id integer | string
---@param content content_entry[]
---@param kind kind
---@param history boolean
local function update(id, content, kind, history)
  local text = utils.concat_content(content)
  local lines = vim.split(text, "\n", {})
  if storage[id] then delete_item(id, true) end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
  if kind == "lua_print" then
    vim.api.nvim_set_option_value("filetype", "lua", { buf = buf })
  end
  utils.cursor(buf).render(content)
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })

  local width = vim.iter(lines):map(vim.fn.strdisplaywidth):fold(1, math.max)

  local height = #lines
  local line = alloc_line(height)
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    anchor = "SE",
    width = math.min(width, max_width) + header_width,
    height = height,
    row = vim.go.lines - line,
    col = vim.go.columns,
    style = "minimal",
    zindex = 300,
  })
  local autocmd = vim.api.nvim_create_autocmd("VimResized", {
    callback = function()
      vim.api.nvim_win_set_config(win, {
        relative = "editor",
        row = vim.go.lines - line,
        col = vim.go.columns,
      })
    end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    once = true,
    callback = function() vim.api.nvim_del_autocmd(autocmd) end,
  })
  local kind_bg = bg[kind] or (history and "Info" or "Hint")
  vim.api.nvim_set_option_value("winhighlight", "Normal:Msg" .. kind_bg, {
    win = win,
    scope = "local",
  })

  vim.api.nvim_set_option_value("statuscolumn", "%#Diagnostic" .. kind_bg .. "#" .. header, {
    win = win,
    scope = "local",
  })

  vim.api.nvim__redraw {
    win = win,
    flush = true,
  }

  local timer = assert(vim.uv.new_timer())
  timer:start(timeout, 0, function()
    vim.schedule(function() delete_item(id, false) end)
  end)
  storage[id] = {
    buf = buf,
    win = win,
    timer = timer,
    height = height,
    line = line,
  }
end

local search_count
local search_count_buf

vim.api.nvim_create_autocmd("OptionSet", {
  pattern = "hlsearch",
  callback = function()
    if not vim.go.hlsearch and search_count and vim.api.nvim_buf_is_loaded(search_count_buf) then
      vim.api.nvim_buf_del_extmark(search_count_buf, utils.ns, search_count)
    end
  end,
  group = utils.group,
})

return {
  ---@param kind kind
  ---@param content content_entry[]
  ---@param _replace_last boolean
  ---@param history boolean
  ---@param _append boolean
  ---@param id integer | string
  ---@param _trigger trigger
  msg_show = function(kind, content, _replace_last, history, _append, id, _trigger)
    if kind == "search_cmd" then return end
    if kind == "search_count" then
      vim.schedule(function()
        vim.go.hlsearch = true
        search_count_buf = vim.api.nvim_get_current_buf()
        search_count = vim.api.nvim_buf_set_extmark(0, utils.ns, vim.api.nvim_win_get_cursor(0)[1] - 1, 0, {
          virt_text = { { content[1][2], { "MsgInfo" } } },
          id = search_count
        })
      end)
      return
    end
    if kind == "list_cmd" then
      vim.schedule(function()
        local buf = utils.float()
        utils.cursor(buf).render(content)
        vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
      end)
      return
    end
    if kind == "confirm" then
      utils.confirm_msg.set(content)
      return
    end
    if kind == "empty" then return end
    if kind == "undo" then return end
    if kind == "" then return end

    vim.schedule(function()
      update(id, content, kind, history)
    end)
  end,
  ---@param content content_entry[]
  msg_showcmd = function(content)
    showcmd = utils.concat_content(content)
    vim.api.nvim__redraw { statusline = true, flush = true, win = 0 }
  end,
  ---@param entries [kind, content_entry[], boolean][]
  ---@param prev_cmd boolean
  msg_history_show = function(entries, prev_cmd)
    if prev_cmd then
      local kind, content, _ = unpack(entries[1])
      if kind == "empty" then return end

      update(0, content, kind, false)
    else
      local buf = utils.float()
      vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
      local cursor = utils.cursor(buf)
      for _, entry in ipairs(entries) do
        local kind, content, _ = unpack(entry)
        if kind == "undo" then goto continue end
        vim.api.nvim_buf_set_extmark(buf, utils.ns, cursor.row(), cursor.col(), {
          virt_text = { { kind, "LspInlayHint" } },
          virt_text_pos = "right_align",
        })
        cursor.render(content)
        cursor.append "\n"
        ::continue::
      end
      vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
    end
  end,
}
