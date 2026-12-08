# Your Load Test Said p99 Was 4 ms. Users Waited 904 ms.

*Production Stories 101, Issue #15*

My load test lied to me.
Not on purpose. By politeness.

The tool waited for each slow reply before sending the next request.
So it never sent the requests that would have looked bad.
That bug has a name: coordinated omission.

![The polite tester waits for each slow reply, so the late requests never show up.](diagrams/polite-tester-waits.png)

## The coffee shop

Think of a coffee shop.
A customer walks in every 10 seconds.
The barista is fast: 3 seconds a cup.

One day the espresso machine jams for 10 minutes.

Ask the customers how long they waited.
Many waited a long time.

Now ask a "polite" tester instead.
The tester orders, waits through the jam, gets the cup, and orders again.
The tester saw one slow cup.
The real line saw dozens.

## The toy

I built a tiny checkout API.
It answers in about 2 ms.
But it freezes for 1 second every 10 seconds.
Think garbage collection pause, or a stuck database lock.

Target: 100 requests per second, for 30 seconds.
That is 3000 requests.

![The toy API freezes for 1 second at 9-10, 19-20 and 29-30 seconds.](diagrams/toy-api-freezes.png)

## The wrong way

This is wrong on purpose.
Send one request. Wait for the reply. Then send the next.

The timer starts when the request is really sent.

```
closed  sent= 2702/3000  p50=3.0ms  p90=3.3ms  p99=4.1ms  max=1002.6ms
```

p99 means: 99 of 100 requests were this fast or faster.
4 ms. Looks amazing.

But look at "sent". 2702.
During each freeze, the tool sat and waited.
About 300 requests were never sent.
They were the exact requests that would have waited.

![3000 planned requests. 2702 were sent. The gaps are the three freezes.](diagrams/planned-vs-sent-dots.png)

## The right way

Real users do not wait for each other.
They keep arriving.

So the tester should keep a schedule.
The request planned for 5.0 seconds starts at 5.0 seconds, no matter what.
And its timer starts at 5.0 seconds, not when it finally got sent.

```
open    sent= 3000/3000  p50=3.3ms  p90=8.0ms  p99=904.3ms  max=1002.0ms
```

Same server. Same freezes.
p99 went from 4.1 ms to 904.3 ms.
The median barely moved. The tail is where the truth was hiding.

![Same server, same freezes: closed p99 4.1 ms, open p99 904.3 ms.](diagrams/closed-vs-open-p99.png)

## The names

The first tester is a **closed model**.
The next request waits for the last one.

The second is an **open model**.
Requests arrive on their own clock.

The k6 docs say it directly: in a closed model, slower responses mean a lower arrival rate.
k6 runs the open model with its `constant-arrival-rate` and `ramping-arrival-rate` executors.

wrk2, by Gil Tene, was built for this.
It sends at a fixed rate (`-R`), and times each request from when it was supposed to be sent.

## What to check in your own test

1. Is the rate fixed, or does it drop when the server slows down?
2. Does the tool report how many requests it planned vs sent?
3. Is latency timed from the planned start or the real send?
4. Do you read p99 and max, not only the average?

If "sent" is less than "planned", your tail is missing.

## When a closed model is fine

Some systems really are closed.
A batch worker that pulls the next job only after the last one.
A fixed pool of 20 internal clients.
There, waiting is real behavior, so model it.

Public web traffic is usually not that.

## Limits

This is a toy on one laptop, Python, localhost.
The freeze is fake and perfectly regular.
Real pauses are messy, and real tools have their own overhead.
The pattern is the point, not the exact milliseconds.

Code, output and how to run it are in the companion repo:
https://github.com/Apoorvgarg-creator/articles-linkedin/tree/main/production-stories-101-load-testing-coordinated-omission

What does your load tool do when the server stops answering for one second?
