/**
 * Search providers, tried in order until one returns results:
 *   gateway:<tool>  LiteLLM's /v1/search/<tool> on the desktop (Brave, SearXNG, ...); API
 *                   keys stay in the desktop's secrets.env, never on this machine
 *   searxng         SearXNG directly, with its engines pinned (Yahoo answers from a home IP)
 *   brave           Brave's API directly: $BRAVE_SEARCH_API_KEY (pi-sandbox passes a project's
 *                   own key in), else `pi-key brave` (the work or personal key)
 * The order comes from $PI_SEARCH_CHAIN (comma-separated) or ~/.pi/searxng.json `searchChain`.
 */
import { piKey } from "./key.js";
import { runStep } from "./step.js";

export interface Result {
	title: string;
	url: string;
	snippet: string;
	date?: string;
	source: string;
}

export interface SearchConfig {
	searxngUrl: string;
	searxngEngines?: string;
	gatewayUrl?: string;
	searchChain?: string[];
}

const BUDGET_MS = 15_000;
const clean = (s: unknown) => String(s ?? "").replace(/\s+/g, " ").trim();

async function gateway(cfg: SearchConfig, tool: string, query: string, max: number, signal: AbortSignal): Promise<Result[]> {
	if (!cfg.gatewayUrl) throw new Error("no gatewayUrl");
	const res = await fetch(`${cfg.gatewayUrl}/v1/search/${tool}`, {
		method: "POST",
		signal,
		headers: { "Content-Type": "application/json", Authorization: "Bearer local" },
		body: JSON.stringify({ query, max_results: max }),
	});
	if (!res.ok) throw new Error(`gateway ${tool}: HTTP ${res.status}`);
	const data: any = await res.json();
	return (data.results ?? []).map((r: any) => ({
		title: clean(r.title) || "Untitled",
		url: String(r.url),
		snippet: clean(r.snippet),
		date: r.date ? String(r.date).slice(0, 10) : undefined,
		source: tool,
	}));
}

async function brave(query: string, max: number, signal: AbortSignal): Promise<Result[]> {
	const key = process.env.BRAVE_SEARCH_API_KEY ?? piKey("brave");
	if (!key) throw new Error("no Brave key (BRAVE_SEARCH_API_KEY or pi-key brave)");
	const url = new URL("https://api.search.brave.com/res/v1/web/search");
	url.searchParams.set("q", query);
	url.searchParams.set("count", String(Math.min(max, 20)));
	const get = () => fetch(url, { signal, headers: { Accept: "application/json", "X-Subscription-Token": key } });
	let res = await get();
	// Brave's plan allows about one request a second; parallel searches get a 429. Wait, retry once.
	if (res.status === 429) {
		await new Promise((r) => setTimeout(r, 1100 + Math.random() * 400));
		res = await get();
	}
	if (!res.ok) throw new Error(`Brave: HTTP ${res.status}`);
	const data: any = await res.json();
	const strip = (s: unknown) => clean(String(s ?? "").replace(/<[^>]+>/g, ""));
	return (data.web?.results ?? []).slice(0, max).map((r: any) => ({
		title: strip(r.title) || "Untitled",
		url: String(r.url),
		snippet: strip(r.description),
		date: r.page_age ? String(r.page_age).slice(0, 10) : undefined,
		source: "brave",
	}));
}

async function searxng(cfg: SearchConfig, query: string, max: number, signal: AbortSignal): Promise<Result[]> {
	const url = new URL(`${cfg.searxngUrl}/search`);
	url.searchParams.set("q", query);
	url.searchParams.set("format", "json");
	if (cfg.searxngEngines) url.searchParams.set("engines", cfg.searxngEngines);
	const res = await fetch(url, { signal, headers: { Accept: "application/json" } });
	if (!res.ok) throw new Error(`SearXNG: HTTP ${res.status}`);
	const data: any = await res.json();
	return (data.results ?? []).slice(0, max).map((r: any) => ({
		title: clean(r.title) || "Untitled",
		url: String(r.url),
		snippet: clean(r.content),
		date: r.publishedDate ? String(r.publishedDate).slice(0, 10) : undefined,
		source: "searxng",
	}));
}

/** First provider in the chain that returns results; [] if none do. */
export async function search(cfg: SearchConfig, query: string, max = 8): Promise<Result[]> {
	const env = (process.env.PI_SEARCH_CHAIN ?? "").split(",").map((s) => s.trim()).filter(Boolean);
	const chain = env.length ? env : cfg.searchChain?.length ? cfg.searchChain : ["searxng"];
	for (const provider of chain) {
		const results = await runStep(
			`search:${provider}`,
			BUDGET_MS,
			(signal) =>
				provider.startsWith("gateway:")
					? gateway(cfg, provider.slice(8), query, max, signal)
					: provider === "brave"
						? brave(query, max, signal)
						: searxng(cfg, query, max, signal),
			() => [] as Result[],
			(out) => ({ query, results: out.length }),
		);
		if (results.length) return dedupe(results).slice(0, max);
	}
	return [];
}

function dedupe(results: Result[]): Result[] {
	const seen = new Set<string>();
	return results.filter((r) => {
		const key = r.url.replace(/[#?].*$/, "").replace(/\/$/, "");
		if (seen.has(key)) return false;
		seen.add(key);
		return true;
	});
}
