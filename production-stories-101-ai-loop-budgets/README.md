# Agent Loop Budget Guardrails Demo

Companion code for the article **"A 25-Step Agent Loop Costs 129x More Than a Healthy Run"**.

## What this shows

Every turn in a tool-calling agent loop re-sends the full conversation history. When a flaky tool returns a large error payload (2,000 tokens) and the model keeps retrying, cumulative input tokens grow quadratically (`O(N^2)`) instead of linearly.

This repo simulates a support agent for a small invoicing app under two common production failure modes:
1. **Stuck 503 retry**: `get_invoice_logs("INV-4821")` fails repeatedly with an 8 KB error trace.
2. **Pagination runaway**: `list_invoices(page=1, 2, 3...)` calls a different argument on every turn, bypassing a simple repeat detector.

## Setup and run

Requires Python 3.10+ (standard library only, no API keys needed).

```bash
python3 budget_guard.py
```

## Highlighted results

Pricing model: Claude Sonnet 5.6 base API rates (`$2.00 / 1M` input tokens, `$10.00 / 1M` output tokens, uncached, checked 2026-12-24). Base prompt: 1,500 tokens. Model output per turn: 200 tokens. Raw tool output: 2,000 tokens.

| Scenario | Steps | Input Tokens | Output Tokens | Cost / Run | Cost / 1k Runs | Stop Reason |
|---|---:|---:|---:|---:|---:|---|
| 1. Healthy run (baseline) | 2 | 3,600 | 400 | $0.0112 | $11.20 | answered |
| 2. Stuck 503, 25 steps (default cap) | 25 | 697,500 | 5,000 | $1.4450 | $1,445.00 | max_steps (25) |
| 3. Stuck 503, step cap only (10) | 10 | 114,000 | 2,000 | $0.2480 | $248.00 | max_steps (10) |
| 4. Stuck 503, 3 guardrails | 3 | 6,000 | 600 | $0.0180 | $18.00 | repeat_breaker (x3) |
| 5. Paginate loop, 25 steps (no guard) | 25 | 697,500 | 5,000 | $1.4450 | $1,445.00 | max_steps (25) |
| 6. Paginate loop, 3 guardrails | 6 | 16,500 | 1,200 | $0.0450 | $45.00 | budget_cap ($0.05) |

Key takeaways:
- A 25-step stuck loop uses **193.8x** more input tokens and costs **129.0x** more than a normal 2-step run.
- Adding the 3 outer guardrails (`max_tool_tokens=300`, `max_same_call=2`, `max_cost_usd=0.05`) cuts the stuck-503 bill by **80.3x** (`$1.4450 -> $0.0180`).
- A repeat-call breaker alone does not stop pagination loops; the per-run dollar budget catches them at step 6 (`$0.0450`).

## What the simulation simplifies

- **Prompt caching**: With Anthropic prompt caching (cache hits at `$0.10 / 1M` tokens for Claude Sonnet 5.6), re-sent prefix tokens cost 20x less in dollars. Even with caching, a 25-step stuck loop still burns latency, context-window space, output tokens, and provider tokens-per-minute (TPM) rate limits.
- **Token counting**: In production, read actual `usage.input_tokens` and `usage.output_tokens` from each provider response to update the running spend, and estimate the next call's input tokens before sending.
- **Fallback behavior**: When a guardrail trips, return a clean user-facing fallback (or escalate to a human) instead of letting an upstream job queue retry the whole agent run from scratch.

## Sources

See [SOURCES.md](SOURCES.md).
