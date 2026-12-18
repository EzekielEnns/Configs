/**
 * The footer's context figure counts toward this model's compaction point, not its whole window.
 * Pi's footer shows 4.8%/1.0M for DeepSeek, but it compacts at 256K (compaction.modelOverrides,
 * set per model by compactAt in agents.nix), so that figure hid the number that matters. This
 * swaps in Pi's own footer component, given a view of the session whose context usage is
 * measured against the compaction point: 19%/262K (auto). Everything else on it is unchanged.
 * PI_COMPACT_FOOTER=0 keeps Pi's footer.
 */
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { type ExtensionAPI, FooterComponent } from "@earendil-works/pi-coding-agent";

type Model = { provider: string; id: string; contextWindow?: number };
type Usage = { tokens: number | null; contextWindow: number; percent: number | null };

const SETTINGS = join(process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent"), "settings.json");
const DEFAULT_RESERVE = 16384; // Pi's own default

function reserveFor(model: Model): number {
	try {
		const c = JSON.parse(readFileSync(SETTINGS, "utf8")).compaction ?? {};
		return c.modelOverrides?.[`${model.provider}/${model.id}`]?.reserveTokens ?? c.reserveTokens ?? DEFAULT_RESERVE;
	} catch {
		return DEFAULT_RESERVE;
	}
}

export default function (pi: ExtensionAPI) {
	if (process.env.PI_COMPACT_FOOTER === "0") return;
	// Settings are read once per model, not on every frame.
	const reserves = new Map<string, number>();
	const compactAt = (model: Model, window: number) => {
		const key = `${model.provider}/${model.id}`;
		if (!reserves.has(key)) reserves.set(key, reserveFor(model));
		const at = window - (reserves.get(key) ?? DEFAULT_RESERVE);
		return at > 0 ? at : window;
	};

	pi.on("session_start", (_e, ctx) => {
		ctx.ui.setFooter((_tui, _theme, footerData) => {
			// What FooterComponent reads from the session, from this extension's context.
			const view = {
				get sessionManager() {
					return ctx.sessionManager;
				},
				get model() {
					return ctx.model;
				},
				routedModel: undefined,
				get state() {
					return { model: ctx.model, thinkingLevel: pi.getThinkingLevel() };
				},
				modelRuntime: { isUsingSubscription: () => false },
				getContextUsage(): Usage | undefined {
					const u = ctx.getContextUsage() as Usage | undefined;
					const model = ctx.model as Model | undefined;
					if (!u || !model) return u;
					const at = compactAt(model, u.contextWindow);
					return { tokens: u.tokens, contextWindow: at, percent: u.tokens == null ? null : (100 * u.tokens) / at };
				},
			};
			// biome-ignore lint/suspicious/noExplicitAny: FooterComponent wants the whole AgentSession
			return new FooterComponent(view as any, footerData);
		});
	});
}
