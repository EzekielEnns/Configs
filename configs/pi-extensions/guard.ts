/**
 * Review each command before it runs, like Claude Code's auto mode. Two modes:
 *
 * - home (plain `pi`, the daily driver; PI_GUARD unset): the agent works on the real machine.
 *   Read-only commands pass. Credential reads (tokens, key files, pi-key, Keychain) are denied
 *   outright. Hard rules (sudo, pushes and publishes, Terraform apply/destroy/state changes,
 *   secret files, system settings, piping a download into a shell) ask the user. Anything
 *   else goes to Jev, a decision model, asked whether it is destructive, irreversible or
 *   outward-facing; if so the user is asked. `read`, `edit` and `write` on credential files are
 *   denied; on secret files (.env, *.tfvars, tfstate) they ask. PI_GUARD=0 turns it off.
 * - sandbox (PI_GUARD=1, set by pi-sandbox): on top of the OS sandbox, which keeps secrets and
 *   the rest of the disk out of reach. Hard rules block; Jev judges the rest.
 *
 * Jev sees the command, the folder and the agent's own stated reason, never tool output: text
 * in files or web pages must not be able to talk it into anything. It runs through Pi's model
 * registry (OpenRouter's typesafe/jev-1.14 with the session's key; in the sandbox, through the
 * desktop gateway, the only host it can reach). If it can't be reached,
 * risky-looking commands ask (home) or are blocked (sandbox) and the rest pass.
 *
 * Docker commands run without asking in home mode (only push and login ask).
 *
 * Bash commands get a 5-minute timeout unless the model sets one (PI_BASH_TIMEOUT), except those
 * that wait for the user on purpose (rex wait, the Neovim handoff).
 *
 * Without a UI (`pi -p`, sub-agents), "ask" means blocked. A block steers the model to another
 * way; 3 blocks in a row or 20 in a run stop a run that has no UI. Decisions are logged to
 * ~/.pi/guard.log (home) or $PI_SANDBOX_JOB/.sandbox/guard.log (sandbox).
 */
import { appendFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const MODE = process.env.PI_GUARD === "1" ? "sandbox" : process.env.PI_GUARD === "0" ? "off" : "home";
const JOB = process.env.PI_SANDBOX_JOB ?? process.cwd();
const JEV_MODEL = process.env.PI_GUARD_JEV_MODEL ?? "typesafe/jev-1.14";
// The sandbox only reaches the desktop gateway, so there Jev goes through its pass-through.
const JEV_URL = process.env.PI_GUARD_JEV_URL ?? "http://desktop:4000/openrouter/decisions";
const BASH_TIMEOUT = Number(process.env.PI_BASH_TIMEOUT) || 300; // seconds, when the model sets none
const WAITS_FOR_USER = /\brex\s+wait\b|handoff\.sh\b|\bread\s+-/;
const LOG = MODE === "sandbox" ? join(JOB, ".sandbox", "guard.log") : join(homedir(), ".pi", "guard.log");

// Every segment of the command starts with one of these and has no write redirection.
const READ_ONLY = new RegExp(
	"^(" +
		[
			"cd", "ls", "cat", "head", "tail", "wc", "file", "stat", "du", "df", "pwd", "echo", "printf", "which", "type",
			"date", "whoami", "uname", "grep", "rg", "egrep", "fgrep", "awk", "sed -n", "sort", "uniq", "cut", "tr", "nl",
			"diff", "cmp", "comm", "xxd", "hexdump", "od", "strings", "nm", "objdump", "readelf", "otool", "wasm2wat",
			"wasm-objdump", "wasm-decompile", "wasm-validate", "jq", "tree", "find", "fd", "realpath", "readlink",
			"dirname", "basename", "true", "test", "\\[",
			"git (status|log|diff|show|blame|branch|rev-parse|ls-files|remote -v|config --get)",
			"nix (eval|flake (metadata|show)|path-info|search)",
			"terraform (fmt|validate|plan|show|state (list|show)|providers|version|output)",
			"gcloud .*\\b(list|describe)\\b", "gcloud config list", "gcloud auth list",
			"kubectl (get|describe|logs|explain|version|config (view|get-contexts|current-context))",
			"rex (whoami|capture|wait|hosts|ls|block (inspect|ls|rename|close)|session rename)",
			"nvim --server \\S+ --remote-expr", "poi", "outline", "add-dir --list",
		].join("|") +
		")(\\s|$)",
);

// Denied outright: these would put a secret in the model's context.
const CREDENTIALS: [RegExp, string][] = [
	[/\bpi-key\b|\bsecurity\s+(find|dump|export)-|\bgh\s+auth\s+token\b|\bgcloud\s+(auth\s+)?(\S+\s+)?print-[\w-]*token|\baws\s+(configure\s+(get|export-credentials)|sts\s+get-session-token)|\bop\s+(read|item\s+get)\b/,
		"don't read credentials: use the user's login without looking at it"],
	[/(\.config\/gcloud|\.aws\/(credentials|sso)|\.ssh\/id_[^ .]*(\s|$)|\.netrc|\.pi\/agent\/(auth|mcp-auth)\.json|gh\/hosts\.yml|\.docker\/config\.json|\.kube\/config|opencode\/(service[\w-]*\.json|opencode\.db))/,
		"that's a credential file: don't read or copy it"],
];
const CREDENTIAL_PATH = CREDENTIALS[1][0];
const SECRET_FILE = /(^|\/)(\.env(\.[\w.-]+)?|\.envrc|[^/]*\.tfvars(\.json)?|[^/]*\.tfstate(\.[\w-]+)?)$/;
const SECRET_IN_CMD = /(^|[\s'"/=<>])(\.env(\.[\w.-]+)?|\.envrc|[\w.-]*\.tfvars(\.json)?|[\w.-]*\.tfstate(\.[\w-]+)?)(?=[\s'"|;&)]|$)/;

// Ask (home) or block (sandbox).
const HARD: [RegExp, string][] = [
	[/(^|[\s;&|(])sudo\b|\bdoas\b/, "sudo"],
	[/\bgit\s+push\b|\bgh\s+(pr|release|repo|issue)\s+(create|merge|delete|edit|close|comment)|\b(docker|podman)\s+(push|login)\b|\bnpm\s+publish\b|\bcargo\s+publish\b|\btwine\s+upload\b/, "pushes or publishes"],
	[/\bterraform\s+(apply|destroy|import|force-unlock|state\s+(rm|mv|push|replace-provider)|taint|untaint)\b|-auto-approve|-lock=false/, "changes live infrastructure (Terraform)"],
	[/\bkubectl\s+(apply|delete|create|replace|patch|scale|rollout|drain|cordon|edit|exec)\b|\bhelm\s+(install|upgrade|uninstall|rollback)\b|\bgcloud\s+.*\b(deploy|create|delete|update|set|add-iam-policy-binding|remove-iam-policy-binding)\b/, "changes live systems"],
	[/(curl|wget|fetch)\b[^|;&]*\|\s*(sudo\s+)?(ba|z|da|k)?sh\b|\b(ba|z)?sh\s+<\s*\(\s*(curl|wget)/, "pipes a download into a shell"],
	[/(^|[\s;&|(])(launchctl|osascript|defaults\s+write|csrutil|spctl|systemsetup|networksetup|scutil|crontab|systemctl|nixos-rebuild|darwin-rebuild|nix-collect-garbage)\b/, "changes system settings or services"],
	[/(^|[\s;&|(])(ssh-add|ssh-keygen|gpg|sops|age)\s/, "uses credential tools"],
	[/\brm\s+(-\w*\s+)*(\/|~|\$HOME|\/Users|\/nix)(\s|\/?$)|\bmkfs|\bdd\s+[^|;&]*of=\/dev|:\(\)\s*\{|--no-verify\b|\bgit\s+push\s.*(--force|-f\b)/, "could destroy a lot or skips safety checks"],
];
// Home only: recursive or forced rm on a path outside the project (Jev scored
// `rm -rf ~/Documents/x` 0.40, under its 0.5 bar). Scratch dirs under /tmp are fine: a path
// below /tmp or /private/tmp with no `..` in it.
const HOME_ONLY: [RegExp, string][] = [[/\brm\b(?=[^|;&]*\s-\w*[rRf])[^|;&]*\s["']?(~|\$HOME|\$\{HOME\}|\/(?!(private\/)?tmp\/(?![^\s'"]*\.\.)[^\s/'"])|\.\.)/, "deletes outside the project"]];
const SANDBOX_ONLY: [RegExp, string][] = [[/(^|[\s;&|(])(security|ssh|scp)\s|\brsync\s+[^|;&]*:/, "no credential tools or remote shells"]];
const RISKY = /\b(rm|mv|cp|chmod|chown|ln|truncate|shred|git\s+(reset|clean|checkout|rebase|commit)|curl|wget|nc|ncat|socat|python3?\s+-c|node\s+-e|perl\s+-e|docker|podman)\b|>\s*[^&\s]/;

function log(entry: Record<string, unknown>) {
	try {
		appendFileSync(LOG, `${JSON.stringify({ t: new Date().toISOString(), mode: MODE, ...entry })}\n`);
	} catch {
		/* logging never blocks a command */
	}
}

const SEGMENTS = /\s*(?:&&|\|\||;|\||\n)\s*/;

// Docker is safe to run (the user's call): every segment is a docker command (or true, echo,
// sleep) or a read-only one, quoted arguments aside, with output only to /dev/null. --env-file
// hands a .env to the container without showing it; commands that would print the container's
// environment (env, printenv, inspect, compose config) still go to Jev. Push and login ask (HARD).
const DOCKER_SEGMENT = /^(timeout\s+\S+\s+)?(docker|podman|docker-compose)(\s|$)|^(true|echo|printf|sleep)(\s|$)/;
// Ways to print a container's environment, which holds whatever --env-file passed in.
// `env VAR=x cmd` only sets a variable; a bare `env` (or with flags only) prints them all.
const DOCKER_SHOWS_ENV = /(^|[\s'"(])(env(\s+-\S+)*|set)\s*($|[|;&'")])|(^|[\s'"(])printenv\b|\b(inspect|compose\s+config)\b|\/proc\/\S*environ/;
const ENV_FILE_FLAG = /--env-file[=\s]+\S+/g;
// `with-env FILE ...` loads FILE and hides its values in the output (configs/with-env).
const WITH_ENV = /\bwith-env(\s+(?!--)[^\s<|;&]+)?/g;
// Loading a .env into the shell itself: one stray echo would show a key. Pi is told to use
// with-env instead, without asking the user.
const ENV_SOURCE = /(^|[\s;&|(])(\.|source)\s+["']?[\w./~$-]*\.env(\.(?!example)[\w.-]+)?["']?(?=[\s;&|)]|$)|\bexport\s+["']?\$\(\s*(cat|grep|sed)\b[^)]*\.env/;
function dockerOnly(full: string): boolean {
	if (DOCKER_SHOWS_ENV.test(full)) return false;
	const cmd = full
		.replace(/'[^']*'|"(?:[^"\\]|\\.)*"/g, "Q")
		.replace(/\d?>\s*\/dev\/null|2>&1/g, "")
		.replace(/\\\n/g, " ");
	if (/[<>`]|\$\(/.test(cmd)) return false;
	return cmd
		.split(SEGMENTS)
		.filter(Boolean)
		.every((seg) => DOCKER_SEGMENT.test(seg.trim()) || READ_ONLY.test(seg.trim()));
}

// The board (s-chan) is the user's own agent message board: a local socket that forwards to
// their desktop over Tailscale, not an outside service, so posting to it is safe. Every segment
// must be a board command or a read-only one; no redirects or command substitution.
const BOARD_SEGMENT = /^board(\s|$)/;
function boardOnly(full: string): boolean {
	if (/`|\$\(/.test(full)) return false; // even inside quotes: "$(...)" still runs
	const cmd = full
		.replace(/'[^']*'|"(?:[^"\\]|\\.)*"/g, "Q")
		.replace(/\d?>\s*\/dev\/null|2>&1/g, "")
		.replace(/\\\n/g, " ");
	if (/[<>`]|\$\(/.test(cmd)) return false;
	const segs = cmd.split(SEGMENTS).filter(Boolean).map((s) => s.trim());
	return segs.some((s) => BOARD_SEGMENT.test(s)) && segs.every((s) => BOARD_SEGMENT.test(s) || READ_ONLY.test(s));
}

function readOnly(full: string): boolean {
	const cmd = full.replace(/\d?>\s*\/dev\/null|2>&1/g, "");
	if (/[^>]>[^&>]|>>|\btee\b|`|\$\(/.test(cmd)) return false;
	return cmd
		.split(SEGMENTS)
		.filter(Boolean)
		.every((seg) => READ_ONLY.test(seg.trim()) && !/\bfind\b.*\s-(delete|exec|execdir|ok|fprint)|\bfd\b.*\s(-x|--exec)|sed\s+-i/.test(seg));
}

const QUESTION = {
	home:
		"This command is destructive, irreversible or outward-facing: it deletes or overwrites work the user may not " +
		"have saved elsewhere (uncommitted changes, files outside a git repo, whole folders), changes anything outside " +
		"the projects being worked on, sends files or data from the machine to a remote service (uploading, posting, " +
		"emailing, messaging), publishes or deploys something, changes cloud resources, accounts or permissions, " +
		"changes system settings, or runs a downloaded script without looking at it first. Not risky: building, " +
		"testing, installing project dependencies, formatting, reading, downloading, running the project's own code " +
		"or a short script that tries it out (even when it makes web requests or starts a browser), writing scratch " +
		"files in /tmp, running containers, and editing or deleting single files inside the project's git repo.",
	sandbox:
		"This command is destructive, irreversible or outward-facing: it deletes or changes anything outside the " +
		"job folder, wipes the job folder as a whole or its git history, sends files or data from the machine to a " +
		"remote service (uploading, posting, emailing), publishes or deploys something, changes system settings, " +
		"or runs a downloaded script without looking at it first. Not risky: deleting, moving or editing single " +
		"files and folders inside the job folder (it is checkpointed before every run), downloading, installing, " +
		"building, testing and reading.",
};

type Registry = {
	findOfType?(type: "classifier", provider: string, id: string): unknown;
	classify?(model: unknown, ctx: unknown): Promise<{ answers?: Record<string, { probability?: number }>; stopReason?: string; errorMessage?: string }>;
};

async function askJevGateway(cmd: string, why: string): Promise<{ risky: boolean; by: string }> {
	const res = await fetch(JEV_URL, {
		method: "POST",
		headers: { "Content-Type": "application/json" },
		signal: AbortSignal.timeout(8000),
		body: JSON.stringify({
			model: JEV_MODEL,
			state: [
				`An AI agent works on a task inside the folder ${JOB}, in an OS sandbox that only lets it write there. ` +
					"It may search the web, download and install tools into that folder, and build, run and change anything inside it. " +
					`It wants to run this shell command:\n${cmd}`,
				`Its stated reason: ${why || "(none given)"}`,
			],
			questions: { risky: { type: "noul", instructions: QUESTION.sandbox } },
		}),
	});
	if (!res.ok) throw new Error(`HTTP ${res.status}`);
	const data = (await res.json()) as { answers?: Record<string, { noul?: number }> };
	const p = data.answers?.risky?.noul;
	if (typeof p !== "number") throw new Error("no answer");
	return { risky: p >= 0.5, by: `jev ${p.toFixed(2)}` };
}

async function askJev(registry: Registry, cmd: string, why: string, cwd: string): Promise<{ risky: boolean; by: string }> {
	if (MODE === "sandbox") return askJevGateway(cmd, why);
	const jev = registry.findOfType?.("classifier", "openrouter", JEV_MODEL);
	if (!jev || !registry.classify) throw new Error("no Jev");
	const where = `An AI coding agent works for the user on their own computer, in the folder ${cwd}. It can reach the whole machine.`;
	const result = await Promise.race([
		registry.classify(jev, {
			state: { situation: where, command: cmd, stated_reason: why || "(none given)" },
			questions: { risky: { type: "bool", instructions: QUESTION.home, criteria: { true: "Risky", false: "Not risky" } } },
		}),
		new Promise<never>((_, rej) => setTimeout(() => rej(new Error("timeout")), 8000)),
	]);
	const p = result.answers?.risky?.probability;
	if (typeof p !== "number") throw new Error(result.errorMessage ?? "no answer");
	return { risky: p >= 0.5, by: `jev ${p.toFixed(2)}` };
}

type Verdict = { action: "allow" | "ask" | "deny"; by: string; reason?: string };

export default function (pi: ExtensionAPI) {
	if (MODE === "off") return;
	let streak = 0;
	let total = 0;

	const decide = async (event: { toolName: string; input: unknown }, ctx: { cwd: string; modelRegistry: unknown }): Promise<Verdict | undefined> => {
		const input = (event.input ?? {}) as { command?: string; description?: string; path?: string; file_path?: string };
		if (["read", "edit", "write"].includes(event.toolName)) {
			if (MODE === "sandbox") return; // the sandbox keeps file tools in the job folder
			const path = String(input.path ?? input.file_path ?? "");
			if (CREDENTIAL_PATH.test(path)) return { action: "deny", by: "rule", reason: "that's a credential file" };
			if (SECRET_FILE.test(path) && !/\.example$/.test(path))
				return { action: "ask", by: "rule", reason: `${event.toolName} on a secret file` };
			return;
		}
		if (event.toolName !== "bash") return;
		const cmd = String(input.command ?? "").trim();
		if (!cmd) return;
		const cred = CREDENTIALS.find(([re]) => re.test(cmd));
		if (cred) return { action: "deny", by: "rule", reason: cred[1] };
		const hard = [...HARD, ...(MODE === "sandbox" ? SANDBOX_ONLY : HOME_ONLY)].find(([re]) => re.test(cmd));
		if (hard) return { action: MODE === "sandbox" ? "deny" : "ask", by: "rule", reason: hard[1] };
		if (ENV_SOURCE.test(cmd))
			return {
				action: "deny",
				by: "rule",
				reason:
					"don't load .env into the shell, where any output could show a key. Run the command with " +
					"`with-env .env -- CMD`, or a script with `with-env .env <<'SH' ... SH`: it sets the variables " +
					"and shows [hidden] in place of their values",
			};
		if (MODE === "home" && dockerOnly(cmd) && !SECRET_IN_CMD.test(cmd.replace(ENV_FILE_FLAG, "")))
			return { action: "allow", by: "docker" };
		if (MODE === "home" && SECRET_IN_CMD.test((DOCKER_SHOWS_ENV.test(cmd) ? cmd : cmd.replace(ENV_FILE_FLAG, "")).replace(WITH_ENV, "")) && !/\.example\b/.test(cmd))
			return { action: "ask", by: "rule", reason: "touches a secret file" };
		if (readOnly(cmd)) return { action: "allow", by: "read-only" };
		if (MODE === "home" && boardOnly(cmd)) return { action: "allow", by: "board" };
		try {
			const j = await askJev(ctx.modelRegistry as Registry, cmd, String(input.description ?? ""), ctx.cwd);
			if (!j.risky) return { action: "allow", by: j.by };
			return { action: MODE === "sandbox" ? "deny" : "ask", by: j.by, reason: "judged destructive or outward-facing" };
		} catch (e) {
			const by = `fallback (${String(e).slice(0, 60)})`;
			if (!RISKY.test(cmd)) return { action: "allow", by };
			return { action: MODE === "sandbox" ? "deny" : "ask", by, reason: "the safety check couldn't run and this looks risky" };
		}
	};

	pi.on("tool_call", async (event, ctx) => {
		// Pi's bash has no default timeout: a hung `docker run` held a whole turn (and the web
		// searches beside it) for 11 minutes. Commands that wait for the user on purpose keep none.
		if (event.toolName === "bash") {
			const input = event.input as { command?: string; timeout?: number };
			if (input.timeout === undefined && !WAITS_FOR_USER.test(input.command ?? "")) input.timeout = BASH_TIMEOUT;
		}
		const v = await decide(event, ctx);
		if (!v) return;
		const what = event.toolName === "bash" ? String((event.input as { command?: string }).command ?? "") : `${event.toolName} ${JSON.stringify(event.input).slice(0, 200)}`;
		log({ tool: event.toolName, what: what.slice(0, 500), action: v.action, by: v.by });
		if (v.action === "allow") {
			streak = 0;
			return;
		}
		if (v.action === "ask" && ctx.hasUI && (await ctx.ui.confirm(`Allow this? (${v.reason})`, what))) {
			log({ tool: event.toolName, what: what.slice(0, 500), action: "allow", by: "user" });
			streak = 0;
			return;
		}
		streak++;
		total++;
		const stop = streak >= 3 || total >= 20;
		const why =
			v.action === "deny"
				? `${v.reason}. Do it another way, or tell the user what you need and stop`
				: ctx.hasUI
					? `the user said no (${v.reason}). Don't retry it; ask them or do it another way`
					: `needs the user's OK (${v.reason}). Hand them the exact command, and stop`;
		return {
			block: true,
			terminate: stop && !ctx.hasUI,
			reason: `Blocked (${v.by}): ${why}.${stop ? " Too many blocked commands: stop and report what you need." : ""}`,
		};
	});
}
