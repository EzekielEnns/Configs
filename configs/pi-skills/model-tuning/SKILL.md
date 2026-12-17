---
name: model-tuning
description: "Set up an OpenRouter model for Pi from evidence: its real context window, reply cap, sampling settings and where Pi should compact. Use when adding or switching a model in Pi, when asked whether a model's context or compaction is right, or to \"tune\" or \"optimize\" a model's settings."
---

# Model tuning

Pi's models live in `orModels` in `~/Documents/repos/Configs/configs/agents.nix`. Each one
has four settings to get right:

- `contextWindow`: what the hosts actually serve
- `maxTokens`: the reply cap
- `samplingParams`: from the model card
- `compactAt`: where Pi compacts. This is ours: it sets `compaction.modelOverrides`.

The defaults (400k window, 64k replies, compaction at 200k for $ models and 150k for the
rest) are a fallback, not an answer. Work out each setting from evidence, and write down
where each number came from.

## 1. What the model can do

Model card (replace ORG/MODEL with the Hugging Face repo):

```sh
curl -s https://huggingface.co/ORG/MODEL/raw/main/README.md | grep -n -i -E 'context|max_tokens|temperature|top_p|top_k|long'
```

Read the recommended settings table: context window, max tokens, temperature, top_p.

What each host serves (replace the id with the OpenRouter model id). Only the hosts our
routing allows count: `usHosts` for DeepSeek, any zero-retention host for the rest.

```sh
curl -s https://openrouter.ai/api/v1/models/ID/endpoints | jq -c '.data.endpoints[] | {provider_name, tag, context_length, max_completion_tokens, pricing: {prompt: .pricing.prompt, completion: .pricing.completion, cache: .pricing.input_cache_read}}'
```

- `contextWindow` is the smallest `context_length` among the allowed hosts.
- `maxTokens` is the card's recommendation, capped by the smallest `max_completion_tokens`
  among those hosts. Reasoning models need a lot of room here: a low cap cuts the thinking
  off mid-reply.
- `samplingParams` are the card's recommended values. Leave them out if the card gives none.

## 2. Where it stops working well

The window is only the hard limit. Quality and speed drop well before it. Search for:

- long-context recall tests (MRCR, RULER, LongBench, Fiction.LiveBench) for this model or
  its family;
- OpenRouter's context-rot write-up (openrouter.ai/blog/tutorials/context-rot), which tests
  agent-style sessions;
- reports of the model losing track in long agent sessions.

Prefer the vendor's own numbers and independent tests. Check whether a complaint is about
the hosted model or someone's local build.

Write down:

- the largest context size where recall is still strong (for example above 80%);
- the seconds per turn at a few sizes, if anyone measured them.

## 3. What a long context costs here

Pi sends OpenRouter a session ID (`x-session-id`), so a session stays on the host that has
it cached. See how much of the input was cache reads in past sessions (set MODEL):

```sh
MODEL=deepseek-v4.1-flash python3 - <<'EOF'
import json, glob, os
t = {"input": 0, "cacheRead": 0, "turns": 0, "cost": 0}
for f in glob.glob(os.path.expanduser("~/.pi/agent/sessions/*/*.jsonl")):
    for line in open(f):
        e = json.loads(line); m = e.get("message") or {}
        if m.get("role") == "assistant" and os.environ["MODEL"] in str(m.get("model")):
            u = m.get("usage") or {}
            t["input"] += u.get("input", 0); t["cacheRead"] += u.get("cacheRead", 0)
            t["turns"] += 1; t["cost"] += (u.get("cost") or {}).get("total", 0)
print(t, "cache share %.0f%%" % (100 * t["cacheRead"] / max(1, t["input"] + t["cacheRead"])))
EOF
```

With a high cache share and cheap cache reads, cost barely limits context size; speed and
recall do. With a low share or no cache pricing, every turn pays for the whole context, so
compact earlier.

## 4. Choose compactAt

- Compact at the largest size where the evidence shows recall still strong and turns still
  reasonably quick (about 10 s or less). For a 1M model with no better evidence, 256K is a
  good default.
- Every model loses track of whole-session questions (counts, "what did we decide") far
  earlier, and compaction is the fix for that. If unsure, compact earlier.
- Keep `contextWindow` at the real value even when compacting early. Pi then never sends a
  request too long for the host, and one big tool output can't hit the limit.

## 5. Apply it

1. Edit the model's entry in `orModels`. Set `contextWindow`, `maxTokens`, `samplingParams`
   and `compactAt` only where they differ from the defaults. Above the list, add a short
   comment with the sources and the date you checked them.
2. If the model is also in OpenCode (`configs/opencode.nix`), make its `limit` and
   compaction match.
3. Rebuild with the configs-rebuild skill, then check the result:

   ```sh
   jq -c '.providers.openrouter.models[] | select(.id=="ID") | {contextWindow, maxTokens, samplingParams}' ~/.pi/agent/models.json
   jq -c '.compaction.modelOverrides["openrouter/ID"]' ~/.pi/agent/settings.json   # reserveTokens = window - compactAt
   pi --personal --model openrouter/ID -p 'Say pong.'
   ```

4. Tell Zeek what changed, with the evidence behind each number. Commit only when he says so.
