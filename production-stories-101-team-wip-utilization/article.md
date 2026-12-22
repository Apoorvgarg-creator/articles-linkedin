# A 95% Busy Team Turns a 4-Hour Ticket Into a 32.5-Day Lead Time

Everyone was busy. Nothing shipped.

In my demo, tickets average 4 hours of real work.
Push the team from 75% busy to 95% busy, and the team ships only 27% more tickets per week.
Meanwhile, p95 lead time jumps from 6.3 days to 32.5 days.
Lead time is the whole trip: waiting in line plus the work itself.
Days here are 8-hour workdays.
The cause is not slow engineers. It is queue math.

![A busy kanban board with 21 cards in progress, and a ticket that needs 4 hours of work taking 32.5 days from start to done.](diagrams/img-01.png)

## The highway

A highway at half capacity moves at full speed.
Pack it to 95% full, and one driver tapping the brakes stops every lane behind them.
At 100% capacity, a highway is a parking lot.

![Two highways: the top one is half full and moving fast, the bottom one is 95% full and backed up behind one red brake light.](diagrams/img-02.png)

## The wrong way

Many teams try this, and it is the wrong move: give every engineer three tickets at once, so nobody sits idle. That pushes the team past 90% busy.

DORA's research on work-in-process (WIP) limits calls this out directly. Assigning multiple tasks to look busy makes tasks take longer and burns the team out.

## The demo

My made-up startup team has one shared ticket lane (code review and deploy).
Each ticket averages 4.0 hours of actual work, half of an 8-hour workday.
I simulated 100,000 tickets at 50%, 75%, 90%, and 95% busy, with variable task sizes: some quick fixes, some messy refactors.

![A curve of p95 lead time against how busy the team is: almost flat from 50% to 75%, then shooting up at 90% and 95%.](diagrams/img-03.png)

Real output (trimmed). Wait = time spent in line before work starts. Lead = wait + work. "d" = 8-hour workdays.

```
=== variable software tasks (arrivals and work times vary) ===
 busy  ship/wk  avg WIP   p50 wait   avg wait   p95 wait   p95 lead
  50%      5.0      1.0       0.0h       4.1h      19.0h      3.1d
  75%      7.5      3.1       6.7h      12.6h      45.5h      6.3d
  90%      9.0      9.9      26.1h      39.9h     126.9h     16.4d
  95%      9.5     21.0      57.8h      84.3h     256.2h     32.5d

=== same 95% busy, zero variance (metronome factory: fixed arrivals, fixed 4.0h work) ===
 95%   ship/wk=9.5  avg WIP=1.0  p50 wait=0.0h  p95 wait=0.0h  p95 lead=0.5d
```

From 75% to 95% busy:
Throughput grows from 7.5 to 9.5 tickets a week (+27%).
Average wait jumps from 12.6 hours to 84.3 hours (6.7x).
p95 lead time jumps from 6.3 days to 32.5 days (5.2x).
At 95% busy, p95 wait is 256.2 hours, about 32.0 workdays of sitting in line.

## Why software explodes

Look at the last line of the output.
Same 95% busy. Zero variance: every ticket arrives on a metronome and takes exactly 4.0 hours.
Wait time: 0.0 hours.

Wait time comes from two things multiplied together: how full the lane is, and how unpredictable the work is.
Queueing theory calls this Kingman's formula (J. F. C. Kingman, 1961).
The fullness multiplier is u / (1 - u): 1x at 50% busy, 3x at 75%, 9x at 90%, and 19x at 95%.

Software is never a metronome. One ticket is a 30-minute typo fix; the next is a 3-day migration. Push utilization to 95%, and that variance gets multiplied by 19.

![A machine with two knobs, fullness and variance, that multiplies them into wait time. Turning fullness from 75% to 95% moves the multiplier from 3x to 19x.](diagrams/img-04.png)

## The lever you control

A second rule, Little's Law (John Little, 1961), connects WIP and speed:

Lead Time = WIP / Throughput

At 95% busy, average WIP was 21.0 tickets at 9.5 tickets per week.
21.0 / (9.5 per 40-hour week) = 88.4 hours, matching the measured 88.4-hour mean lead time.

You cannot make engineers type 5x faster. You can cap WIP.
DORA's rule of thumb: do not allow more active cards in a column than you have people to work on them. When someone is waiting on a review or test environment, they help clear that bottleneck instead of pulling a new card.

![A kanban column with a red MAX 4 tape across the top, and an engineer helping unblock a stuck review instead of pulling a fifth card.](diagrams/img-05.png)

## Limits

- This single-lane simulation leaves out context-switching. Juggling 3 tickets adds switching overhead and makes high WIP even slower in real life.
- Exponential task sizes are a simple baseline: some tickets are quick, a few take much longer. Measure your own board.
- Skip WIP limits if you have 1 or 2 tickets in flight and no real backlog. Fix the real bottleneck first.

## Check this next

Count the cards in "In Progress" on your board right now.
Divide by how many cards you finished per week over the last month.
That number is your real lead time in weeks.
If you have more active cards than engineers, cap one column for two weeks and watch wait time drop.

The demo script and full output are in the repo: https://github.com/Apoorvgarg-creator/articles-linkedin/tree/main/production-stories-101-team-wip-utilization
