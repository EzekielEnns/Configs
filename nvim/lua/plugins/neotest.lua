-- Run tests from the editor: pass/fail signs beside each test, output in a
-- float, a summary tree. Vitest via neotest-vitest.
--
-- Vite+ repos list `vite-plus`, not `vitest`, in package.json and mostly have
-- no node_modules/.bin/vitest, so the adapter would see no tests and find no
-- binary. There it runs `vp test run` (vitest flags pass straight through)
-- and treats any *.test/*.spec file as a test; other repos behave as before.
local function vitest_adapter()
	local js = require("jsproject")
	local adapter = require("neotest-vitest")({
		vitestCommand = function(path)
			if js.vp_root(path) then
				-- neotest runs this in a pty; there vp asks the terminal for its
				-- colours (OSC 10/4) and waits forever for an answer. NO_COLOR
				-- skips the query.
				return "env NO_COLOR=1 vp test run"
			end
			for dir in vim.fs.parents(path) do
				local bin = dir .. "/node_modules/.bin/vitest"
				if vim.uv.fs_stat(bin) then
					return bin
				end
			end
			return "vitest"
		end,
	})
	local is_test_file = adapter.is_test_file
	adapter.is_test_file = function(path)
		if path and js.vp_root(path) then
			return path:match("%.test%.[cm]?[jt]sx?$") ~= nil
				or path:match("%.spec%.[cm]?[jt]sx?$") ~= nil
				or path:match("/__tests__/") ~= nil
		end
		return is_test_file(path)
	end
	-- neotest parses test files in a child nvim started with `-u NONE`: it
	-- gets the parsers but not nvim-treesitter's filetype→language map, so
	-- .tsx tests fail with "No parser for language typescriptreact".
	-- Register the map in the child once, before the first parse.
	local discover_positions = adapter.discover_positions
	local child_ready = false
	adapter.discover_positions = function(path)
		local sub = require("neotest.lib").subprocess
		if not child_ready and sub.enabled() then
			pcall(sub.call, "vim.treesitter.language.register", { "tsx", { "typescriptreact", "javascriptreact" } })
			child_ready = true
		end
		return discover_positions(path)
	end
	return adapter
end

return {
	"nvim-neotest/neotest",
	dependencies = {
		"nvim-neotest/nvim-nio",
		"nvim-lua/plenary.nvim",
		"nvim-treesitter/nvim-treesitter",
		"marilari88/neotest-vitest",
	},
	config = function()
		require("neotest").setup({
			adapters = {
				vitest_adapter(),
			},
			output = { open_on_run = false },
			quickfix = { open = false },
		})
	end,
	keys = {
		{ "<leader>Tn", function() require("neotest").run.run() end, desc = "test: nearest" },
		{ "<leader>Tf", function() require("neotest").run.run(vim.fn.expand("%")) end, desc = "test: file" },
		{ "<leader>Tl", function() require("neotest").run.run_last() end, desc = "test: last" },
		{ "<leader>Tw", function() require("neotest").watch.toggle(vim.fn.expand("%")) end, desc = "test: watch file" },
		{ "<leader>Ts", function() require("neotest").summary.toggle() end, desc = "test: summary" },
		{ "<leader>To", function() require("neotest").output.open({ enter = true, auto_close = true }) end, desc = "test: output" },
		{ "<leader>TO", function() require("neotest").output_panel.toggle() end, desc = "test: output panel" },
		{ "<leader>Tx", function() require("neotest").run.stop() end, desc = "test: stop" },
		{ "]T", function() require("neotest").jump.next({ status = "failed" }) end, desc = "next failed test" },
		{ "[T", function() require("neotest").jump.prev({ status = "failed" }) end, desc = "prev failed test" },
	},
}
