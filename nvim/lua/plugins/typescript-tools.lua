return {
	"pmizio/typescript-tools.nvim",
	dependencies = { "nvim-lua/plenary.nvim", "neovim/nvim-lspconfig" },
	opts = {
		-- Stand down in TypeScript 7 projects: there is no tsserver.js to run,
		-- and the `tsc` server in lspconfig.lua attaches instead.
		root_dir = function(bufnr, on_dir)
			if require("jsproject").tsc7(bufnr) then
				return
			end
			on_dir(require("typescript-tools.utils").get_root_dir(bufnr))
		end,
	},
}
