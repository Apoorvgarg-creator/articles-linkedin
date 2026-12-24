#!/usr/bin/env python3
"""Deterministic simulation of agent loop token growth and 3 outer guardrails.

Pricing: Claude Sonnet 5.6 base API rates (docs.claude.com, checked 2026-12-24):
  - Input:  $2.00 per 1,000,000 tokens (no prompt caching)
  - Output: $10.00 per 1,000,000 tokens
"""

from dataclasses import dataclass

INPUT_PRICE_PER_MTOK = 2.00
OUTPUT_PRICE_PER_MTOK = 10.00

BASE_PROMPT_TOKENS = 1_500   # system prompt + tool schemas + user question
MODEL_OUT_TOKENS = 200       # tool call + short reasoning per turn
RAW_TOOL_TOKENS = 2_000      # raw 8 KB JSON trace / unpaginated invoice dump
CAPPED_TOOL_TOKENS = 300     # truncated tool result (~1.2 KB)


@dataclass
class Guardrails:
    max_steps: int
    max_tool_tokens: int | None = None
    max_same_call: int | None = None
    max_cost_usd: float | None = None


@dataclass
class RunResult:
    label: str
    steps: int
    input_tokens: int
    output_tokens: int
    cost_usd: float
    stop_reason: str


def step_cost(in_tok: int, out_tok: int) -> float:
    return (in_tok * INPUT_PRICE_PER_MTOK + out_tok * OUTPUT_PRICE_PER_MTOK) / 1_000_000


def run_agent(label: str, mode: str, guards: Guardrails) -> RunResult:
    """Simulate a multi-turn tool-calling loop.

    mode:
      - "healthy": tool succeeds on step 1, final answer on step 2
      - "stuck_503": tool returns 503 with 2,000-token trace; model retries same call
      - "paginate_all": model loops page=1, 2, 3... each returning 2,000-token JSON
    """
    history_tokens = BASE_PROMPT_TOKENS
    total_in = 0
    total_out = 0
    total_cost = 0.0
    call_counts: dict[str, int] = {}
    steps = 0
    stop_reason = "completed"

    for step in range(1, guards.max_steps + 1):
        # Gate 3: check per-run dollar budget BEFORE calling the model
        projected = total_cost + step_cost(history_tokens, MODEL_OUT_TOKENS)
        if guards.max_cost_usd is not None and projected > guards.max_cost_usd:
            stop_reason = f"budget_cap (${guards.max_cost_usd:.2f})"
            break

        # Model call: full conversation history is sent on every turn
        steps = step
        total_in += history_tokens
        total_out += MODEL_OUT_TOKENS
        total_cost += step_cost(history_tokens, MODEL_OUT_TOKENS)

        if mode == "healthy":
            if step == 2:
                stop_reason = "answered"
                break
            call_key = "get_invoice(INV-4821)"
            tool_tokens = 400
        elif mode == "stuck_503":
            call_key = "get_invoice_logs(INV-4821)"
            tool_tokens = RAW_TOOL_TOKENS
        elif mode == "paginate_all":
            call_key = f"list_invoices(page={step})"
            tool_tokens = RAW_TOOL_TOKENS
        else:
            raise ValueError(mode)

        # Gate 2: repeat-call circuit breaker
        call_counts[call_key] = call_counts.get(call_key, 0) + 1
        if guards.max_same_call is not None and call_counts[call_key] > guards.max_same_call:
            stop_reason = f"repeat_breaker ({call_key} x{call_counts[call_key]})"
            break

        # Gate 1: cap tool output before appending to history
        if guards.max_tool_tokens is not None and tool_tokens > guards.max_tool_tokens:
            tool_tokens = guards.max_tool_tokens

        history_tokens += MODEL_OUT_TOKENS + tool_tokens
    else:
        stop_reason = f"max_steps ({guards.max_steps})"

    return RunResult(label, steps, total_in, total_out, total_cost, stop_reason)


def main() -> None:
    scenarios = [
        run_agent("1. Healthy run (baseline)", "healthy", Guardrails(max_steps=25)),
        run_agent("2. Stuck 503, 25 steps (default cap)", "stuck_503", Guardrails(max_steps=25)),
        run_agent("3. Stuck 503, step cap only (10)", "stuck_503", Guardrails(max_steps=10)),
        run_agent(
            "4. Stuck 503, 3 guardrails",
            "stuck_503",
            Guardrails(max_steps=10, max_tool_tokens=CAPPED_TOOL_TOKENS, max_same_call=2, max_cost_usd=0.05),
        ),
        run_agent("5. Paginate loop, 25 steps (no guard)", "paginate_all", Guardrails(max_steps=25)),
        run_agent(
            "6. Paginate loop, 3 guardrails",
            "paginate_all",
            Guardrails(max_steps=10, max_tool_tokens=CAPPED_TOOL_TOKENS, max_same_call=2, max_cost_usd=0.05),
        ),
    ]

    print(f"{'Scenario':<38} {'Steps':>5} {'In Tok':>9} {'Out Tok':>8} {'1 Run':>8} {'1k Runs':>9}  Stop Reason")
    print("-" * 112)
    for r in scenarios:
        print(
            f"{r.label:<38} {r.steps:>5} {r.input_tokens:>9,} {r.output_tokens:>8,} "
            f"${r.cost_usd:>7.4f} ${r.cost_usd * 1000:>8.2f}  {r.stop_reason}"
        )

    baseline = scenarios[0]
    stuck_25 = scenarios[1]
    guarded_503 = scenarios[3]
    print()
    print(f"Stuck 25-step vs healthy run: {stuck_25.input_tokens / baseline.input_tokens:.1f}x input tokens, "
          f"{stuck_25.cost_usd / baseline.cost_usd:.1f}x cost")
    print(f"3 guardrails vs 25-step stuck: {stuck_25.cost_usd / guarded_503.cost_usd:.1f}x cheaper "
          f"(${stuck_25.cost_usd:.4f} -> ${guarded_503.cost_usd:.4f} per run)")


if __name__ == "__main__":
    main()
