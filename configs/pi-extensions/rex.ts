/**
 * Pi in Rex, like Claude Code there. Outside Rex ($REX_BLOCK unset) it does nothing.
 *
 * - Context: what `rex __internal session-start --agent pi` prints (the pane, how to use rex,
 *   naming the session) goes at the end of the system prompt, read once per session.
 * - Code links: the model writes line references as nvim-open:// markdown links, which open
 *   the file at that line in the Neovim in this tab (configs/nvim-open).
 * - Turn timer: the pane's label shows "⏱ 1:12" while a run goes, then "✓ 1:34 · $0.004" (✗
 *   when it failed or was stopped). The old label comes back when Pi exits. PI_REX_TIMER=0 off.
 */
import { execFile, execFileSync } from "node:child_process";
import { hostname } from "node:os";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const BLOCK = process.env.REX_BLOCK;
const SESSION = process.env.REX_SESSION;
const TIMER = process.env.PI_REX_TIMER !== "0";

const clock = (ms: number) => {
	const s = Math.floor(ms / 1000);
	const h = Math.floor(s / 3600);
	const m = Math.floor((s % 3600) / 60);
	const ss = String(s % 60).padStart(2, "0");
	return h ? `${h}:${String(m).padStart(2, "0")}:${ss}` : `${m}:${ss}`;
};
const usd = (n: number) => (n < 1 ? `$${n.toFixed(3)}` : `$${n.toFixed(2)}`);

function rexContext(): string {
	try {
		return execFileSync("rex", ["__internal", "session-start", "--agent", "pi"], {
			encoding: "utf8",
			timeout: 5000,
			stdio: ["ignore", "pipe", "ignore"],
		}).trim();
	} catch {
		return "";
	}
}

function linksNote(): string {
	const base =
		`nvim-open://open?host=${encodeURIComponent(hostname().split(".")[0])}` +
		`&session=${encodeURIComponent(SESSION ?? "")}&block=${encodeURIComponent(BLOCK ?? "")}`;
	return (
		"# Code links\n" +
		"The user reads your replies in a terminal that opens nvim-open:// links in their editor. When you point at " +
		"a specific line of a file, write it as a markdown link with the path and line as its text and this target, " +
		"adding the line and the absolute path (spaces as %20):\n" +
		`[src/app.ts:42](${base}&line=42&file=/abs/path/src/app.ts)\n` +
		"Plain paths are fine for whole files or long lists of files."
	);
}

function currentLabel(): string | undefined {
	try {
		const out = execFileSync("rex", ["block", "inspect", BLOCK!], { encoding: "utf8", timeout: 3000 });
		const line = out.split("\n").find((l) => l.startsWith("label:"));
		return line?.slice(6).trim() || undefined;
	} catch {
		return undefined;
	}
}

let renaming = false;
function setLabel(text: string) {
	if (renaming) return; // a slow rex call: skip this tick rather than queue them up
	renaming = true;
	execFile("rex", ["block", "rename", BLOCK!, text], { timeout: 3000 }, () => (renaming = false));
}

export default function (pi: ExtensionAPI) {
	if (!BLOCK) return;
	let extra: string | undefined;
	let oldLabel: string | undefined;
	let started = 0;
	let tick: ReturnType<typeof setInterval> | undefined;

	pi.on("session_start", () => {
		extra = [rexContext(), linksNote()].filter(Boolean).join("\n\n");
		if (TIMER && oldLabel === undefined) oldLabel = currentLabel() ?? "";
	});
	pi.on("before_agent_start", (event) => {
		if (!extra) return;
		return { systemPrompt: `${event.systemPrompt}\n\n${extra}` };
	});

	if (!TIMER) return;
	// One timed run from the first agent_start until Pi settles: automatic retries, compaction
	// and queued follow-ups start new agent runs, which shouldn't reset the clock.
	let cost = 0;
	let lastStop: string | undefined;
	let waiting = false;
	pi.on("agent_start", () => {
		if (started) return;
		started = Date.now();
		cost = 0;
		lastStop = undefined;
		setLabel("⏱ 0:00");
		clearInterval(tick);
		tick = setInterval(() => {
			if (!waiting) setLabel(`⏱ ${clock(Date.now() - started)}`);
		}, 1000);
		tick.unref?.();
	});
	pi.on("agent_end", (event) => {
		type Msg = { role?: string; stopReason?: string; usage?: { cost?: { total?: number } } };
		const msgs = event.messages as Msg[];
		cost += msgs.reduce((s, m) => s + (m.role === "assistant" ? (m.usage?.cost?.total ?? 0) : 0), 0);
		lastStop = [...msgs].reverse().find((m) => m.role === "assistant")?.stopReason ?? lastStop;
	});
	// A question from an extension (the guard asking to allow a command): say so in the label.
	pi.on("ui_prompt_start", () => {
		if (!started) return;
		waiting = true;
		renaming = false;
		setLabel(`? ${clock(Date.now() - started)} waiting for you`);
	});
	pi.on("ui_prompt_end", () => {
		waiting = false;
	});
	pi.on("agent_settled", (event) => {
		clearInterval(tick);
		tick = undefined;
		waiting = false;
		if (!started) return;
		const failed = event.aborted || lastStop === "error" || lastStop === "aborted";
		renaming = false;
		setLabel(`${failed ? "✗" : "✓"} ${clock(Date.now() - started)}${cost > 0 ? ` · ${usd(cost)}` : ""}`);
		started = 0;
	});
	pi.on("session_shutdown", () => {
		clearInterval(tick);
		if (oldLabel === undefined) return;
		try {
			execFileSync("rex", ["block", "rename", BLOCK, oldLabel], { timeout: 3000 });
		} catch {
			// the pane may be gone already
		}
	});
}
