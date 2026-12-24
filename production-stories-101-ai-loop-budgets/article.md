# A 25-Step Agent Loop Costs 129x More Than a Healthy Run

One flaky API turned a 1-cent support ticket into a $1.45 bill.

In a normal 2-step run, my invoicing support agent spends 3,600 input tokens ($0.0112).
When a tool returns a 503 error and the agent loops for 25 steps, it burns 697,500 input tokens ($1.4450).
That is 129x the cost for 12.5x the steps.
The cause is simple: every turn re-sends the entire conversation history, so cost grows like a triangle, not a straight line.

![Picture 1: A normal 2-step agent ticket costing 1 cent next to a 25-step retry loop piling up to $1.45 as the prompt stack grows taller every turn.](diagrams/img-01.png)

## The snowball

A chat API has no memory of its own.
On turn 1, you send the system prompt and the user's question.
On turn 2, you send turn 1 plus the tool call and its result.
On turn 3, you send turns 1 and 2 plus the new result.

Each retry rolls a bigger snowball down the hill.
If a tool returns an 8 KB error trace (about 2,000 tokens), turn 1 costs 1,500 input tokens, turn 10 sends 21,300, and turn 25 sends 54,300.
Across 25 turns, the total is 697,500 input tokens.

![Picture 2: A staircase of prompt blocks from turn 1 to turn 25, showing each new turn re-sending every previous block plus a fat 2,000-token red error trace.](diagrams/img-02.png)

## The wrong way

Two habits feel safe and both fail in production.

First: telling the model "stop after 2 tries" in the system prompt. When a tool fails, the model often rewrites its reasoning and tries again anyway.

Second: relying on a framework's default step limit (LangGraph defaults to `recursion_limit=25`) or a monthly billing alert.
OWASP calls this **LLM10:2025 Unbounded Consumption**, and its financial form is **Denial of Wallet**.
A monthly alert emails you after 1,000 stuck tickets have already burned $1,445.

![Picture 3: Two controls stamped WRONG: a sticky note on the prompt saying "please stop after 2 tries" and a monthly billing alarm ringing after the wallet is empty.](diagrams/img-03.png)

## The demo

I simulated an invoicing support agent investigating a double-charged invoice (`INV-4821`).
Pricing uses published Claude Sonnet 5.6 base API rates ($2/MTok input, $10/MTok output, uncached).
Base prompt: 1,500 tokens. Model output: 200 tokens per turn. Raw tool response: 2,000 tokens.

I simulated two common production failure modes:
- **Stuck 503**: `get_invoice_logs("INV-4821")` keeps returning a 2,000-token error trace.
- **Paginate loop**: the agent calls `list_invoices(page=1)`, then `page=2`, then `page=3`, never repeating the exact same call.

Real output from `budget_guard.py` (Python 3, deterministic):

```
Scenario                               Steps    In Tok  Out Tok    1 Run   1k Runs  Stop Reason
----------------------------------------------------------------------------------------------------------------
1. Healthy run (baseline)                  2     3,600      400 $ 0.0112 $   11.20  answered
2. Stuck 503, 25 steps (default cap)      25   697,500    5,000 $ 1.4450 $ 1445.00  max_steps (25)
3. Stuck 503, step cap only (10)          10   114,000    2,000 $ 0.2480 $  248.00  max_steps (10)
4. Stuck 503, 3 guardrails                 3     6,000      600 $ 0.0180 $   18.00  repeat_breaker (get_invoice_logs(INV-4821) x3)
5. Paginate loop, 25 steps (no guard)     25   697,500    5,000 $ 1.4450 $ 1445.00  max_steps (25)
6. Paginate loop, 3 guardrails             6    16,500    1,200 $ 0.0450 $   45.00  budget_cap ($0.05)
```

Look at row 3: cutting the step cap from 25 to 10 still costs $0.2480 per run (22x normal) because the 2,000-token error trace bloats every turn.

## Three hard stops in plain code

Put three checks outside the model, in your agent loop itself:

1. **Cap tool output before appending it.** Truncate raw stack traces and huge JSON blobs to 300 tokens (about 1.2 KB). The model needs the error code, not 8 KB of HTML.
2. **Add a repeat-call circuit breaker.** Hash `(tool_name, args)`. If the model asks for the exact same call a third time, stop the loop and return a clean fallback. On the stuck 503, this cuts cost from $1.4450 to $0.0180 (80.3x cheaper).
3. **Enforce a per-run dollar budget before each call.** Look at row 6: the pagination loop changed `page=1 -> page=2 -> page=3`, so the repeat breaker never tripped. The $0.05 budget check caught it before step 7 and stopped at $0.0450.

![Picture 4: Three gates sitting outside the model loop: a scissors gate trimming tool output to 300 tokens, a circuit breaker stopping repeat calls on try 3, and a $0.05 coin meter blocking step 7.](diagrams/img-04.png)

## One catch and when to skip it

This simulation uses uncached base rates. Prompt caching cuts repeat-input dollars sharply, but a stuck loop still burns latency, output tokens, and your provider's tokens-per-minute rate limit.

Skip per-run budgets only for single-turn completions with no tool loop. The moment you write `while not done:`, you need all three stops.

![Picture 5: A simple checklist card showing the 3 outer stops and the rule: if your code has a while loop around an LLM, cap tool size, repeat calls, and per-run spend.](diagrams/img-05.png)

Check your agent code today: if one tool returns 503 for five minutes, how much does a single ticket cost?

The demo script and full output are in the repo: https://github.com/Apoorvgarg-creator/articles-linkedin/tree/main/production-stories-101-ai-loop-budgets
