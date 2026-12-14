# sih: show thinking and pace the text (design)

Status: approved by owner 2026-12-13 (chose "Show thinking + smooth text").
Follows `2026-12-12-sih-streaming-design.md`.

## Why
- Owner hand-test: live output "still shows blocks".
- Traced: the pipeline streams. Real run: model thinking arrives as ONE burst after 5-8 s (nothing to show before),
  then the answer pours in over ~1-3 s in 0.2 s batches. A fast model makes any honest stream look like a block.
- Unpinned provider is worse (13 chunks for the whole reply), so the `parasail` pin stays.

## Change
- Thinking text is shown, dim, behind the same `│ ` bar (a style change flushes the line, so thought and answer never share a line).
- `Pacer` (new, pure, `chat/live/pacer.py`) sits between the step stream and `LiveView.delta`:
  - `push(step)` queues display deltas; `take(seconds)` returns the part to show now: at least 200 chars/s,
    plus a share of the backlog (1/0.4 s), so a 3,000-char burst is out in under 2 s; `drain()` returns the rest.
  - So a burst is shown as a fast stream (about 1-2 s later at most), never a block; slow streams are not slowed.
- `show_steps` pours the pacer every 0.05 s; before any non-delta step it waits until the pacer is empty
  (order kept; the final text is suppressed as before); on stop or Ctrl+C it drains at once.
- Display only: the trace, the meter and the model see no difference.

## Non-goals
- No fake typing speed for slow streams. No change to command output streaming (it is already real time).

## Open/closed
- `LiveView` is unchanged except thought is shown; pacing is a separate unit with no I/O, tested alone.
