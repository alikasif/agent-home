# black-factory: program design, stringent verification

- **Size:** Large
- **Status:** approved by the owner 2026-12-20
- **Spec:** `docs/superpowers/specs/2026-12-20-black-factory-verification-design.md` (approved 2026-12-20)
- **Covers:** the four testers, the checklist, the code-quality gates, the endpoint rules, the watch window, the reviewer's model
- **Slices:** at the end of this file

## Choices made here
- **The code-quality stations run in a new job `quality` in `karen.yml`, not in `checks.yml`.** `checks.yml` runs the PR's own copy of everything, so a PR could weaken a gate written there. `quality` takes the factory's code from `main` and runs the PR's code only in the sandbox, as Karen's job does. `checks.yml` stays as it is.
- **`go-ahead` also needs `quality`.** It runs for every PR that changes an app, the owner's included, because nobody reads those either.
- **The runner runs the same stations on its own copy** after the checks pass, and gives their findings to the coder like the reviewer's. Most problems are fixed before a PR exists, so GitHub mostly confirms.
- **The tools live in the sandbox image,** pinned: cargo-mutants 27.1.0, cargo-llvm-cov 0.9.4, cargo-deny at its current version (looked up when the image is changed), and the `llvm-tools-preview` component. The advisory database is fetched in the sandbox's network step, next to the crates; the checks then run offline.
- **Coverage of changed lines** is our own small calculation: the changed line numbers from `git diff -U0`, the hit counts from `cargo llvm-cov --lcov`. Only lines that the tool counts as code take part.
- **The checklist writer has no tools at all.** It reads the documents in its prompt and answers; nothing to call, nothing to be steered by.
- **The UAT tester gets `call_app`, the same tool as Karen's,** on its own copy.
- **Contract tests run Schemathesis with `uvx` at a pinned version,** on the GitHub runner, against the contract copy, with the tester's login. The login is passed in the environment, never in a printed command.
- **`decide` gets everything it needs as arguments:** the checklist, Karen's report and each tester's result. It stays a pure function.
- **Models come from settings, never from code:** `.env` for the runner (`REVIEWER_MODEL`), repository variables for GitHub (`CHECKLIST_MODEL`, `UAT_MODEL`, `KAREN_MODEL`). All jobs on GitHub use Karen's OpenRouter key.
- **The watch window reads Azure's `Requests` metric** for the new version's name with the status category 5xx, every minute for 10 minutes. The deployer's role gets the one action to read metrics; setup adds it and the owner runs setup once.

## Directory tree
```
black-factory/
  .github/workflows/  ~ karen.yml (+ job quality, go-ahead needs it)  ~ deploy.yml
  image/sandbox/      ~ Dockerfile (pinned tools)
  src/black_factory/
    quality/          + mutation.py  coverage.py  dependencies.py  report.py
    rules/            ~ endpoints.py (+ spec and route rules)  ~ change.py (changed lines)
    agents/           + checklist.py  uat.py   ~ karen.py
      recipes/        + checklist.yaml  uat.yaml   ~ karen.yaml  karen_running.yaml
    gate/             + quality_job.py   ~ karen_job.py  go_ahead.py  rules_job.py
    deploy/           + contract.py  watch.py   ~ release.py  karen_check.py
    targets/          ~ target.py   container_apps/ ~ host.py  access.py
    runner/           ~ work.py
    commands/         ~ gate.py  deploy.py
    settings/         ~ app.py (coverage_floor)
  apps/notes-api/     ~ Cargo.toml ([lints])   + deny.toml
  tests/              mirrors src/black_factory/
```

**Who may import whom** (new package `quality`; the existing rules stay)
```
quality   -> sandbox, rules (changed lines)
gate      -> quality, agents, rules, github, sandbox, settings, tickets
runner    -> quality, agents, ...
deploy    -> quality is not needed; deploy -> agents, targets, github, gate
```

## Workflows
```
karen.yml (before the merge)
job        needs                 does
rules      -                     files, risks, + endpoint rule, + route rule
quality    rules                 + mutation, coverage, dependencies, lints, in the sandbox
karen      rules, quality        + checklist writer, then Karen with the quality report
go-ahead   rules, quality,       allowed(rules, quality, karen, human)
           karen, human-review

deploy.yml (after the merge)
stage      ~ four copies: karen try1, try2, contract, uat
karen      ~ contract tester, uat tester, checklist writer, Karen; any failure is a no
switch     ~ /health, then the watch window; 5xx moves traffic back
tidy       ~ switches four copies off
```

