-- What kind of JS/TS project a buffer lives in, so the LSP and formatter
-- picks match the project instead of one global setup:
--   * TypeScript 7 (native) has no tsserver.js, so typescript-tools can't run;
--     its own `tsc --lsp --stdio` takes over (lspconfig.lua, typescript-tools.lua).
--   * Vite+ projects (`vp`) format with oxfmt and lint with oxlint through
--     `vp`, which reads the fmt/lint blocks in vite.config.ts. Standalone
--     oxlint/oxfmt don't read that file, so they'd run the wrong rules.
local M = {}

local tsc_major = {} ---@type table<string, boolean>

--- The nearest node_modules/.bin/tsc if it is TypeScript 7 or newer.
--- Stops at the first tsc found walking up, so a package pinned to TS 5 inside
--- a TS 7 monorepo keeps typescript-tools.
---@return string?
function M.tsc7(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	if name == "" or not name:find("^/") then
		return nil
	end
	for dir in vim.fs.parents(name) do
		local bin = dir .. "/node_modules/.bin/tsc"
		if vim.uv.fs_stat(bin) then
			if tsc_major[bin] == nil then
				local out = vim.system({ bin, "--version" }, { text = true }):wait()
				local v = vim.version.parse(out.stdout or "")
				tsc_major[bin] = out.code == 0 and v ~= nil and v.major >= 7
			end
			return tsc_major[bin] and bin or nil
		end
	end
	return nil
end

local lockfiles = { "pnpm-lock.yaml", "package-lock.json", "yarn.lock", "bun.lock", "bun.lockb" }

--- The project root (nearest lockfile, else .git).
---@param source integer|string a buffer number or a path
---@return string?
function M.root(source)
	return vim.fs.root(source, { lockfiles, { ".git" } })
end

--- The project root if it uses Vite+ (has node_modules/.bin/vp), else nil.
---@param source integer|string a buffer number or a path
---@return string?
function M.vp_root(source)
	local root = M.root(source)
	if root and vim.uv.fs_stat(root .. "/node_modules/.bin/vp") then
		return root
	end
	return nil
end

return M
