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
| 5 | Contract tester and UAT tester on their own copies; trials | 370 | **yes** |
| 6 | Watch window, the deploy role reads metrics | 150 | no |
| 7 | Reviewer on DeepSeek V4 Pro, with its trial | 40 | **yes** |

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
- **Verify:** the reviewer's answer format holds through Goose in 5 of 5 runs; its trial on the planted mistakes is at least as good as Qwen's.

## To watch while building
- How long the `quality` job takes; if over 15 minutes, mutation runs only on files the diff touched and only on the runner.
- Whether a second checklist differs enough to flip a verdict; if so, the checklist of the PR is kept and reused after the merge for the same plan item.
- The OpenRouter balance before slices 4, 5 and 7.

## Size and cost
Revised 2026-12-23 after two FinOps reviews and the owner's decisions: cap $2.00, the cheaper paths, slice 7 shrunk to one pass, the cheapest dated model versions.

- **Models, pinned ids** (OpenRouter, per 1M tokens in / out, checked 2026-12-23):
  - checklist writer and UAT tester: `deepseek/deepseek-v4.1-flash-1214`, $0.019 / $0.13
  - reviewer: `deepseek/deepseek-v4-pro-0813`, $0.66 / $1.98 (cache read $0.022)
  - coder, unchanged: `deepseek/deepseek-v4.1-flash-1017`, $0.098 / $0.294
  - Karen, unchanged: `qwen/qwen4-35b-a3b`, $0.02 / $0.15
  - The settings `CHECKLIST_MODEL`, `UAT_MODEL` and `REVIEWER_MODEL` hold these exact ids.
- **Lines:** merged so far (slices 1, 2, 3, 6 and the lint PR) 754 code and 704 tests. Left: slice 4 about 250 + 300, slice 5 about 370 + 300, slice 7 about 40 + 50. Total about 1,410 code and 1,350 tests (high 2,000 each).
- **Per run, expected tokens in/out and cost:** Karen 80k/5k = $0.0024; checklist writer 20k/2k = $0.0006; UAT tester 80k/4k = $0.002; reviewer 70k/5k = $0.056 (high 150k/8k = $0.115); coder 400k/20k = $0.045. Turn caps: 60 for Karen, the UAT tester, the reviewer (fixed in the code) and the trials; the app's `max_turns` (80) for the coder. Reasoning tokens are billed as output and are inside these output counts. The first run of each new role is measured on OpenRouter's activity page; these figures are restated if it differs by more than half.
- **Trials, per slice.** Passes for slices 4 and 5: low 0.7, expected 1.5 (prompt tuning, failed runs), high 2 with 1.5x tokens. Slice 7 is one pass only; a rerun needs the owner.

| Slice | Runs in one pass | One pass | Low / expected / high | Budget, runner key | Budget, Karen key |
|---|---|---|---|---|---|
| 4 | Karen 28 (9 changes x 2 before the merge, 5 x 2 after); checklists 8 (4 per scope, rotated across the changes) | $0.07 | $0.05 / $0.11 / $0.22 | $0.25 | none |
| 5 | UAT 10; Karen 10 with the testers' reports; live ticket: coder, reviewer on Qwen, then on GitHub 2 checklists, Karen 4, UAT 1 | $0.11 | $0.08 / $0.16 / $0.32 | $0.30 | $0.15 |
| 7 | reviewer 9 (one per change, no second runs); live ticket, one try: coder 3, reviewer 2, then on GitHub 2 checklists and Karen 4 | $0.76 | $0.53 / $0.76 / $1.10 | $1.15 | $0.15 |
| **Total** | | | **$0.66 / $1.03 / $1.64** | **$1.70** | **$0.30** |

- **Slice 7 guards:**
  - One reviewer run is measured first. If it costs more than $0.08, slice 7 stops and asks: 11 reviewer runs at $0.08 plus 3 high coder runs ($0.20) and the GitHub runs is its high of $1.10, inside the $1.15 budget.
  - Before the live ticket, I read the runner key's `limit_remaining`; under $0.45 (one try's high), I stop and ask.
  - High case per key: runner about $1.57 of $1.70, Karen about $0.07 of $0.30.
- **Cost per ticket after slice 7:** about 10 cents expected (low 5, high about 47): 2 checklists $0.001, reviewer 1 to 4 rounds (2 per try, 2 tries) $0.06 to $0.22 (high $0.46), UAT $0.002, Karen as today.
- **Azure:** 2 extra copies per release and the 13-minute watch, about $0.03 per release at 0.5 vCPU and 1 GiB, expected to stay inside the monthly free grant; metric reads are free at this volume.
- **GitHub:** runner minutes (mutation, coverage, the 13-minute watch) are free only while the repo is public.
- **Build:** $0 in money, on the owner's Claude Code subscription (the one these sessions run on); about 30M tokens for the three slices left, mostly cache reads.
- **Budget and enforcement:**
  - Two OpenRouter keys: the runner's (`.env` `OPENROUTER_API_KEY`: trials on the PC, the coder and the reviewer) and `KAREN_OPENROUTER_KEY` (the GitHub jobs: checklists, Karen, UAT).
  - The owner tops up and sets each key's credit limit: runner $1.70, Karen $0.30. After setting each, I read the key's `limit_remaining`, since a limit may count usage already on the key, and raise it with the owner if it is short.
  - Spend is checked after every trial batch against the slice budget; at a slice budget I stop and ask.

