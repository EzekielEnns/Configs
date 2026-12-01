-- Snap a pane over the left or right half of its tab, like alt+z does for the
-- whole tab (configs/rex.nix). A pane in the split is floated into that half;
-- a floating pane is moved there. Snapping a pane to the side it already
-- fills puts it back where it came from in the split.

-- Where each snapped pane came from: the pane beside it and which side it
-- was on. Lost when the config reloads; it then docks beside the first pane.
local origin = {}

local function first_block(n)
  while n.split do n = n.split.before end
  return n.block_id
end

-- The split holding `id` directly, and which side of it `id` is on
local function parent_of(n, id)
  if not n or not n.split then return end
  local s = n.split
  if s.before.block_id == id then return s, "before" end
  if s.after.block_id == id then return s, "after" end
  local p, side = parent_of(s.before, id)
  if p then return p, side end
  return parent_of(s.after, id)
end

local function active_window(view)
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == view.active_window_id then return w end
  end
end

local function holds(layer, id)
  for _, b in ipairs(layer.blocks or {}) do
    if b.block_id == id then return true end
  end
end

local halves = {
  left = { 0, 0, 0.5, 1 },
  right = { 0.5, 0, 0.5, 1 },
}

local function same(a, b)
  for i = 1, 4 do
    if math.abs(a[i] - b[i]) > 0.01 then return false end
  end
  return true
end

local function call(method, args)
  local r, err = rex.call(method, args)
  if err then error(err, 0) end
  return r
end

rex.action{
  name = "snap_pane",
  title = "Snap Pane",
  description = "Float this pane over the left or right half of the tab; again to put it back",
  keywords = "snap half left right side float dock tile maximize zoom",
  args = { side = "string" },
  run = function(ctx, args)
    local sid, id = ctx.session_id, ctx.block_id
    local bounds = halves[args.side]
    if not (sid and id and bounds) then return end
    local w = active_window(call("session.view", { session_id = sid }))
    if not w then return end

    local tiled, floating
    for _, l in ipairs(w.layers or {}) do
      if l.kind == "tiled" then tiled = l
      elseif holds(l, id) then floating = l end
    end

    if floating then
      if not same(floating.bounds, bounds) then
        call("session.resize_layer", { session_id = sid, layer_id = floating.layer_id, bounds = bounds })
        return
      end
      -- Already there: dock it back beside where it was
      local o = origin[id]
      local anchor = o and o.anchor
      if not (anchor and holds(tiled, anchor)) then
        anchor, o = tiled and first_block(tiled.layout), nil
      end
      if not anchor then return end
      call("session.move_block", {
        session_id = sid, block_id = id, anchor_block_id = anchor,
        direction = o and o.direction or "horizontal",
        side = o and o.side or "after",
        ratio = o and o.ratio or nil,
      })
      origin[id] = nil
    elseif tiled and holds(tiled, id) then
      local s, side = parent_of(tiled.layout, id)
      if not s then return end -- the only pane in the tab: nothing to snap over
      local other = side == "before" and s.after or s.before
      origin[id] = { anchor = first_block(other), direction = s.direction, side = side, ratio = s.ratio }
      call("session.float_block", { session_id = sid, block_id = id, bounds = bounds })
    end
    call("session.focus_block", { session_id = sid, block_id = id })
  end,
}
