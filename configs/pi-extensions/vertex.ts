/**
 * Vertex AI's hosted open models as provider "vertex", only under pi-sandbox with Vertex turned
 * on (see pi-sandbox.mjs): VERTEX_PROJECT, VERTEX_LOCATION, VERTEX_MODELS and the token file the
 * launcher keeps fresh. Vertex's OpenAI-compatible endpoint takes an hour-long access token,
 * and Pi keeps a provider's key for the whole run, so the provider is registered again with
 * the new token when the launcher has replaced it (checked before each turn).
 *
 * Every request carries billing labels (tool=pi, role=main|subagent, job=<folder>), in the
 * body and in the X-Vertex-AI-Labels header: Google documents labels for its own and partner
 * models, not these open ones, which accept both (2026-12-16). Group by them in Cloud Billing.
 *
 *   pis --model vertex/deepseek-ai/deepseek-v3.2-maas
 */
import { readFileSync } from "node:fs";
import { basename } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const FILE = process.env.PI_VERTEX_TOKEN_FILE;
const PROJECT = process.env.VERTEX_PROJECT;
const LOCATION = process.env.VERTEX_LOCATION || "global";
const MODELS = (process.env.VERTEX_MODELS ?? "").split(",").map((s) => s.trim()).filter(Boolean);
// Label values: lowercase letters, digits, _ and -, at most 63 characters.
const labelValue = (s: string) => s.toLowerCase().replace(/[^a-z0-9_-]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 63) || "none";
const LABELS = {
	tool: "pi",
	role: process.env.PI_AGENT_NAME ? "subagent" : "main",
	job: labelValue(basename(process.env.PI_SANDBOX_JOB ?? process.cwd())),
};
// Context Pi plans for, by model: GLM and DeepSeek take ~1M but are told 400k like the desktop's
// cloud-* models, so Pi compacts before long contexts get slow and costly; gpt-oss is 131k.
const WINDOW: Record<string, number> = { "openai/gpt-oss-120b-maas": 131072 };
const windowFor = (id: string) => WINDOW[id] ?? (/^(zai-org|deepseek-ai)\//.test(id) ? 409600 : 131072);
const LABEL_HEADER = Buffer.from(JSON.stringify(LABELS)).toString("base64");

export default function (pi: ExtensionAPI) {
	if (!FILE || !PROJECT || !MODELS.length) return;
	const host = LOCATION === "global" ? "aiplatform.googleapis.com" : `${LOCATION}-aiplatform.googleapis.com`;
	const baseUrl = `https://${host}/v1/projects/${PROJECT}/locations/${LOCATION}/endpoints/openapi`;
	let current = "";
	const register = () => {
		let token = "";
		try {
			token = readFileSync(FILE, "utf8").trim();
		} catch {
			return;
		}
		// Only plain token characters: no "$" or "!" for Pi to read as a variable or a command.
		if (!/^[\w.-]+$/.test(token) || token === current) return;
		current = token;
		pi.registerProvider("vertex", {
			name: "Vertex AI",
			baseUrl,
			apiKey: token,
			api: "openai-completions",
			headers: { "X-Vertex-AI-Labels": LABEL_HEADER },
			models: MODELS.map((id) => ({
				type: "chat" as const,
				id,
				name: `${id} (Vertex)`,
				reasoning: true,
				input: ["text" as const],
				// Billed to the Google Cloud project, not tracked here.
				cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
				contextWindow: windowFor(id),
				maxTokens: 32768,
			})),
		});
	};
	register();
	pi.on("turn_start", async () => register());
	pi.on("before_provider_request", (event, ctx) => {
		if (ctx.model?.provider !== "vertex") return;
		return { ...(event.payload as object), labels: LABELS };
	});
}
