-- Neovim with OpenCode (configs/opencode.nix): send the cursor, selection,
-- buffer or diagnostics to OpenCode, and review its edits here as a diff.
--
-- It joins OpenCode's background server, so an `opencode` started in any Rex
-- pane is picked up. With none running, <leader>ao opens one in a Rex pane
-- to the right, like <leader>ac does for Claude.
--   <leader>ao  ask about @this (cursor, or the selection)
--   <leader>aO  pick a prompt: explain, review, fix diagnostics, tests, …
-- In an edit's diff tab: da / dr accept / reject it all, q closes.
return {
	"nickjvandyke/opencode.nvim",
	-- main branch: OpenCode v2 (the tagged releases are for v1)
	keys = {
		{
			"<leader>ao",
			function()
				require("opencode").ask("@this: ")
			end,
			mode = { "n", "x" },
			desc = "opencode: ask about this",
		},
		{
			"<leader>aO",
			function()
				require("opencode").select()
			end,
			mode = { "n", "x" },
			desc = "opencode: pick a prompt",
		},
	},
	config = function()
		vim.g.opencode_opts = {
			server = {
				start = function()
					vim.system({ "rex", "split", "--split=right", "--cwd", vim.fn.getcwd(), "--", "opencode", "mini" })
				end,
			},
		}
	end,
}
