-- Copy mode for shells, scroll mode for full-screen programs (configs/rex.nix).
-- Rex's copy mode walks a terminal's scrollback, which a full-screen program
-- such as Claude Code or nvim doesn't have (it draws on the alternate
-- screen), so those get Page Up / Page Down sent to the program instead.

local terminal = "com.superlogical.terminal"

-- Alternate screen modes: 1049 and 1047, plus the legacy 47
local alt_screen = { [47] = true, [1047] = true, [1049] = true }

local function full_screen(block_id)
  local r = rex.block.call(terminal, "modes", { block_id = block_id })
  for _, m in ipairs(r and r.modes or {}) do
    if alt_screen[m.number] and m.set then return true end
  end
  return false
end

rex.action{
  name = "copy_or_scroll",
  title = "Copy or Scroll Mode",
  description = "Copy mode in a shell, scroll mode (Page Up / Page Down) in a full-screen program",
  keywords = "copy mode scroll scrollback tmux vi select yank",
  run = function(ctx)
    if ctx.block_id and full_screen(ctx.block_id) then
      rex.client.queue("client.mode.enter", { name = "scroll" })
    else
      rex.client.queue("pane.copy_mode.enter")
    end
  end,
}

rex.action{
  name = "scroll_step",
  title = "Scroll Step",
  description = "Page Up or Page Down: sent to a full-screen program, or scrolls a shell's scrollback",
  args = { direction = "string" },
  run = function(ctx, args)
    local up = args.direction == "up"
    if ctx.block_id and full_screen(ctx.block_id) then
      rex.block.call(terminal, "write", {
        block_id = ctx.block_id,
        data = up and "\27[5~" or "\27[6~",
      })
    else
      -- The program left the alternate screen while scroll mode was on
      rex.client.queue(up and "client.scroll.page_up" or "client.scroll.page_down")
    end
  end,
}
