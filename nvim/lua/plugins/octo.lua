-- GitHub PRs and issues without leaving nvim: list them, read the conversation
-- thread, walk the diff file by file, leave review comments, approve or request
-- changes. Drives the `gh` CLI, so it uses the auth you already have.
--
-- Entry point is <leader>gr. Inside a PR buffer:
--   :Octo review start      open the diff in a review pane
--   :Octo review submit     approve / request changes / comment
--   :Octo comment add       comment on the line under the cursor
--   :Octo pr checkout       check the branch out locally
return {
	"pwntester/octo.nvim",
	cmd = "Octo",
	dependencies = {
		"nvim-lua/plenary.nvim",
		"folke/snacks.nvim",
		"nvim-tree/nvim-web-devicons",
	},
	opts = {
		-- Defaults to telescope, which this config does not have. snacks is the
		-- picker everything else here already uses.
		picker = "snacks",
		-- review in a tab of its own so the files you were in stay put
		-- (<leader>th / <leader>tl to hop between them)
		use_local_fs = false,
		enable_builtin = true,
	},
	-- <leader>gr (which-key.lua) lists PRs; the rest:
	keys = {
		{ "<leader>gR", "<cmd>Octo search is:pr is:open review-requested:@me<cr>", desc = "PRs waiting on my review" },
		{ "<leader>gm", "<cmd>Octo search is:pr is:open author:@me<cr>", desc = "my open PRs" },
		{ "<leader>gp", "<cmd>Octo pr<cr>", desc = "PR for this branch" },
		{ "<leader>gv", "<cmd>Octo review<cr>", desc = "review: start / resume" },
		{ "<leader>gV", "<cmd>Octo review submit<cr>", desc = "review: submit" },
		{ "<leader>gC", "<cmd>Octo review comments<cr>", desc = "review: my pending comments" },
		{ "<leader>gx", "<cmd>Octo pr checks<cr>", desc = "PR checks (CI)" },
	},
}
