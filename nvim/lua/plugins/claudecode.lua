-- Neovim as Claude Code's IDE (the same protocol as the VS Code extension):
-- Claude sees the current file and selection, can read LSP diagnostics, and
-- its proposed edits open here as a diff to accept or reject.
--
-- Claude runs in a Rex pane, not inside nvim. <leader>ac opens one beside
-- this pane already connected; a Claude started elsewhere joins with `/ide`.
--   <leader>ac  new connected Claude pane       <leader>ab  add this file
--   <leader>as  (visual) send selection         <leader>ay / <leader>ad  accept / reject diff
--   <leader>aD  close all Claude diffs
-- Prompting, the task queue and fan-out live in lua/agents.lua (<leader>a…).
return {
	"coder/claudecode.nvim",
	dependencies = { "folke/snacks.nvim" },
	event = "VeryLazy",
	opts = {
		terminal = {
			provider = "external",
			provider_opts = {
				-- claudecode hands over the command and the env that points Claude
				-- at this nvim; a Rex pane doesn't inherit nvim's env, so pass it
				-- through `env`.
				external_terminal_cmd = function(cmd, env)
					local argv = { "rex", "split", "--split=right", "--cwd", vim.fn.getcwd(), "--", "env" }
					for k, v in pairs(env or {}) do
						table.insert(argv, k .. "=" .. v)
					end
					vim.list_extend(argv, vim.split(cmd, " ", { trimempty = true }))
					return argv
				end,
			},
		},
		diff_opts = {
			layout = "vertical",
			open_in_new_tab = true, -- review in its own tab; <leader>th/tl to move around
		},
	},
	-- Pairing with Claude panes started by hand: this nvim writes its server
	-- port to ~/.local/state/claude-ide/window_<rex id>, and the zsh `claude`
	-- wrapper (darwin/home.nix) starts Claude connected to the nvim in its own
	-- Rex window (tab) only. A Claude in another tab never joins this nvim.
	config = function(_, opts)
		require("claudecode").setup(opts)
		if not vim.env.REX_BLOCK then
			return
		end
		local dir = vim.fn.expand("~/.local/state/claude-ide")
		local written = {}
		local tries = 0
		local function register()
			-- the server starts a moment after setup; wait for its port (≤ 10 s)
			local port = require("claudecode").state.port
			if not port then
				tries = tries + 1
				if tries < 50 then
					vim.defer_fn(register, 200)
				end
				return
			end
			local out = vim.system({ "rex", "whoami", "--json" }, { text = true }):wait()
			local ok, me = pcall(vim.json.decode, out.stdout or "")
			if not ok then
				return
			end
			vim.fn.mkdir(dir, "p")
			for _, id in ipairs({ me.window_id }) do
				if id then
					local file = dir .. "/" .. id:gsub("[^%w-]", "_")
					vim.fn.writefile({ tostring(port) }, file)
					written[file] = tostring(port)
				end
			end
		end
		vim.defer_fn(register, 200)
		vim.api.nvim_create_autocmd("VimLeavePre", {
			callback = function()
				-- drop only what still points at this nvim; a newer nvim in the
				-- same window may have claimed the file since
				for file, port in pairs(written) do
					if (vim.fn.readfile(file)[1] or "") == port then
						os.remove(file)
					end
				end
			end,
		})
	end,
	keys = {
		{ "<leader>ac", "<cmd>ClaudeCode<cr>", desc = "claude: new connected pane" },
		{ "<leader>ab", "<cmd>ClaudeCodeAdd %<cr>", desc = "claude: add this file" },
		{ "<leader>as", "<cmd>ClaudeCodeSend<cr>", mode = "x", desc = "claude: send selection" },
		{ "<leader>ay", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "claude: accept diff" },
		{ "<leader>ad", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "claude: reject diff" },
		{ "<leader>aD", "<cmd>ClaudeCodeCloseAllDiffs<cr>", desc = "claude: close all diffs" },
	},
}
