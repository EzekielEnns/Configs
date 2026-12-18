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
	/** More excerpts from deeper in the page (Brave's extra_snippets), when the provider has them. */
	extra?: string[];
	date?: string;
	source: string;
}

/** day | week | month | year, or a range YYYY-MM-DDtoYYYY-MM-DD. */
export type Freshness = string;

const RANGE = /^\d{4}-\d{2}-\d{2}to\d{4}-\d{2}-\d{2}$/;
const today = () => new Date().toISOString().slice(0, 10);

/**
 * Brave silently ignores inurl:, loc:, after: and before: (it drops them from the query), so a
 * query that relies on them quietly searches for something else. Drop the first two, and turn
 * after:/before: dates into a freshness range, which Brave does support.
 */
export function tidyQuery(query: string, freshness?: Freshness): { query: string; freshness?: Freshness } {
	let after: string | undefined;
	let before: string | undefined;
	const q = query
		.replace(/\bafter:(\d{4}-\d{2}-\d{2}|\d{4})\b/gi, (_m, d: string) => ((after = d.length === 4 ? `${d}-01-01` : d), ""))
		.replace(/\bbefore:(\d{4}-\d{2}-\d{2}|\d{4})\b/gi, (_m, d: string) => ((before = d.length === 4 ? `${d}-01-01` : d), ""))
		.replace(/\b(inurl|loc):\S+/gi, "")
		.replace(/\s+/g, " ")
		.trim();
	if (!freshness && (after || before)) freshness = `${after ?? "1990-01-01"}to${before ?? today()}`;
	return { query: q || query, freshness };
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

const BRAVE_FRESHNESS: Record<string, string> = { day: "pd", week: "pw", month: "pm", year: "py" };

async function braveOnce(key: string, query: string, max: number, freshness: Freshness | undefined, signal: AbortSignal): Promise<Result[]> {
	const url = new URL("https://api.search.brave.com/res/v1/web/search");
	url.searchParams.set("q", query.slice(0, 400));
	url.searchParams.set("count", String(Math.min(max, 20)));
	url.searchParams.set("extra_snippets", "true");
	const f = freshness && (BRAVE_FRESHNESS[freshness] ?? (RANGE.test(freshness) ? freshness : undefined));
	if (f) url.searchParams.set("freshness", f);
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
	return (data.web?.results ?? []).slice(0, max).map((r: any) => {
		const snippet = strip(r.description);
		// The first extra snippet often repeats the description; keep the ones that add something.
		const extra = (r.extra_snippets ?? []).map(strip).filter((e: string) => e && !snippet.startsWith(e.slice(0, 60)) && !e.startsWith(snippet.slice(0, 60)));
		return {
			title: strip(r.title) || "Untitled",
			url: String(r.url),
			snippet,
			extra: extra.length ? extra : undefined,
			date: r.page_age ? String(r.page_age).slice(0, 10) : undefined,
			source: "brave",
		};
	});
}

async function brave(query: string, max: number, freshness: Freshness | undefined, signal: AbortSignal): Promise<Result[]> {
	const key = process.env.BRAVE_SEARCH_API_KEY ?? piKey("brave");
	if (!key) throw new Error("no Brave key (BRAVE_SEARCH_API_KEY or pi-key brave)");
	const results = await braveOnce(key, query, max, freshness, signal);
	// Several quoted phrases can starve a search (2 results where the same words unquoted gave
	// 8, in a probe on 2026-12-18; Brave's own operators_fallback only got 4). Then search again
	// without the quotes, keeping site: and the rest, and put the strict results first.
	if (results.length >= 3 || !/"[^"]+"/.test(query)) return results;
	await new Promise((r) => setTimeout(r, 1100)); // Brave's one-a-second pace
	const loose = await braveOnce(key, query.replace(/"([^"]+)"/g, "$1"), max, freshness, signal).catch(() => [] as Result[]);
	return [...results, ...loose].slice(0, max);
}

async function searxng(cfg: SearchConfig, query: string, max: number, freshness: Freshness | undefined, signal: AbortSignal): Promise<Result[]> {
	const url = new URL(`${cfg.searxngUrl}/search`);
	url.searchParams.set("q", query);
	url.searchParams.set("format", "json");
	// SearXNG has day/week/month/year only; a date range becomes the nearest wider one.
	if (freshness) url.searchParams.set("time_range", freshness in BRAVE_FRESHNESS ? freshness : "year");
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
export async function search(cfg: SearchConfig, rawQuery: string, max = 8, opts: { freshness?: Freshness } = {}): Promise<Result[]> {
	const { query, freshness } = tidyQuery(rawQuery, opts.freshness);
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
						? brave(query, max, freshness, signal)
						: searxng(cfg, query, max, freshness, signal),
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
