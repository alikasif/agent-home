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
| 5 | Contract tester and UAT tester on their own copies; trials | 250 | **yes** |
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

- **Slice 6:** in review (PR #52), done before slices 4, 5 and 7 because it needs no credit. Proved first: the `Requests` metric splits by `revisionName` and `statusCodeCategory`, the category is `5xx`, and requests show up about 100 s late (6 of 7 probe requests counted). Deviations:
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
- **Lines:** about 1,200 of code and 1,300 of tests across the seven slices.
  - per slice, code + tests: 1: 120 + 150; 2: 250 + 300; 3: 150 + 150; 4: 250 + 300; 5: 250 + 250; 6: 150 + 150; 7: 40 + 50
- **Cost per ticket:** about 10 to 15 cents extra (spec, "Size and cost").
- **Cost to build and test:** $0 to build (subscription); trials about $0.60 to $1.00 in slices 4, 5 and 7.
- **Budget:** the owner adds credit before slice 4. Stop and ask at $1.00 spent on trials.

## FinOps review (2026-12-20, finops-review)
Verdict: CHANGES_NEEDED
Estimate (low / expected / high): lines 2,500/3,100/4,000 (code 1,200/1,550/2,000; tests 1,300/1,550/2,000); tokens (OpenRouter trials) 3.3M/11M/31M, plus build on the subscription about 20M/40M/70M; cost $0.59/$3.85/$11.70 (trials only; build $0 only once the subscription is named)
Budget: $1.00 on trials (and about $0.95 left on the key). Expected is about 4x the cap, high about 12x; even the low case leaves no headroom
Prices: qwen/qwen4-35b-a3b $0.02/$0.15; deepseek/deepseek-v4.1-flash-1017 $0.098/$0.294 (cache read $0.0029); deepseek/deepseek-v4-pro $0.881/$1.508 (cache read $0.20), per 1M in/out (https://openrouter.ai/api/v1/models, checked 2026-12-20; the plan's prices match). Azure Container Apps East US consumption: $0.000024 per active vCPU-second, $0.000003 per GiB-second (https://prices.azure.com/api/retail/prices, checked 2026-12-20)
Basis: Karen measured at about $0.002 per agentic inspection on Qwen (plan 2026-12-14), so about 60k to 100k tokens per agentic run. Per run, expected (in/out): Karen 80k/5k = $0.0024; checklist 20k/2k = $0.021; UAT 80k/4k = $0.009; reviewer on V4 Pro 70k/5k = $0.069; live coder 400k/20k = $0.045. Runs per pass: Karen 18 before the merge (9 changes x 2) + 10 after it (5 seen from outside x 2) + 4 in the live ticket; one checklist per Karen run; UAT 10 + 1 live; reviewer 18 + 3 live; coder 1. Passes: low 1 (checklists reused, reviewer 9 runs), expected 1.5, high 2 with the high token counts.
Issues:
1. The trial cost of $0.60 to $1.00 has no workings and leaves out reruns after prompt tuning, failed runs (1 in 16 crashed at the host before) and slice 5's live ticket, which also pays for the coder, reviewer, checklists, Karen and UAT. Recomputed: $0.59/$3.85/$11.70. -> Add a table per slice of runs x passes x tokens x price, and set the cap to the high case of the scope you keep, or cut runs (see Cheaper path).
2. The reviewer on V4 Pro is priced at 5 cents a round, which means about 50k tokens. An agentic run costs about 60k to 150k tokens (Karen's measured runs), so $0.03/$0.07/$0.15 a round. Slice 7's trial (18 to 23 runs) alone is $0.70 to $3.40, more than the whole $1.00 cap. Per ticket: $0.05/$0.19/$0.53, not 10 to 15 cents. -> Measure one V4 Pro reviewer run (OpenRouter activity: tokens and cache hits) before slice 7, then restate the per-ticket cost and slice 7's budget.
3. The UAT tester is assumed at 30k tokens (0.5 cents). It is an agentic run like Karen's on the running app: about 80k tokens, about 0.9 cents. Small in dollars, but the assumption is unstated. -> State the tokens per run and the turn cap.
4. The checklist writer is assumed at 20k tokens in. The notes-api documents are about 1.5 KB (about 400 tokens), so input is mostly Goose's own prompt, while V4 Pro's output may include reasoning tokens, which the plan doesn't mention. -> State the prompt size and whether reasoning tokens are billed and counted.
5. Lines are too low for slices 2 and 5. Counted by component, slice 2 (coverage plus lcov parsing, the audit, report, quality_job on runner and GitHub, changed_lines, Dockerfile, karen.yml job, runner feedback, gate command) is about 400 lines of code, not 250, and slice 5 (contract, UAT plus its recipe, four copies, karen_check, deploy.yml, a UAT role in score.py) is about 370, not 250. Similar merged black-factory PRs: #5 merge rules 528 non-test lines, #35 azure-stage 600, #38 257. Not counted at all: the lint PR (`[lints]`, `deny.toml`, any Rust fixes), the recipes, workflow YAML, trial harness changes (`score.py`, `changes.py`) and README. -> Add them; restate as about 1,550 code (high 2,000) and tests to match.
6. "$0 to build (subscription)" doesn't say which subscription, and gives no build token estimate (about 40M expected over 7 slices and the lint PR, mostly cache reads). -> Name the subscription that covers the Claude Code build, and its rate-limit headroom.
7. "Stop and ask at $1.00" has nothing that enforces it, and the balance is checked only once per slice. -> After the top-up, set an OpenRouter credit limit on the key equal to the cap; give each of slices 4, 5 and 7 its own budget; check spend after every trial batch, not only before the slice; state the per-run cap (max_turns 60 for Karen and the trials, the app setting for the reviewer).
8. The Azure cost is missing: 2 extra copies per release plus the 10-minute window. At 0.5 vCPU and 1 GiB (Container Apps' default size; setup gives no size) x 2 copies x 15 minutes, that is about $0.03 per release before the monthly free grant, plus metric reads. -> State it, and say that it is expected to fall within the free grant.
9. The plan assumes GitHub Actions minutes are free (mutation and coverage on every PR), which holds only while the repo is public. The spec says so; the plan doesn't. -> State it next to the 15-minute watch item.
Cheaper path: (a) in the trials, write 4 checklists per scope and rotate them across the changes, not one per Karen run: about -$1.00 of $3.85 expected (about 27%), and it still measures variance. (b) Reviewer trial: 1 run per change first and a second only if the first passes, with the 5-run format check folded into those runs: about -$0.90 (about 24%). Together about $1.90 expected, still over $1.00, so the cap must rise too. (c) Owner's call: the checklist writer on deepseek-v4.1-flash-1017 (still another family than Karen) cuts checklist cost about 90%.