## FinOps review (2026-12-23, finops-review)
Verdict: CHANGES_NEEDED
Estimate (low / expected / high): lines 2,550/2,760/3,600 (code 1,300/1,410/1,800; tests 1,250/1,350/1,800; merged so far about 710 code and 704 tests in PRs #47, #48, #49, #51, #52); tokens (OpenRouter trials) 5M/10M/20M, plus build on the subscription about 20M/30M/50M; cost $0.55/$0.94/$2.02 (trials only; $1.86 high if the slice 7 guard holds at $0.10 a reviewer run)
Budget: $2.00 on trials, split runner key $1.70 and Karen key $0.30. Total high $2.02 is just over the cap, or $1.86 with the guard. The runner key's high is $1.79 to $1.95 against its $1.70 limit. The Karen key's high is about $0.07 against $0.30, so the headroom sits on the key that doesn't need it
Prices: deepseek/deepseek-v4.1-flash-1214 $0.019/$0.13; deepseek/deepseek-v4-pro-0813 $0.66/$1.98 (cache read $0.022); deepseek/deepseek-v4.1-flash-1017 $0.098/$0.294; qwen/qwen4-35b-a3b $0.02/$0.15; all per 1M tokens in/out (https://openrouter.ai/api/v1/models, checked 2026-12-23; the plan's prices match). Azure Container Apps East US: $0.000024 per active vCPU-second, $0.000003 per GiB-second (https://prices.azure.com/api/retail/prices, checked 2026-12-23); 2 copies x 15 min at 0.5 vCPU and 1 GiB = $0.027 per release, as the plan says
Checked and holding: per-run costs (Karen $0.0024, checklist $0.0006, UAT $0.002, reviewer $0.056, high $0.115, coder $0.045); one pass per slice ($0.071, $0.106, $0.617); slices 4 and 5 rows and the plan's total $0.53/$0.92/$1.79 as the plan counts runs; pinned ids in the plan and the spec; both keys named, with `limit_remaining` read after each limit is set; lines (merged slices came in at or under estimate; left 660 code and 650 tests is believable); build on the named subscription
Issues:
1. Slice 7's live round is priced as 1 coder run and 1 reviewer run. The runner's loop (`runner/work.py`: `_REVIEW_ROUNDS = 2`, `_KAREN_TRIES = 2`, one more coder run when the checks fail) runs 1 to 2 reviewer runs and 1 to 4 coder runs per try, and a V4 Pro reviewer that finds something uses the second round. A plausible high for one try (2 reviewer runs, 3 coder runs, 1.5x tokens) is $0.45, not $0.20. Slice 7's high becomes $1.48 ($1.32 with the guard), its runner part $1.30 to $1.46 against a $1.10 slice budget, and the runner key's high $1.79 to $1.95 against its $1.70 limit. The key limit would stop slice 7 partway through its live ticket. The guard's $0.10 also assumes 1 live reviewer run and 1 coder run. -> (a) Count the live round as 2 reviewer runs and 3 coder runs. (b) Set the guard to (slice budget - live coder high - checklists and Karen) / reviewer runs = (1.10 - 0.20 - 0.02) / 11, about $0.08 a run. Slice 7's runner high is then $1.08, the runner key's high $1.57 (8% headroom) and the total high about $1.64 (18% headroom). (c) Before the live ticket, read the runner key's `limit_remaining`; if it is under $0.45, stop and ask. Or (owner's call) move $0.15 of limit from the Karen key to the runner key: runner $1.85, Karen $0.15.
2. Minor: "the app's `max_turns` for coder and reviewer" is wrong for the reviewer. Its cap is fixed at `_REVIEWER_TURNS = 60` (`runner/work.py`); the coder's is `max_turns = 80` in `apps/notes-api/factory.toml`. -> Fix the sentence.
3. Minor: the cost per ticket counts the reviewer at "1 to 3 rounds". The loop allows up to 4 reviewer runs per ticket (2 per try, 2 tries), and a second try repeats the checklists and UAT. -> Say "1 to 4 runs", with the high at about $0.47.
4. Minor, carried over: the slices table (the "About" column) still says 250 for slice 5, against about 370 in "Lines". -> Change it to 370.
Cheaper path: none found. The 0813 snapshot's cache-read price ($0.022, 30x under its input price) lowers agentic reviewer runs on its own, and the plan's figures leave it out, which is conservative. Cutting reviewer trial runs below 9 weakens the "at least as good as Qwen" check.