## Call tree
`+` new, `~` changed.
```
runner.work._Job.build_change
└─ ~ _check
     ├─ cargo.run_checks                              as today
     └─ + quality_job.run_stations(sandbox, diff, settings)
          ├─ + mutation.run_mutants                   report only
          ├─ + coverage.measure_changed_lines         blocks under the floor
          └─ + dependencies.audit                     blocks on a finding

commands.gate
├─ ~ gate rules     -> rules_job.check_rules
│                       ├─ + endpoints.unnamed_endpoints(openapi, spec)
│                       └─ + endpoints.unlisted_routes(sources, openapi)
├─ + gate quality   -> quality_job.judge_quality(main, head, app)     PR code in the sandbox only
├─ ~ gate karen     -> karen_job.judge_change
│                       ├─ + checklist.write_checklist(brief, "change")
│                       └─ ~ karen.inspect(brief, checklist, quality_text)
│                   -> ~ karen.decide(checklist, report, testers)
└─ ~ gate go-ahead  -> ~ go_ahead.allowed(+ quality)

commands.deploy
├─ ~ deploy stage   -> ~ release.stage                four copies
├─ ~ deploy karen   -> ~ karen_check.judge_running
│                       ├─ + contract.run_contract(copy, login, openapi)
│                       ├─ + uat.test_as_user(brief, copy.call_app)
│                       ├─ + checklist.write_checklist(brief, "running")
│                       └─ ~ karen.inspect_running(brief, checklist, tester reports)
│                   -> ~ karen.decide(checklist, report, testers)
├─ ~ deploy switch  -> ~ release.switch
│                       └─ + watch.watch_errors(target, app, new)
└─ ~ deploy tidy                                      four copies
```

## Files
```
src/black_factory/quality/mutation.py          NEW  cargo mutants --in-diff, read outcomes
src/black_factory/quality/coverage.py          NEW  cargo llvm-cov --lcov, changed-line share
src/black_factory/quality/dependencies.py      NEW  cargo deny check (offline)
src/black_factory/quality/report.py            NEW  StationResult, as text for coder, PR and Karen
src/black_factory/gate/quality_job.py          NEW  the stations for one app: runner and GitHub
src/black_factory/agents/checklist.py          NEW  the checklist writer
src/black_factory/agents/uat.py                NEW  the UAT tester
src/black_factory/agents/recipes/checklist.yaml NEW
src/black_factory/agents/recipes/uat.yaml       NEW
src/black_factory/deploy/contract.py           NEW  Schemathesis on the contract copy
src/black_factory/deploy/watch.py              NEW  5xx of one version over the window
src/black_factory/agents/karen.py              MOD  items carry the checklist id; decide covers all
src/black_factory/agents/recipes/karen*.yaml   MOD  prove the given list; may add K items
src/black_factory/rules/endpoints.py           MOD  + spec rule, + route rule
src/black_factory/rules/change.py              MOD  + changed line numbers per file
src/black_factory/gate/rules_job.py            MOD  uses the two new rules
src/black_factory/gate/karen_job.py            MOD  checklist first; quality report to Karen
src/black_factory/gate/go_ahead.py             MOD  quality is required
src/black_factory/deploy/release.py            MOD  four copies; watch after the switch
src/black_factory/deploy/karen_check.py        MOD  contract, UAT, checklist, Karen
src/black_factory/targets/target.py            MOD  + server_errors
src/black_factory/targets/container_apps/host.py   MOD  server_errors from Azure metrics
src/black_factory/targets/container_apps/access.py MOD  deploy role may read metrics
src/black_factory/runner/work.py               MOD  stations after the checks; findings to the coder
src/black_factory/commands/gate.py, deploy.py  MOD  gate quality; new arguments
src/black_factory/settings/app.py              MOD  coverage_floor, default 0.8
image/sandbox/Dockerfile                       MOD  pinned tools, llvm-tools
.github/workflows/karen.yml, deploy.yml        MOD  as above
apps/notes-api/Cargo.toml, deny.toml           MOD/NEW  lint set; audit settings (own PR)
tests/trial/                                   MOD  checklist, UAT and reviewer trials
tests/...                                      NEW  one per module
README.md                                      MOD  the stations
```

