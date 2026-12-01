-- Drive the Claude Code panes running in Rex from Neovim: send prompts, keep a
-- per-project queue of tasks, fan tasks out to new Claude panes, and peek at a
-- pane without leaving the editor.
--
-- Which panes run Claude comes from the SessionStart hook in configs/claude.nix,
-- which writes ~/.local/state/rex-resurrect/claude/<block id> (the Claude
-- session id inside). A pane counts while Rex still has that block.
--
--   <leader>at  pick the target Claude pane      <leader>aj  jump to it
--   <leader>ap  prompt the target (visual: about the selection, as @file#Lx-y)
--   <leader>aw  peek at the target's screen in a float
--   <leader>aq  open this project's task queue (markdown, `- [ ] task`)
--   <leader>ag  send the task under the cursor to the target
--   <leader>an  start a new Claude pane on the task under the cursor
--   <leader>aA  start a new Claude pane for every open task in the queue
-- A task is a `- [ ]` item plus its indented lines; a sent one becomes
-- `- [>]` with the pane's Rex session after it.
local M = {}

local REGISTRY = vim.fn.expand("~/.local/state/rex-resurrect/claude")

local function rex(args)
	local out = vim.system(vim.list_extend({ "rex" }, args), { text = true }):wait()
	if out.code ~= 0 then
		return nil, vim.trim(out.stderr or "")
	end
	return out.stdout
end

local function rex_json(args)
	local out = rex(args)
	local ok, decoded = pcall(vim.json.decode, out or "")
	return ok and decoded or nil
end

--- Live Claude panes: { block, session } for each registered block Rex still has.
local function panes()
	local live = {}
	for _, b in ipairs((rex_json({ "block", "ls", "-A", "--json", "--short=false" }) or {}).blocks or {}) do
		live[b.block_id] = true
	end
	local labels = {}
	for _, s in ipairs((rex_json({ "ls", "--json" }) or {}).sessions or {}) do
		labels[s.session_id] = s.label
	end
	local found = {}
	for name, kind in vim.fs.dir(REGISTRY) do
		local block = name:gsub("^block_", "block:", 1)
		if kind == "file" and live[block] and block ~= vim.env.REX_BLOCK then
			local info = rex_json({ "block", "inspect", block, "--json" }) or {}
			table.insert(found, { block = block, session = labels[info.session_id] or "?" })
		end
	end
	return found
end

local function pick_pane(prompt, on_pick)
	local list = panes()
	if #list == 0 then
		vim.notify("no Claude panes in Rex", vim.log.levels.WARN)
		return
	end
	vim.ui.select(list, {
		prompt = prompt,
		format_item = function(p)
			return string.format("%-24s %s", p.session, p.block:sub(-12))
		end,
	}, function(p)
		if p then
			on_pick(p)
		end
	end)
end

local function with_target(fn)
	local t = vim.g.agents_target
	if t and rex({ "block", "inspect", t.block, "--json" }) then
		return fn(t)
	end
	pick_pane("Target Claude pane", function(p)
		vim.g.agents_target = p
		fn(p)
	end)
end

--- Type text into a Claude pane and submit it. Bracketed paste keeps a
--- multi-line prompt as one message instead of submitting at each newline.
local function send(block, text)
	local _, err = rex({ "send", "-b", block, "\27[200~" .. text .. "\27[201~" })
	if err then
		vim.notify("rex send: " .. err, vim.log.levels.ERROR)
		return false
	end
	vim.defer_fn(function()
		rex({ "send", "-b", block, "\r" })
	end, 80)
	return true
end

local function project_root()
	return vim.fs.root(0, { ".git" }) or vim.fn.getcwd()
end

--- `@path#Lx-y` for the visual selection, relative to the project root.
local function selection_ref()
	local s, e = vim.fn.line("v"), vim.fn.line(".")
	if s > e then
		s, e = e, s
	end
	local path = vim.fn.expand("%:p")
	local root = project_root()
	if path:sub(1, #root + 1) == root .. "/" then
		path = path:sub(#root + 2)
	end
	return s == e and ("@%s#L%d"):format(path, s) or ("@%s#L%d-%d"):format(path, s, e)
end

function M.prompt(about_selection)
	local ref = about_selection and selection_ref() or nil
	if about_selection then
		vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
	end
	with_target(function(t)
		vim.ui.input({ prompt = ("Claude (%s)%s: "):format(t.session, ref and " " .. ref or "") }, function(text)
			if text and text ~= "" then
				send(t.block, ref and (ref .. " " .. text) or text)
			end
		end)
	end)
end

function M.peek()
	with_target(function(t)
		local screen = rex({ "capture", "-b", t.block }) or ""
		local lines = vim.split(screen, "\n", { trimempty = false })
		while #lines > 0 and vim.trim(lines[#lines]) == "" do
			table.remove(lines)
		end
		lines = vim.list_slice(lines, math.max(1, #lines - 60))
		local buf = vim.api.nvim_create_buf(false, true)
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		vim.bo[buf].bufhidden = "wipe"
		local width, height = math.floor(vim.o.columns * 0.8), math.floor(vim.o.lines * 0.7)
		local win = vim.api.nvim_open_win(buf, true, {
			relative = "editor",
			width = width,
			height = height,
			row = math.floor((vim.o.lines - height) / 2),
			col = math.floor((vim.o.columns - width) / 2),
			border = "rounded",
			title = " " .. t.session .. " ",
		})
		vim.api.nvim_win_set_cursor(win, { #lines > 0 and #lines or 1, 0 })
		for _, key in ipairs({ "q", "<Esc>" }) do
			vim.keymap.set("n", key, "<cmd>close<cr>", { buffer = buf, nowait = true })
		end
	end)
end

function M.jump()
	with_target(function(t)
		rex({ "focus", t.block })
	end)
end

function M.choose_target()
	pick_pane("Target Claude pane", function(p)
		vim.g.agents_target = p
		vim.notify("Claude target: " .. p.session)
	end)
end

-- The queue ---------------------------------------------------------------

local function queue_path()
	local root = project_root()
	local dir = vim.fn.stdpath("state") .. "/agents"
	vim.fn.mkdir(dir, "p")
	return ("%s/%s.md"):format(dir, (root:gsub("^/", ""):gsub("/", "%%")))
end

function M.open_queue()
	local path = queue_path()
	if not vim.uv.fs_stat(path) then
		vim.fn.writefile({ "# Tasks: " .. project_root(), "", "- [ ] " }, path)
	end
	vim.cmd("botright 15split " .. vim.fn.fnameescape(path))
end

--- The task at or above the cursor: its first line number, its last, and its text.
local function task_at(buf, lnum)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local first = lnum
	while first > 0 and not lines[first]:match("^%s*[-*] %[.%]") do
		first = first - 1
	end
	if first == 0 then
		return nil
	end
	local indent = #lines[first]:match("^%s*")
	local last = first
	while lines[last + 1] and (lines[last + 1] == "" or #lines[last + 1]:match("^%s*") > indent) do
		last = last + 1
	end
	while last > first and lines[last] == "" do
		last = last - 1
	end
	local body = { (lines[first]:gsub("^%s*[-*] %[.%]%s*", ""):gsub("%s*<!%-%-.-%-%->%s*$", "")) }
	for i = first + 1, last do
		table.insert(body, (lines[i]:gsub("^" .. string.rep(" ", indent + 2), "")))
	end
	return { first = first, last = last, text = vim.trim(table.concat(body, "\n")), state = lines[first]:match("%[(.)%]") }
end

local function mark_sent(buf, task, session)
	local line = vim.api.nvim_buf_get_lines(buf, task.first - 1, task.first, false)[1]
	line = line:gsub("%[.%]", "[>]", 1):gsub("%s*<!%-%-.-%-%->%s*$", "") .. " <!-- " .. session .. " -->"
	vim.api.nvim_buf_set_lines(buf, task.first - 1, task.first, false, { line })
	if vim.bo[buf].modified and vim.api.nvim_buf_get_name(buf) ~= "" then
		vim.api.nvim_buf_call(buf, function()
			vim.cmd("silent write")
		end)
	end
end

local function current_task()
	local buf = vim.api.nvim_get_current_buf()
	local task = task_at(buf, vim.fn.line("."))
	if not task or task.text == "" then
		vim.notify("no `- [ ]` task under the cursor", vim.log.levels.WARN)
		return nil
	end
	return buf, task
end

function M.send_task()
	local buf, task = current_task()
	if not buf then
		return
	end
	with_target(function(t)
		if send(t.block, task.text) then
			mark_sent(buf, task, t.session)
		end
	end)
end

--- A new Claude pane below this one, in the project root, started on `text`.
--- Joins the claudecode.nvim server when it runs, so its edits show as diffs here.
local function spawn(text)
	local cmd = { "rex", "split", "--split=below", "--focus=false", "--cwd", project_root(), "--" }
	local ok, cc = pcall(require, "claudecode")
	if ok and cc.state and cc.state.port then
		vim.list_extend(cmd, { "env", "ENABLE_IDE_INTEGRATION=true", "CLAUDE_CODE_SSE_PORT=" .. cc.state.port })
	end
	vim.list_extend(cmd, { "claude", text })
	local out = vim.system(cmd, { text = true }):wait()
	if out.code ~= 0 then
		vim.notify("rex split: " .. vim.trim(out.stderr or ""), vim.log.levels.ERROR)
		return false
	end
	return true
end

function M.spawn_task()
	local buf, task = current_task()
	if buf and spawn(task.text) then
		mark_sent(buf, task, "new pane")
	end
end

function M.spawn_all()
	local buf = vim.api.nvim_get_current_buf()
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local open = {}
	for i, line in ipairs(lines) do
		if line:match("^%s*[-*] %[ %]") then
			local task = task_at(buf, i)
			if task and task.text ~= "" then
				table.insert(open, task)
			end
		end
	end
	if #open == 0 then
		vim.notify("no open tasks", vim.log.levels.WARN)
		return
	end
	if vim.fn.confirm(("Start %d Claude panes?"):format(#open), "&Yes\n&No", 2) ~= 1 then
		return
	end
	for _, task in ipairs(open) do
		if spawn(task.text) then
			mark_sent(buf, task, "new pane")
		end
	end
end

function M.setup()
	local map = function(mode, lhs, fn, desc)
		vim.keymap.set(mode, lhs, fn, { desc = desc })
	end
	map("n", "<leader>at", M.choose_target, "agents: pick target Claude pane")
	map("n", "<leader>aj", M.jump, "agents: jump to target pane")
	map("n", "<leader>ap", function() M.prompt(false) end, "agents: prompt target")
	map("x", "<leader>ap", function() M.prompt(true) end, "agents: prompt about selection")
	map("n", "<leader>aw", M.peek, "agents: peek at target")
	map("n", "<leader>aq", M.open_queue, "agents: task queue")
	map("n", "<leader>ag", M.send_task, "agents: send task to target")
	map("n", "<leader>an", M.spawn_task, "agents: new Claude pane on task")
	map("n", "<leader>aA", M.spawn_all, "agents: new pane per open task")
end

return M
