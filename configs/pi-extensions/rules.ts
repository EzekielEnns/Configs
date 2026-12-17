/**
 * Project rules before the first edit. Pi puts a repo's AGENTS.md (or CLAUDE.md) in context,
 * but many keep their actual rules in files it only links to (docs/rules/naming.md and so on),
 * and the model rarely opens them before editing. So the first edit or write in such a repo is
 * held back once, and the rules come back in its place: the model reads them and retries.
 *
 * Rule files are links in the AGENTS.md or CLAUDE.md files between the edited file and its git
 * root that point to a .md file inside a folder named `rules`. They're shown again after a
 * compaction, which drops them from context. PI_RULES=0 turns this off.
 */
import { existsSync, readFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const CAP = 16000; // chars of rules to show at once

function gitRoot(dir: string): string | undefined {
	for (let d = dir; ; d = dirname(d)) {
		if (existsSync(join(d, ".git"))) return d;
		if (dirname(d) === d) return undefined;
	}
}

/** The rule files the edited file falls under, in the order its AGENTS.md lists them. */
function ruleFiles(file: string): { root: string; files: string[] } | undefined {
	const root = gitRoot(dirname(file));
	if (!root) return undefined;
	const files: string[] = [];
	for (let d = dirname(file); d.startsWith(root); d = dirname(d)) {
		for (const name of ["AGENTS.md", "CLAUDE.md"]) {
			const doc = join(d, name);
			if (!existsSync(doc)) continue;
			const text = readFileSync(doc, "utf8");
			for (const m of text.matchAll(/\]\(([^)\s#]+\.md)\)|`([^`\s]+\/rules\/[^`\s]+\.md)`/g)) {
				const p = resolve(d, m[1] ?? m[2]);
				if (/\/rules\//.test(p) && p.startsWith(root) && existsSync(p) && !files.includes(p)) files.push(p);
			}
		}
		if (d === root) break;
	}
	return files.length ? { root, files } : undefined;
}

export default function (pi: ExtensionAPI) {
	if (process.env.PI_RULES === "0") return;
	const shown = new Set<string>();

	pi.on("session_compact", () => shown.clear());

	pi.on("tool_call", (event, ctx) => {
		const input = (event.input ?? {}) as { path?: string; file_path?: string };
		const raw = String(input.path ?? input.file_path ?? "");
		if (!raw) return;
		const file = resolve(ctx.cwd, raw.replace(/^~(?=\/)/, process.env.HOME ?? "~"));
		if (event.toolName === "read") shown.add(file); // a rule file it opened itself
		if (event.toolName !== "edit" && event.toolName !== "write") return;
		const found = ruleFiles(file);
		if (!found) return;
		const fresh = found.files.filter((f) => !shown.has(f));
		if (!fresh.length) return;
		for (const f of fresh) shown.add(f);
		let body = "";
		for (const f of fresh) {
			const part = `### ${relative(found.root, f)}\n\n${readFileSync(f, "utf8").trim()}\n\n`;
			if (body.length + part.length > CAP) {
				body += `(More rule files not shown: read ${fresh.slice(fresh.indexOf(f)).map((x) => relative(found.root, x)).join(", ")} before editing what they cover.)\n`;
				break;
			}
			body += part;
		}
		return {
			block: true,
			reason:
				`Not applied yet: this repo has rules for its code, and this is your first edit here. Read them, make ` +
				`this edit follow the ones that cover ${relative(found.root, file)}, then retry it. ` +
				`They apply to every later edit too.\n\n${body}`,
		};
	});
}