## Types and signatures
```python
# quality/report.py
class StationResult:
    station: str                       # "mutation", "coverage", "dependencies"
    passed: bool
    blocking: bool                     # mutation: False until the trials allow it
    text: str                          # what the coder, the PR and Karen read

# quality/mutation.py
def run_mutants(sandbox: Sandbox, diff: str) -> StationResult: ...
# quality/coverage.py
def measure_changed_lines(sandbox: Sandbox, changed: Mapping[str, set[int]],
                          floor: float) -> StationResult: ...
# quality/dependencies.py
def audit(sandbox: Sandbox) -> StationResult: ...

# gate/quality_job.py
def run_stations(sandbox: Sandbox, diff: str, changed: Mapping[str, set[int]],
                 settings: AppSettings) -> list[StationResult]: ...
def judge_quality(main: Path, head: str, app: str) -> list[StationResult]: ...

# rules/change.py
def changed_lines(repo: Path, main: str, head: str, app: str) -> dict[str, set[int]]: ...

# rules/endpoints.py
def unnamed_endpoints(openapi: Mapping[str, object], spec: str) -> list[str]: ...
def unlisted_routes(sources: Mapping[str, str], openapi: Mapping[str, object]) -> list[str]: ...

# agents/checklist.py
class ChecklistItem:  id: str; source: Literal["spec","design","plan","ticket"]
                      requirement: str; shows: str; quote: str
class Checklist:      items: tuple[ChecklistItem, ...]
class ChecklistBrief: spec: str; design: str; plan: str; goal: str; plan_item: str
def write_checklist(brief: ChecklistBrief, scope: Literal["change", "running"],
                    model: str, key: str) -> Checklist: ...

# agents/uat.py
class UatFlow:   name: str; result: Literal["works", "broken"]; evidence: str
class UatReport: flows: tuple[UatFlow, ...]; surprises: tuple[str, ...]
def test_as_user(brief: UatBrief, call_app: Tool, model: str, max_turns: int,
                 key: str) -> UatReport: ...

# agents/karen.py
class KarenItem:  ~ + id: str                   # a checklist id, or K1, K2 for her own
def inspect(brief, checklist: Checklist, evidence: str, sandbox, model, max_turns, key) -> KarenReport
def inspect_running(brief, checklist: Checklist, evidence: str, call_app, model, max_turns, key) -> KarenReport
def decide(checklist: Checklist, report: KarenReport, testers: Sequence[StationResult]) -> bool

# deploy/contract.py
def run_contract(url: str, login: str, openapi: Path) -> StationResult: ...
# deploy/watch.py
def watch_errors(target: Target, app: str, version: Version, minutes: int) -> int: ...

# targets/target.py
class Target(Protocol):
    ~ + def server_errors(self, app: str, version: Version, since: datetime) -> int: ...

# deploy/release.py
class Staged: new: Version; karen_copies: tuple[Version, Version]
              ~ + contract_copy: Version; uat_copy: Version

# settings/app.py
class AppSettings: ~ + coverage_floor: float = 0.8
```

## Pseudocode
```
decide(checklist, report, testers):
  no tester may have failed if it blocks
  every checklist id must be in the report
  every item in the report, checklist or K, must be proven, with evidence
  nothing may be in "unrequested"
  at least one item

measure_changed_lines(sandbox, changed, floor):
  run cargo llvm-cov --lcov over all tests (the binary is started by the tests)
  for each changed file: changed lines that lcov counts as code, and how many were hit
  no counted line changed -> passed, "nothing to measure"
  share = hit / counted; passed if share >= floor; text lists the lines never hit

karen job after the merge, per app:
  contract = run_contract(contract copy)         failed -> report, no go
  uat = test_as_user(uat copy)                    a broken flow -> report, no go
  checklist = write_checklist(documents of the merge commit, "running")
  report = inspect_running(..., evidence = contract.text + uat as text)
  go only if decide(checklist, report, [contract, uat as result])

switch(...), after the /health check passes:
  errors = watch_errors(target, app, new, 10)      reads 5xx of the new version each minute
  errors > 0 -> traffic back to before, ReleaseFailed "server errors after the switch"
```

## The checklist writer's instructions (summary)
- You list what must be true. You never see the code.
- Each item quotes the sentence of the spec, design, plan or ticket it comes from. No quote, no item.
- Only what can be shown: through code and tests (`change`), or through HTTP alone (`running`). Leave out what no caller can observe, such as what happens when the server stops.
- `change`: what the ticket's plan item asks for. `running`: every endpoint the spec names.

## The UAT tester's instructions (summary)
- You are a careful user of this app, not a reviewer. You see the spec and the ticket, never the code.
- Try the flows a user would: the ticket's goal first, then everyday use around it, then the obvious mistakes a user makes.
- Report each flow with the requests, the answers and `works` or `broken`. `broken` only when the spec or the ticket says otherwise; anything else you found odd goes in `surprises`.
- The app starts empty and nobody else uses it.

