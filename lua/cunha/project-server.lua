-- One nvim server per project directory, so kitty hyperlinks (OSC 8) can open
-- files in the right instance. See ~/.config/kitty/bin/open-in-nvim.
--
-- Project root = git toplevel of cwd, else cwd; socket =
-- /tmp/nvim-$USER/<sha256(root)[:12]>.sock. open-in-nvim computes the same
-- path. On remote hosts (ssh kitten), this module must be in the remote nvim
-- config too.
local M = {}

local function project_root(dir)
  dir = vim.uv.fs_realpath(dir) or dir
  local out = vim.system({ 'git', '-C', dir, 'rev-parse', '--show-toplevel' }, { text = true }):wait()
  if out.code == 0 then
    return vim.trim(out.stdout)
  end
  return dir
end

local function socket_alive(path)
  local ok, chan = pcall(vim.fn.sockconnect, 'pipe', path, { rpc = true })
  if ok and chan > 0 then
    vim.fn.chanclose(chan)
    return true
  end
  return false
end

-- Bring this nvim's kitty window to the front. Works over the ssh kitten too
-- (forward_remote_control in ssh.conf provides KITTY_LISTEN_ON and kitten).
local function focus_kitty_window()
  local wid, listen = vim.env.KITTY_WINDOW_ID, vim.env.KITTY_LISTEN_ON
  if not (wid and listen) then
    return
  end
  local kitten = vim.fn.exepath 'kitten'
  if kitten == '' then
    kitten = '/Applications/kitty.app/Contents/MacOS/kitten'
  end
  pcall(vim.system, { kitten, '@', '--to', listen, 'focus-window', '--match', 'id:' .. wid })
end

-- Called by open-in-nvim via --remote-expr.
function _G.ProjectServerOpen(file, line)
  vim.cmd.stopinsert()
  vim.cmd('drop ' .. vim.fn.fnameescape(file))
  line = tonumber(line)
  if line and line > 0 then
    pcall(vim.api.nvim_win_set_cursor, 0, { line, 0 })
    vim.cmd 'normal! zz'
  end
  focus_kitty_window()
  return ''
end

function M.setup()
  if vim.list_contains(vim.v.argv, '--headless') then
    return -- scripted use
  end
  local root = project_root(vim.fn.getcwd())
  local dir = '/tmp/nvim-' .. (vim.env.USER or vim.uv.os_get_passwd().username)
  local sock = dir .. '/' .. vim.fn.sha256(root):sub(1, 12) .. '.sock'
  vim.fn.mkdir(dir, 'p', '0700')

  if vim.uv.fs_stat(sock) then
    if socket_alive(sock) then
      return -- another nvim already serves this project
    end
    os.remove(sock) -- stale socket from a crashed instance
  end
  if pcall(vim.fn.serverstart, sock) then
    vim.g.project_server = { root = root, sock = sock }
  end
end

return M
