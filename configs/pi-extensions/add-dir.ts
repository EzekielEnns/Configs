/**
 * `/add-dir DIR`: bring another folder into the session, instantly (no model turn).
 *
 * Pi has no project fence (its tools already reach any path), so this only tells the model
 * the folder matters: its path, git branch and its own instructions (AGENTS.md or CLAUDE.md)
 * go into the conversation as context for the next message.
 *
 * DIR is a path (Tab completes folders) or words zoxide knows ("/add-dir configs"); Tab on
 * words lists zoxide's best matches.
 */
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const MAX_INSTRUCTIONS = 8000;
const home = homedir();
const tilde = (p: string) => (p === home || p.startsWith(`${home}/`) ? `~${p.slice(home.length)}` : p);
const expand = (p: string) => (p === "~" || p.startsWith("~/") ? join(home, p.slice(1)) : p);
const isDir = (p: string) => {
	try {
		return statSync(p).isDirectory();
	} catch {
		return false;
	}
};

function zoxide(args: string[]): string[] {
	try {
		return execFileSync("zoxide", args, { encoding: "utf8", timeout: 2000, stdio: ["ignore", "pipe", "ignore"] })
			.split("\n")
			.filter(Boolean);
	} catch {
		return [];
	}
}

function looksLikePath(s: string) {
	return /^[~./]/.test(s);
}

function complete(prefix: string) {
	const arg = prefix.trimStart();
	if (looksLikePath(arg)) {
		const full = expand(arg);
		const base = full.endsWith("/") ? full : dirname(full);
		const stem = full.endsWith("/") ? "" : basename(full);
		try {
			return readdirSync(base, { withFileTypes: true })
				.filter((d) => d.isDirectory() && d.name.startsWith(stem) && (stem.startsWith(".") || !d.name.startsWith(".")))
				.slice(0, 30)
				.map((d) => {
					const p = join(base, d.name);
					const shown = arg.startsWith("~") ? tilde(p) : p;
					return { value: `${shown}/`, label: `${d.name}/` };
				});
		} catch {
			return null;
		}
	}
	const words = arg.split(/\s+/).filter(Boolean);
	return zoxide(["query", "-l", "--", ...words])
		.slice(0, 15)
		.map((p) => ({ value: tilde(p), label: tilde(p) }));
}

function resolveDir(arg: string, cwd: string): string | undefined {
	const p = resolve(cwd, expand(arg));
	if (isDir(p)) return p;
	const hit = zoxide(["query", "--", ...arg.split(/\s+/).filter(Boolean)])[0];
	return hit && isDir(hit) ? hit : undefined;
}

function git(dir: string, args: string[]): string {
	try {
		return execFileSync("git", ["-C", dir, ...args], { encoding: "utf8", timeout: 3000, stdio: ["ignore", "pipe", "ignore"] }).trim();
	} catch {
		return "";
	}
}

export default function (pi: ExtensionAPI) {
	pi.registerCommand("add-dir", {
		description: "Bring another folder into this session (path, or words zoxide knows)",
		getArgumentCompletions: complete,
		handler: async (args, ctx) => {
			const arg = args.trim();
			if (!arg) {
				ctx.ui.notify("Usage: /add-dir PATH or /add-dir WORDS (Tab completes)", "info");
				return;
			}
			const dir = resolveDir(arg, ctx.cwd);
			if (!dir) {
				ctx.ui.notify(`No folder found for "${arg}"`, "error");
				return;
			}
			const root = git(dir, ["rev-parse", "--show-toplevel"]) || dir;
			const branch = git(dir, ["branch", "--show-current"]);
			const file = ["AGENTS.md", "CLAUDE.md"].map((f) => join(root, f)).find(existsSync);
			let text = `The user added a folder to this session: ${dir}` + (branch ? ` (git branch ${branch})` : "") + ".";
			text += " Work in it by absolute path when the task involves it.";
			if (file) {
				let body = readFileSync(file, "utf8");
				if (body.length > MAX_INSTRUCTIONS) body = `${body.slice(0, MAX_INSTRUCTIONS)}\n…(cut; read ${file} for the rest)`;
				text += `\n\nIts instructions (${file}):\n\n${body}`;
			}
			pi.sendMessage({ customType: "add-dir", content: text, display: true }, { deliverAs: "nextTurn" });
			ctx.ui.notify(`Added ${tilde(dir)}${file ? ` with its ${basename(file)}` : ""}`, "info");
		},
	});
}
