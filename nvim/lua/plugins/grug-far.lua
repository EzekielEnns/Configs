-- Project-wide find & replace in a buffer (ripgrep underneath, live preview,
-- edit the results and sync them back). <localleader>r in the buffer applies.
return {
	"MagicDuck/grug-far.nvim",
	cmd = { "GrugFar", "GrugFarWithin" },
	opts = {
		headerMaxWidth = 80,
		-- no nerd font glyphs elsewhere in this config, keep it plain
		icons = { enabled = false },
	},
	keys = {
		{ "<leader>sr", function() require("grug-far").open() end, desc = "search & replace (project)" },
		{
			"<leader>sw",
			function() require("grug-far").open({ prefills = { search = vim.fn.expand("<cword>") } }) end,
			desc = "search & replace word under cursor",
		},
		{
			"<leader>sf",
			function() require("grug-far").open({ prefills = { paths = vim.fn.expand("%") } }) end,
			desc = "search & replace in this file",
		},
		{
			"<leader>sr",
			function() require("grug-far").with_visual_selection() end,
			mode = "x",
			desc = "search & replace selection",
		},
	},
}