## Long-term cost
- **Likely next change: another app** -> its own `deny.toml` and lint set; the stations need no change.
- **Likely next change: a database** -> each tester's copy needs an empty database; `stage` already makes one copy per tester.
- **Likely next change: mutation blocking** -> one setting: `blocking=True`, once the trials allow it.
- **Quicker option rejected:** the new gates as steps in `checks.yml`. A PR could change its own gates there.
- **Refactors needed first:** none. `decide` changes its signature; its three callers change with it.
- **Debt accepted:** coverage is line coverage, not branch coverage; the route rule reads source as text.

## Slices
Each slice is its own branch and PR; the owner approves each. After each one I stop and show the result.

| Slice | Delivers | About | Needs credit |
|---|---|---|---|
| 1 | Endpoint rule and route rule in `gate rules` | 120 | no |
| 2 | Lints, coverage floor and dependency audit: sandbox tools, job `quality`, go-ahead, runner feedback | 250 | no |
| 3 | Mutation tester, report only | 150 | no |
| 4 | Checklist writer; Karen proves the list before and after the merge; `decide`; trials | 250 | **yes** |
| 5 | Contract tester and UAT tester on their own copies; trials; Karen's tries as a setting | 380 | **yes** |
| 6 | Watch window, the deploy role reads metrics | 150 | no |
| 7 | Reviewer on DeepSeek V4 Pro pinned to DeepSeek, with its trial and per-run cost read | 75 | **yes** |

The lint set in `apps/notes-api/Cargo.toml` and its `deny.toml` are app files: they go in a PR of their own before slice 2, so that slice 2's gates find the app passing.

### Slice 1: endpoint and route rules
- **Verify:** tests: an endpoint in `openapi.json` the spec doesn't name is blocked; the trial's `/notes/count` (in `main.rs`, not in `openapi.json`) is blocked; today's `notes-api` passes both.

### Slice 2: code-quality gates
- **Verify:**
  - the sandbox image builds with the pinned tools; the advisory database is fetched in the network step; checks run offline
  - coverage counts lines hit through the started binary: a test that never calls new code drops the share below the floor
  - today's `notes-api` passes all three, after the lint PR
  - a PR on GitHub shows the `quality` job, and `go-ahead` fails when it fails
  - a dependency with a known advisory is reported (a test with a fixture lockfile)

### Slice 3: mutation tester
- **Prove first:** `cargo-mutants` works with tests that start the binary, offline, within 10 minutes on a ticket's diff.
- **Verify:** a test that misses a changed line leaves a missed mutant in the report; the four good trial changes are measured, and the count of missed mutants is written into this plan; nothing blocks yet.

- **Result (2026-12-23):**
  - Proved: offline in the sandbox, tests that start the binary work; ticket #40's change (PR #42) took 29 s (3 mutants: 1 caught, 1 hung, 1 did not build).
  - Trials, each about 30 to 45 s:
    - **the four good changes: 0 missed mutants** (5 to 7 caught each), so the design's condition for blocking is met
    - bad changes: only "an endpoint nobody asked for" leaves missed mutants (2, on `count_notes`); the other four mistakes are about behaviour the tests already reach, which is Karen's and the UAT tester's job
  - Blocking stays off (`missed_mutants_block = false`) until the owner turns it on.

