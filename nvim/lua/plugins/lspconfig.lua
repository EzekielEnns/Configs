--https://github.com/neovim/nvim-lspconfig/blob/master/doc/configs.md
return {
	"neovim/nvim-lspconfig",
	event = { "BufReadPre", "BufNewFile" },
	dependencies = {
		"ray-x/lsp_signature.nvim",
		"hoffs/omnisharp-extended-lsp.nvim",
	},
	priority = 1000,
	config = function()
		vim.diagnostic.config({
			virtual_text = true,
			signs = {
				text = {
					[vim.diagnostic.severity.ERROR] = "!",
					[vim.diagnostic.severity.WARN] = "?",
					[vim.diagnostic.severity.INFO] = "i",
					[vim.diagnostic.severity.HINT] = "*",
				},
			},
		})
		vim.lsp.log.set_level("OFF")
		local lsp_attach_group = vim.api.nvim_create_augroup("user_lsp_attach", { clear = true })
		vim.api.nvim_create_autocmd("LspAttach", {
			group = lsp_attach_group,
			desc = "LSP actions",
			callback = function(args)
				local bufnr = args.buf
				-- Servers only understand file:// URIs; detach from plugin buffers
				-- (diffview://, fugitive://, oil://, …) instead of letting every
				-- request come back as a ParseError.
				if not vim.uri_from_bufnr(bufnr):find("^file://") then
					vim.schedule(function()
						if vim.api.nvim_buf_is_valid(bufnr) then
							vim.lsp.buf_detach_client(bufnr, args.data.client_id)
						end
					end)
					return
				end
				vim.keymap.set("n", "gd", "<cmd>lua vim.lsp.buf.definition()<cr>", { buffer = bufnr })
				require("lsp_signature").on_attach({
					bind = true,
					hint_enable = true,
					toggle_key = "<M-f>",
					floating_window = false,
					handler_opts = {
						border = "shadow",
					},
				}, bufnr)
			end,
		})

		-- Language servers
		vim.lsp.config("lua_ls", {
			on_init = function(client)
				if client.workspace_folders then
					local path = client.workspace_folders[1].name
					if
						path ~= vim.fn.stdpath("config")
						and (vim.uv.fs_stat(path .. "/.luarc.json") or vim.uv.fs_stat(path .. "/.luarc.jsonc"))
					then
						return
					end
				end

				client.config.settings.Lua = vim.tbl_deep_extend("force", client.config.settings.Lua, {
					runtime = {
						-- Tell the language server which version of Lua you're using (most
						-- likely LuaJIT in the case of Neovim)
						version = "LuaJIT",
						-- Tell the language server how to find Lua modules same way as Neovim
						-- (see `:h lua-module-load`)
						path = {
							"lua/?.lua",
							"lua/?/init.lua",
						},
					},
					-- Make the server aware of Neovim runtime files
					workspace = {
						checkThirdParty = false,
						library = {
							vim.env.VIMRUNTIME,
							-- Depending on the usage, you might want to add additional paths
							-- here.
							-- '${3rd}/luv/library'
							-- '${3rd}/busted/library'
						},
						-- Or pull in all of 'runtimepath'.
						-- NOTE: this is a lot slower and will cause issues when working on
						-- your own configuration.
						-- See https://github.com/neovim/nvim-lspconfig/issues/3189
						-- library = {
						--   vim.api.nvim_get_runtime_file('', true),
						-- }
					},
				})
			end,
			settings = {
				Lua = {},
			},
		})

		-- EFM for eslint (only where an eslint config exists) and `vp lint`
		-- (Vite+ projects). Each tool runs only when its marker is found.
		local eslint = {
			lintCommand = "eslint_d -f visualstudio --stdin --stdin-filename ${INPUT}",
			lintStdin = true,
			lintFormats = { "%f(%l,%c): %m" },
			lintIgnoreExitCode = true,
			formatCommand = "eslint_d --fix-to-stdout --stdin --stdin-filename ${INPUT}",
			formatStdin = true,
			requireMarker = true,
			rootMarkers = {
				"eslint.config.js",
				"eslint.config.mjs",
				"eslint.config.cjs",
				"eslint.config.ts",
				".eslintrc",
				".eslintrc.js",
				".eslintrc.cjs",
				".eslintrc.json",
			},
		}
		-- oxlint through `vp`, so the project's lint block in vite.config.ts
		-- (JS plugins, custom rules) applies; `oxlint --lsp` alone ignores it.
		-- Lints the saved file, so diagnostics refresh on open and on save.
		-- The filename is left out of the formats: vp prints it relative to its
		-- cwd, and efm assigns unnamed entries to the current buffer.
		-- efm only matches plain file names as markers, so the marker is
		-- vite.config.ts and the command itself skips projects that don't
		-- install vite-plus (plain Vite repos keep eslint only).
		local vp_lint = {
			lintSource = "vp lint",
			lintCommand = "test -x node_modules/.bin/vp && vp lint --format=unix ${INPUT}",
			lintStdin = false,
			lintAfterOpen = true,
			lintOnSave = true,
			lintIgnoreExitCode = true,
			lintFormats = {
				"%.%#:%l:%c: %m [%trror/%.%#]",
				"%.%#:%l:%c: %m [%tarning/%.%#]",
			},
			requireMarker = true,
			rootMarkers = { "vite.config.ts", "vite.config.js", "vite.config.mts" },
		}
		local js_linters = { eslint, vp_lint }

		vim.lsp.config("efm", {
			init_options = { documentFormatting = true, codeAction = true },
			filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
			settings = {
				languages = {
					javascript = js_linters,
					javascriptreact = js_linters,
					typescript = js_linters,
					typescriptreact = js_linters,
				},
			},
		})

		-- TypeScript 7 (native) serves LSP itself: `tsc --lsp --stdio`. Only for
		-- buffers whose nearest node_modules/.bin/tsc is 7+ (see jsproject.lua);
		-- everything else keeps typescript-tools. One server per project root,
		-- run from the binary found next to the first file opened there.
		local tsc_bins = {} ---@type table<string, string>
		vim.lsp.config("tsc", {
			cmd = function(dispatchers, config)
				local bin = tsc_bins[(config or {}).root_dir] or "tsc"
				return vim.lsp.rpc.start({ bin, "--lsp", "--stdio" }, dispatchers)
			end,
			root_dir = function(bufnr, on_dir)
				local js = require("jsproject")
				local bin = js.tsc7(bufnr)
				local root = bin and js.root(bufnr)
				if not root then
					return
				end
				tsc_bins[root] = tsc_bins[root] or bin
				on_dir(root)
			end,
		})
		local home = vim.uv.os_homedir()
		local roslyn = home
			.. "/.local/share/roslyn-ls/content/LanguageServer/neutral/Microsoft.CodeAnalysis.LanguageServer.dll"
		vim.env.DOTNET_ROOT = home .. "/.dotnet/x64"
		local logdir = vim.fs.joinpath(vim.uv.os_tmpdir(), "roslyn_ls", "logs")
		vim.fn.mkdir(logdir, "p")
		vim.lsp.config("roslyn_ls", {
			cmd = {
				"dotnet",
				roslyn,
				"--logLevel",
				"Information",
				"--extensionLogDirectory",
				logdir,
				"--stdio",
			},

			settings = {
				["csharp|background_analysis"] = {
					dotnet_compiler_diagnostics_scope = "openFiles",
					dotnet_analyzer_diagnostics_scope = "openFiles",
				},
			},
			-- on_init = function(client)
			-- 	local selected_file_for_init = find_csproj_or_sln()
			-- 	local uri = vim.uri_from_fname(selected_file_for_init)
			-- 	if selected_file_for_init:match("%.slnx?$") then
			-- 		client:notify("solution/open", { solution = uri })
			-- 	elseif selected_file_for_init:match("%.csproj$") then
			-- 		client:notify("project/open", { projects = { uri } })
			-- 	end
			-- end,
			handlers = {
				["workspace/_roslyn_projectNeedsRestore"] = function(err, params, ctx, _)
					-- run restores fire-and-forget
					local function find_proj(dir)
						return vim.fs.find({ "*.sln", "*.csproj" }, { path = dir, upward = true })[1]
					end
					local seen = {}
					for _, p in ipairs(params.paths or {}) do
						local target = find_proj(p) or find_proj(vim.fs.dirname(p))
						if target and not seen[target] then
							seen[target] = true
							vim.fn.jobstart({ "dotnet", "restore", target }, { detach = true })
						end
					end
					-- IMPORTANT: reply to the server so Neovim doesn't error
					return vim.NIL -- sends JSON null as the result
				end,
			},
		})

		-- shared capabilities (fixes offsetEncoding conflict)
		local capabilities = vim.lsp.protocol.make_client_capabilities()
		capabilities.offsetEncoding = { "utf-16" }

		vim.lsp.config("ruff", {
			capabilities = capabilities,
			init_options = {
				settings = {
					-- OPTIONAL: disable hover so basedpyright handles it
					hover = {
						enabled = false,
					},
				},
			},
		})

		vim.lsp.enable("roslyn_ls")

		vim.lsp.config("tailwindcss", {
			settings = {
				tailwindCSS = {
					experimental = {
						classRegex = {
							{ "cva\\(((?:[^()]|\\([^()]*\\))*)\\)", "[\"'`]([^\"'`]*).*?[\"'`]" },
							{ "cx\\(((?:[^()]|\\([^()]*\\))*)\\)", "[\"'`]([^\"'`]*).*?[\"'`]" },
							{ "cn\\(((?:[^()]|\\([^()]*\\))*)\\)", "[\"'`]([^\"'`]*).*?[\"'`]" },
							"tw`([^`]*)",
						},
					},
				},
			},
			filetypes = {
				"html",
				"css",
				"javascript",
				"javascriptreact",
				"typescript",
				"typescriptreact",
				"svelte",
				"vue",
				"mdx",
			},
		})

		vim.lsp.config("basedpyright", {
			settings = {
				basedpyright = {
					analysis = {
						typeCheckingMode = "basic",
						useLibraryCodeForTypes = true,
						autoSearchPaths = true,
						diagnosticSeverityOverrides = {
							reportMissingTypeStubs = "none",
							reportUnknownMemberType = "none",
							reportUnknownArgumentType = "none",
							reportUnknownVariableType = "none",
							reportUnknownParameterType = "none",
							reportMissingParameterType = "none",
							reportUntypedFunctionDecl = "none",
							reportGeneralTypeIssues = "warning",
						},
					},
				},
			},
		})

		vim.lsp.config("mdx_analyzer", {
			filetypes = { "mdx" },
		})

		-- Go: gopls does formatting/imports/analysis, golangci-lint-langserver
		-- wraps `golangci-lint run` and publishes its findings as diagnostics
		-- (so they land in <leader>d, Trouble and the sign column like any
		-- other LSP). Per-project rules go in .golangci.yml; without one the
		-- "standard" preset runs. Binaries: modules/nvim.nix (NixOS) or brew +
		-- `go-tools-install` (macOS).
		vim.lsp.config("gopls", {
			settings = {
				gopls = {
					gofumpt = true,
					staticcheck = true,
					usePlaceholders = true,
					semanticTokens = true,
					vulncheck = "Imports",
					analyses = {
						unusedparams = true,
						unusedwrite = true,
						unusedvariable = true,
						nilness = true,
						shadow = true,
						useany = true,
					},
					hints = {
						assignVariableTypes = true,
						compositeLiteralFields = true,
						constantValues = true,
						functionTypeParameters = true,
						parameterNames = true,
						rangeVariableTypes = true,
					},
					codelenses = {
						generate = true,
						gc_details = true,
						test = true,
						tidy = true,
						upgrade_dependency = true,
						run_govulncheck = true,
					},
				},
			},
		})

		vim.lsp.enable({
			"gdscript",
			"gopls",
			"golangci_lint_ls",
			"terraformls",
			"efm",
			"tsc",
			"buf_ls",
			"prismals",
			"glsl_analyzer",
			"lua_ls",
			"rust_analyzer",
			"cssls",
			"html",
			"eslint",
			"jsonls",
			"tailwindcss",
			"basedpyright",
			"ruff",
			"mdx_analyzer",
		})
	end,
}
