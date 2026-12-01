-- Rewrites TypeScript's diagnostics into plain English ("Type X is missing
-- property y" → what you actually did wrong). Hooks the publishDiagnostics
-- handler, so it works with every TS server here: tsc (TS 7) and
-- typescript-tools.
return {
	"dmmulroy/ts-error-translator.nvim",
	ft = { "typescript", "typescriptreact", "javascript", "javascriptreact" },
	opts = {
		servers = { "tsc", "typescript-tools", "ts_ls", "tsgo", "vtsls" },
	},
}