## Owner's decisions, 2026-12-23
- Trials: cap about $2 with the cheaper paths (rotated checklists, one reviewer run per change first).
- Checklist writer on DeepSeek V4.1 Flash, not V4 Pro.
- Missed mutants block (black-factory PR #53, merged after setup is rerun).
- The watch-window drill on prod runs after setup is rerun.
- After the second FinOps review: slice 7 shrunk to one pass; the cheapest dated versions (`v4.1-flash-1214` for the checklist writer and the UAT tester, `v4-pro-0813` for the reviewer); the cap split runner $1.70, Karen $0.30.
- After the third: slice 7's live ticket priced as one try (coder 3, reviewer 2), its guard lowered to $0.08 a reviewer run, and the runner key's remainder read before the live ticket; the key split stays.
- After the fourth: `1214` keeps its place for the checklist writer and the UAT tester, with `:floor` (its listed price rose to $0.15 / $0.60); the reviewer is pinned to DeepSeek's endpoint by the provider order in its requests; the UAT trial runs 6 times, not 10; the keys are split runner $1.85, Karen $0.15; the reviewer's PC trials run off-peak only.
- After the fifth: live tickets priced as the runner works (coder up to 4 runs a try); one try only, the runner stopped before a second; keys runner $1.90, Karen $0.10.
- After the sixth: Karen's tries become a runner setting, 1 for live tickets; runner key $1.96 (cap about $2.06); slice 7's live ticket off-peak; the trial code reads each reviewer run's cost.
- After the seventh: Karen pinned with `:floor` (Venice fp8 today) in `KAREN_MODEL` and the trials; reviewer trials one at a time, none within 1 hour of a peak window.

## Progress and deviations
- **Slice 1:** merged (black-factory PR #47).
- **Lint PR:** merged (PR #48). It also gave `notes-api` a clean shutdown on SIGTERM, so coverage gets the started server's counts. The test copy of the app has the same shutdown and its own `deny.toml`.
- **Slice 2:** merged (PR #49). Deviations:
  - `export_app` moved from `karen_job` to `repo/workspace.py`, because both jobs use it.
  - The `quality` job runs coverage and the audit; the stricter lints are enforced by the existing clippy in `checks` and in the runner.
  - The stations run in two sandboxes: one with the network (crates, advisory database), one without (anything that runs the app's code).
- **Slice 3:** merged (PR #51). Deviations:
  - cargo-mutants is built from source in the image (`cargo install --locked`), because its prebuilt file needs glibc 2.39 and the image has 2.36.
  - `run_stations(work, app, diff, settings)` takes git's diff instead of the changed lines; `rules/change.app_diff` gives the mutation tester the app's part with paths inside the app.
  - `Sandbox.run` takes an optional `stdin`, to hand the diff in.
  - App setting `missed_mutants_block` (default off) is the one switch for blocking.
  - A mutant that makes the tests hang counts as noticed.
  - Report-only results are printed in the `quality` job's log; they are not yet given to the coder or posted on the PR (Karen reads them from slice 4).

- **Slice 6:** merged (PR #52); setup rerun 2026-12-23, the deploy role reads metrics; done before slices 4, 5 and 7 because it needs no credit. Proved first: the `Requests` metric splits by `revisionName` and `statusCodeCategory`, the category is `5xx`, and requests show up about 100 s late (6 of 7 probe requests counted). Deviations:
  - The watch reads for 3 minutes past the 10-minute window, because counts arrive late; the switch job may run 30 minutes.
  - If the counts cannot be read, traffic moves back: a version that cannot be watched does not keep the traffic.
  - Setup now updates an older deploy role (`role_current`, `write_role`) instead of only creating one; the owner reruns setup once.
  - `watch_errors` takes a small `ErrorCounts` protocol and an injectable `sleep`, for tests.
  - Still to do: the drill from the PC (a version that answers 500 after the switch is moved back), after setup is rerun.

### Slice 4: checklist and Karen on the list
- **Verify:**
  - tests: `decide` says no when an id is missing, when a K item is not proven, when a blocking station failed
  - trials (both, before and after the merge): good changes approved, every planted mistake caught; how much two checklists of the same documents differ; how many items the writer invents
  - the checklist is posted with Karen's report

### Slice 5: contract and UAT testers
- **Prove first:** today's `notes-api` passes the chosen Schemathesis checks with zero failures.
- **Verify:**
  - the contract tester finds the planted mistakes that `openapi.json` describes (the wrong status code, the white-space text)
  - UAT trial: the good app passes twice; each planted mistake that shows in use is broken in its report
  - live: a ticket's release shows four copies, both reports on the PR, then Karen

### Slice 6: watch window
- **Prove first:** Azure's `Requests` metric, split by version and status category, can be read by the deployer within the window; the name of the 5xx category.
- **Verify:** tests with a fake host: errors move traffic back, none leave it; drill from the PC: a version that answers 500 on one path after the switch is moved back.

### Slice 7: reviewer on DeepSeek V4 Pro
- **Prove first:** Goose passes OpenRouter's provider order (`deepseek`, no fallbacks) with the reviewer's requests; the activity page shows DeepSeek as the billed provider.
- **Verify:** the reviewer's answer format holds through Goose in 5 of 5 runs; its trial on the planted mistakes is at least as good as Qwen's.

## To watch while building
- How long the `quality` job takes; if over 15 minutes, mutation runs only on files the diff touched and only on the runner.
- Whether a second checklist differs enough to flip a verdict; if so, the checklist of the PR is kept and reused after the merge for the same plan item.
- The OpenRouter balance before slices 4, 5 and 7.

## Size and cost
Revised 2026-12-23 after four FinOps reviews and the owner's decisions: cap $2.00, the cheaper paths, slice 7 in one pass, the UAT trial in 6 runs, providers pinned, V4 Pro trials off-peak.

- **Models and providers** (OpenRouter, per 1M tokens in / out, checked 2026-12-23 13:18 UTC):
  - checklist writer and UAT tester: `deepseek/deepseek-v4.1-flash-1214:floor`. `:floor` sends each request to the cheapest provider, today Relace at $0.02 / $0.10 (quantization not stated). The model's listed price is $0.15 / $0.60; providers range up to $0.90 / $3.65.
  - reviewer: `deepseek/deepseek-v4-pro-0813` on DeepSeek's own endpoint, $0.66 / $1.98 (cache read $0.022); $1.32 / $3.96 on weekdays 01:00-04:00 and 06:00-10:00 UTC. Pinned by sending OpenRouter's provider order (`deepseek`, no fallbacks) with the reviewer's requests: a small code change in slice 7, proved first.
  - coder, unchanged: `deepseek/deepseek-v4.1-flash-1017`, $0.098 / $0.294 (DeepInfra).
  - Karen: `qwen/qwen4-35b-a3b:floor`, $0.02 / $0.15 at the cheapest provider (today Venice, fp8). Her requests carry tools, so without `:floor` OpenRouter orders providers by tool-use quality, and half of them charge $0.06 / $0.36. The owner sets the repo variable `KAREN_MODEL` to this id; the PC trials take the same id. Slice 4's trials measure Karen on this provider.
  - The settings `CHECKLIST_MODEL`, `UAT_MODEL` and `REVIEWER_MODEL` hold these exact ids.
  - After the first run of each role, the billed provider and cost are read on OpenRouter's activity page (see the stop under the slice 7 guards). `:floor` on 1214 ties today between Relace and PrimaLabs (mxfp4), so either may bill. The coder's "DeepInfra" is a reference price; its routing is not pinned.
- **Lines:** merged so far (slices 1, 2, 3, 6 and the lint PR) 754 code and 704 tests. Left: slice 4 about 250 + 300, slice 5 about 380 + 310 (with the tries setting), slice 7 about 75 + 70 (with the provider order and the per-run cost read). Total about 1,460 code and 1,380 tests (high 2,000 each).
- **Per run, expected tokens in/out and cost:** Karen 80k/5k = $0.0024; checklist writer 20k/2k = $0.0006; UAT tester 80k/4k = $0.002; reviewer 70k/5k = $0.056 off-peak (high 150k/8k = $0.115); coder 400k/20k = $0.045. Turn caps: 60 for Karen, the UAT tester, the reviewer (fixed in the code) and the trials; the app's `max_turns` (80) for the coder. Reasoning tokens are billed as output and are inside these output counts.
- **Trials, per slice.** Passes for the trial runs of slices 4 and 5: low 0.7, expected 1.5 (prompt tuning, failed runs), high 2 with 1.5x tokens. Slice 7 is one pass only; a rerun needs the owner. Each live ticket is one try, priced as the runner works (`runner/work.py`): coder 3 runs expected, 4 high (first run, up to 2 fixes after review, 1 after failed checks); reviewer 2.

| Slice | Runs | Trial pass + live try | Low / expected / high | Budget, runner key | Budget, Karen key |
|---|---|---|---|---|---|
| 4 | Karen 28 (9 changes x 2 before the merge, 5 x 2 after); checklists 8 (4 per scope, rotated across the changes) | $0.07 | $0.05 / $0.11 / $0.21 | $0.25 | none |
| 5 | UAT 6 (the good app twice, each planted mistake that shows in use once); Karen 10 with the testers' reports; live ticket, one try: coder 3 (4 high), reviewer on Qwen 2, then on GitHub 2 checklists, Karen 4, UAT 1 | $0.04 + $0.15 | $0.08 / $0.20 / $0.39 | $0.40 | $0.05 |
| 7 | reviewer 9 (one per change, no second runs); live ticket, one try: coder 3 (4 high), reviewer 2, then on GitHub 2 checklists and Karen 4 | $0.50 + $0.26 | $0.53 / $0.77 / $1.29 | $1.31 | $0.05 |
| **Total** | | | **$0.66 / $1.08 / $1.89** | **$1.96** | **$0.10** |

- **High case per key:** runner about $1.86 of $1.96 (5% headroom; the run that crosses the $0.08 guard is counted at its high, $0.115); Karen about $0.035 of $0.10 ($0.075 if `:floor` falls back to the list price). The checklist writer, the UAT tester and Karen have no peak pricing on their providers, so the GitHub side cannot drift with the hour.
- **Slice 7 guards:**
  - PC trials of the reviewer run only off-peak: on weekends, or on weekdays outside 01:00-04:00 and 06:00-10:00 UTC (06:30-09:30 and 11:30-15:30 IST). No reviewer trial run starts within 1 hour of a peak window, and slice 7's live ticket starts off-peak with the same margin.
  - Slice 7's reviewer trials run one at a time (the trial code's `_AT_ONCE` is 2 today), so each cost read covers one run and only one run is in flight when the guard trips.
  - Every reviewer run's cost is read: slice 7 adds a key-usage read before and after each run to the trial code (`tests/trial/`, about 15 lines). Any run over $0.08 stops the slice and I ask; that run is already paid, so it is priced at its high.
  - Before each live ticket (slices 5 and 7), I read the runner key's `limit_remaining`; under $0.50 (one try's high), I stop and ask.
  - One try only: slice 5 makes the number of Karen tries a runner setting (today `_KAREN_TRIES = 2` in `runner/work.py`; about 10 lines and a test) and the live tickets run with 1. After Karen's no, the runner stops and I ask the owner.
  - The first run of each role is a stop, not only a restatement: if the activity page shows a checklist or UAT run billed above the cheapest provider's price, a Karen run billed above $0.02 / $0.15, or a reviewer run not on DeepSeek, the slice stops and I ask.
- **Cost per ticket after slice 7:** about 10 cents expected off-peak (low 5, high about 47; at peak up to about 93): 2 checklists $0.001, reviewer 1 to 4 rounds (2 per try, 2 tries) $0.06 to $0.22, UAT $0.002, Karen as today. Live tickets cannot be kept off-peak.
- **Azure:** 2 extra copies per release and the 13-minute watch, about $0.03 per release at 0.5 vCPU and 1 GiB, expected to stay inside the monthly free grant; metric reads are free at this volume.
- **GitHub:** runner minutes (mutation, coverage, the 13-minute watch) are free only while the repo is public.
- **Build:** $0 in money, on the owner's Claude Code subscription (the one these sessions run on); about 30M tokens for the three slices left, mostly cache reads.
- **Budget and enforcement:**
  - Two OpenRouter keys: the runner's (`.env` `OPENROUTER_API_KEY`: trials on the PC, the coder and the reviewer) and `KAREN_OPENROUTER_KEY` (the GitHub jobs: checklists, Karen, UAT).
  - The owner tops up and sets each key's credit limit: runner $1.96, Karen $0.10 (cap about $2.06). After setting each, I read the key's `limit_remaining`, since a limit may count usage already on the key, and raise it with the owner if it is short.
  - Spend is checked after every trial batch against the slice budget; at a slice budget I stop and ask.

## FinOps review (2026-12-23, finops-review)
Verdict: CHANGES_NEEDED
Estimate (low / expected / high): lines 2,550/2,840/3,700 (merged 754 code + 704 tests; left about 705 + 680); tokens (OpenRouter trials and live tickets) 5M/10M/20M, plus build on the subscription about 20M/30M/50M; cost $0.66/$1.08/$1.88 with Karen pinned (issue 1), runner key $1.85, Karen key $0.035. As the settings stand today (Karen unpinned): high about $2.37, runner key about $2.34, Karen key about $0.086 ($0.13 if 1214's `:floor` also falls back to list)
Budget: $2.06 cap (runner key $1.96, Karen key $0.10). With issue 1 fixed: high $1.88 fits the cap (9% headroom), runner key $1.85 of $1.96 (5.6%), Karen key $0.035 of $0.10. Unfixed: the runner key's high is over its limit by about $0.38
Prices: per 1M tokens in/out, per-provider endpoints (https://openrouter.ai/api/v1/models/<id>/endpoints), checked 2026-12-23 14:36 UTC, unchanged from the last round: deepseek/deepseek-v4.1-flash-1214 cheapest $0.02/$0.10 (PrimaLabs mxfp4, Relace `relace/prime`), DeepSeek's own $0.15/$0.60, top $0.90/$3.65. deepseek/deepseek-v4-pro-0813 on DeepSeek $0.66/$1.98 (cache read $0.022), `overrides` 2x ($1.32/$3.96) on weekdays 01:00-04:00 and 06:00-10:00 UTC. deepseek/deepseek-v4.1-flash-1017 DeepInfra $0.078/$0.235 and $0.098/$0.294; range $0.02 to $1.20/$4.80. qwen/qwen4-35b-a3b cheapest $0.02/$0.15 (Venice fp8), then Darkbloom int4 $0.024/$0.144, PrimeIntellect flex $0.03/$0.18; 9 providers at $0.06/$0.36, PrimeIntellect fast $0.12/$0.72. Routing rules: https://openrouter.ai/docs/guides/routing/auto-exacto and .../routing/model-variants/floor (via Context7, 2026-12-23)
Checked and holding: last round's issues are in. 1: the tries setting (line 373); with 1 try, `_deliver` in `runner/work.py` leaves the loop after Karen's no, so no second coder run bills. 2: the run that crosses $0.08 is priced at $0.115; the per-run read is counted in slice 7's lines. 3: slice 7's live ticket starts off-peak with an hour's margin. 4: runner key $1.96. `build_change` still bounds a try at coder 4, reviewer 2 (a failed quality station, now possibly a missed mutant, uses the one coder run after failed checks; no more). Recomputed per run: Karen $0.00235, checklist $0.0006, UAT $0.002, reviewer $0.056 ($0.115 high), coder $0.045 ($0.068 high). Slices: 4 $0.05/$0.11/$0.21; 5 $0.08/$0.21/$0.40 (runner $0.38, Karen $0.02); 7 $0.53/$0.76/$1.27 (trial high 8 x $0.08 + $0.115 = $0.755; live high coder $0.27 + reviewer $0.23 + GitHub $0.016). Line estimates track past slices (slice 2 about 330 code against 250 estimated; slice 3 about 100 against 150; slice 6 about 117 against 150)
Issues:
1. Karen's model is priced at its cheapest provider but is not pinned. `KAREN_MODEL` is `qwen/qwen4-35b-a3b` (repo variable, read 2026-12-23), and the PC trials take the model id from the command line (`tests/trial/score.py`). Karen's requests carry tools, so OpenRouter's default for them is Auto Exacto, which orders providers by tool-use quality, not price. Nine of the 18 providers charge $0.06/$0.36, about 2.8x the plan's $0.02/$0.15, which makes a Karen run about $0.0066, not $0.0024. Karen runs 38 times a trial pass on the runner key (slice 4 28, slice 5 10), 114 run-equivalents at the high, so about +$0.48: the runner high is about $2.34 of $1.96. Karen is also missing from the first-run stop (line 374), which covers only the checklist, UAT and reviewer runs. -> Fix without code: use `qwen/qwen4-35b-a3b:floor` for Karen in the PC trials' argument and in the `KAREN_MODEL` repo variable (the owner, or `gh variable set`). An explicit price sort overrides Auto Exacto, and today it puts Venice fp8 first, which supports tools, so the plan's price holds. Add Karen to the first-run stop. Quantization changes as it did for 1214 (owner's call); slice 4's trials then measure Karen on the provider she will use.
2. The reviewer's PC trials have no margin before a peak window, and they run 2 at a time (`_AT_ONCE = 2` in `tests/trial/score.py`). A run started just before 01:00 or 06:00 UTC bills its later requests at 2x, up to about $0.23, not the $0.115 counted, and the guard trips only after that run is paid: about +$0.115, runner key about $1.97 of $1.96. With 2 runs in flight, a key-usage read before and after one run also counts the other run's spend, and when the guard trips the second run is still billing. -> Start no reviewer trial run within 1 hour of a peak window, as for the live ticket. Run slice 7's reviewer trials one at a time, so each read covers one run and only one run is in flight when the guard trips. That is a setting in the trial code slice 7 already changes; 9 runs of about 5 to 10 minutes each still fit one off-peak window.
3. Minor: the slices table's "About" column is stale (slice 5 says 370, slice 7 says 40; the size section says 380 and 75). -> Update the table to match.
Note (not blocking): the coder (`1017`) is also unpinned and under Auto Exacto, with a range of $0.02 to $1.20/$4.80. `~/.black-factory/runs/costs.csv` shows ticket 40's tries billed at $0.055 and $0.008, below the plan's $0.045 a coder run, and the $0.50 `limit_remaining` read before each live ticket, plus the key limit, bound it. `:floor` on the coder stays the owner's call (about 15% off the runner high, as in past rounds). The slice 5 live ticket's Qwen reviewer has the same exposure as issue 1, but it costs under a cent; the `:floor` id in `REVIEWER_MODEL` for that ticket covers it.
Next round can be APPROVED if: Karen is pinned by `:floor` in both places and is in the first-run stop (1); the reviewer trials have the peak margin and run one at a time (2); and the table matches (3). No price or arithmetic changes are needed beyond restating Karen's provider.
Cheaper path: none found over 20%. V4 Pro 0813 on Alibaba ($0.58/$1.74) or Relace fp4 ($0.55/$2.00) is 10-12% cheaper per token but has a dearer cache read ($0.058 or $0.30 vs $0.022). `:floor` on the coder: about 15%, owner's call.
