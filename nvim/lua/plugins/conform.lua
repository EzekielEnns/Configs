-- Vite+ projects format with oxfmt through `vp fmt` (it reads the fmt block
-- and ignore list in vite.config.ts); everything else keeps the old chain.
-- `otherwise` is what runs outside a Vite+ project ({} = LSP fallback).
local function vp_or(otherwise)
	return function(bufnr)
		if require("jsproject").vp_root(bufnr) then
			return { "vp_fmt" }
		end
		return otherwise
	end
end

return {
	"stevearc/conform.nvim",
	opts = {
		formatters_by_ft = {
			python = {
				"ruff_fix",
				"ruff_format",
				"ruff_organize_imports",
			},
			lua = { "stylua" },
			javascript = vp_or({
				"prettierd",
				"prettier",
				"eslint_d", --[[ stop_after_first = true ]]
			}),
			typescript = vp_or({
				"prettierd",
				"prettier",
				"eslint_d",--[[ stop_after_first = true ]]
			}),
			typescriptreact = vp_or({ "prettierd", "prettier", "eslint_d", stop_after_first = true }),
			javascriptreact = vp_or({ "prettierd", "prettier", "eslint_d", stop_after_first = true }),
			css = vp_or({}),
			json = vp_or({}),
			jsonc = vp_or({}),
			yaml = vp_or({}),
			markdown = vp_or({}),
			html = vp_or({}),
			proto = { "buf" },
			rust = { "rustfmt" },
			-- `golangci-lint fmt --stdin`: runs whatever formatters.enable lists in
			-- the nearest .golangci.yml (falls back to ~/.golangci.yml from
			-- configs/files.nix, which enables gofumpt + goimports).
			go = { "golangci-lint" },
			nix = { "alejandra", "nixfmt", "nixpkgs_fmt" },
		},
		format_on_save = {
			timeout_ms = 500,
			lsp_format = "fallback",
		},
		formatters = {
			vp_fmt = {
				command = "vp",
				args = { "fmt", "--stdin-filepath=$FILENAME" },
				stdin = true,
				cwd = function(_, ctx)
					return require("jsproject").vp_root(ctx.buf)
				end,
			},
			rustfmt = {},
			["golangci-lint"] = {
				-- run from the project root so config discovery starts there.
				-- Resolved lazily: the spec is read before conform is loaded.
				cwd = function(self, ctx)
					return require("conform.util").root_file({
						".golangci.yml",
						".golangci.yaml",
						".golangci.toml",
						".golangci.json",
						"go.mod",
					})(self, ctx)
				end,
			},
			alejandra = {
				stdin = false,
			},
			nixfmt = {
				stdin = true,
			},
			nixpkgs_fmt = {
				stdin = true,
			},
		},
	},
}
