# black-factory: stringent verification, because nobody reads the code

- **Size:** Large
- **Status:** brief and architecture approved by the owner 2026-12-20, with the decisions below. Program design and slices next
- **Builds on:** `2026-12-14-black-factory-design.md` (ticket to merge) and `2026-12-17-black-factory-deployment-design.md` (deployment). Where this differs, see "Changes to the approved specs"

# Part 1: Product brief

## Principle (owner, 2026-12-20)
In a black factory no person reads the code. So every question a reviewer, a tester or a release manager would ask must be answered by a check: code quality, features, functionality, contract, production. And no single check may be the only thing standing between a mistake and production.

## Problem
Today one agent, Karen, carries most of that weight, and she grades her own exam:

| Hat Karen wears | When | Today |
|---|---|---|
| Spec judge | before the merge | checks the code against spec, design and plan |
| Test auditor | before the merge | breaks code by hand to see whether the tests notice |
| Scope guard | before the merge | flags what nobody asked for |
| Acceptance tester | after the merge | tests the running build from the outside |
| Release gate | after the merge | her go alone moves traffic |

- **She writes the list she grades.** A requirement she leaves out is never checked, and nothing notices.
- **One point of failure.** If her model misreads the spec, all five checks miss the same thing.
- **Mechanical work done by a model.** Test auditing and contract checking are deterministic questions, answered slower and differently each run by a model.
- **The reviewer shares her model,** so two "independent" checks share blind spots.
- **Whole areas have no check at all:** test coverage, dependency safety, and production after the switch, where one `/health` call is all there is.

## Success
- Each area in the matrix below has at least two independent checks, and at least one of them is deterministic.
- Every requirement Karen judges comes from a list written before the code, from the documents only. A report that leaves one out is a no, by script.
- Four testers have explicit roles and their own report on the PR: UAT tester, mutation tester, contract tester, and Karen as judge.
- After traffic moves, production is watched for a set time, and a rise in server errors moves the traffic back without a person.
- Karen's and the reviewer's trials still pass: good changes approved, every planted mistake caught.

## Scope
- **In:** the checklist writer; the UAT tester; the mutation and contract testers; stricter code-quality gates (lints, coverage, dependency audit); an endpoint rule; a watch window after the switch; the reviewer on another model; updated trials.
- **Out:** a database; load and performance tests; security scanning beyond dependencies; gradual rollout by percentage; a human-facing dashboard.
- **Screens:** none. Each station posts its own result on the PR or the run.

## Decided by the owner
- Karen wears too many hats; split them (2026-12-20).
- Explicit roles: UAT tester, mutation tester, contract tester, and Karen (2026-12-20).
- The mutation and contract testers are tool stations, not agents: same answer every time, no cost, and no model that can excuse a finding (2026-12-20).
- The aim is stringent checks on code quality, features, functionality and production (2026-12-20).
- DeepSeek and Qwen models only (2026-12-20). Assignment in "Models".
- Trials capped at about $2 with the cheaper paths; the checklist writer on V4.1 Flash; missed mutants block now that the good trial changes leave none (2026-12-23).
- The open decisions as proposed: missed mutants report-only first; coverage floor 80% of changed lines; watch window 10 minutes, any 5xx moves traffic back; the route-string rule is added (2026-12-20).

## Approaches considered
| Way | Trade-off |
|---|---|
| **A verification matrix: explicit stations, deterministic where the question is mechanical, agents only for judgement** (owner's direction) | More stations, each simple and testable. No area rests on one check |
| A second judge agent next to Karen | Two model calls per check, still a self-written list, still no coverage, dependency or post-release checks |
| A stronger model for Karen | 20 to 100 times the cost per run, and still one point of failure grading its own exam |

# Part 2: Architecture

## The verification matrix
`●` new, `○` exists today, `✱` changed.

| Area | Deterministic checks | Agent checks |
|---|---|---|
| **Code quality** | ○ format; ✱ lints: clippy with a stricter, named set; ● test coverage floor on changed code | ✱ reviewer, on another model |
| **Dependencies** | ○ new or changed dependency needs the owner; ● dependency audit: known vulnerabilities, licenses, banned crates | |
| **Feature (the ticket)** | ○ done test must fail first and pass at the end | ✱ Karen against the frozen checklist |
| **Tests are real** | ● mutation tester on the changed code | ✱ Karen reads the tests |
| **Scope** | ○ file and risk rules; ● endpoint rule (`openapi.json` against the spec) | ○ Karen's "nobody asked for" |
| **Contract** | ○ changed endpoints need the owner; ● contract tester on the running build | |
| **Functionality as a user sees it** | | ● UAT tester on the running build; ✱ Karen on the running build |
| **Production** | ○ `/health` before traffic; ○ `/health` after the switch, switch back; ● watch window: server errors after the switch, switch back | |

## The four testers
Each has its own role, its own report on the PR or the run, and its own pass or fail. A failure from any of them is a no.

| | UAT tester | Mutation tester | Contract tester | Karen |
|---|---|---|---|---|
| **Kind** | agent | tool (`cargo-mutants`) | tool (Schemathesis) | agent, the judge |
| **When** | after the merge | before the merge | after the merge | before and after the merge |
| **Runs on** | its own copy of the new version | the sandbox, no network | its own copy of the new version | her own copy after the merge |
| **Sees** | ticket, spec, the running app; no code | the PR's diff and the app | `openapi.json`, the running app | documents, ticket, the frozen checklist, every other tester's report; code before the merge, the running app after |
| **Question it answers** | Does it work the way a user expects? | Would the tests notice if the changed code were wrong? | Does every endpoint answer as `openapi.json` declares? | Is every requirement on the checklist proven? |
| **Blocks** | yes | report only at first, then yes | yes | yes, through the script |

### UAT tester
- **Different from Karen:** Karen proves requirements one by one. The UAT tester uses the app the way a person would, along the ticket's goal and everyday flows: add several notes, read one, delete one, read the list, try the obvious wrong things.
- **Its own copy,** so its data never meets Karen's and the copy starts empty.
- **Report:** each flow it tried, the requests and answers, and what surprised it. Anything that contradicts the spec or the ticket is a failure; surprises the documents don't settle are listed for Karen, who decides.
- **Tool:** `call_app`, the same one Karen uses, on its copy's address.

### Mutation tester
- `cargo mutants --in-diff <the PR's diff>`: mutates only the functions the change touched, then builds and tests each mutant.
- **Outcomes:** caught, missed (the tests didn't notice), unviable, timeout.
- **Report only at first, then block** once the trial's good changes are shown to leave no missed mutants (decided). Exceptions only through `mutants.toml`, added to the risky paths, so only the owner can approve one.
- In the sandbox, no network, no keys. Pinned to one exact version.

### Contract tester
- **Schemathesis** reads `openapi.json` and sends generated requests to its own copy, with the tester's login.
- **Checks, chosen rather than all:** `not_a_server_error`, `status_code_conformance`, `content_type_conformance`, `response_schema_conformance`. Schemathesis turns on every check by default, including malformed-data checks that a correct `notes-api` answers with the framework's standard errors, which `openapi.json` doesn't declare. The final set is what a correct build passes with zero failures.
- Capped in examples and time; pinned to one exact version.

### Karen, the judge
- **Proves the frozen checklist,** item by item, with evidence; she may add items (`K1`, `K2`), never drop one. See "The checklist".
- **Reads every tester's report** before she answers. A failed tester is a no whatever she finds; a report that contradicts what she saw is a finding.
- **Before the merge** she has the code and the sandbox, as today. **After the merge** she has only `call_app` on her copy, as today.
- **Her report decides through the script,** `decide`: every checklist item proven, every tester passed, nothing nobody asked for.

## The stations
| Station | Kind | Runs on | Sees | Job |
|---|---|---|---|---|
| Checklist writer | agent, new | Karen's job, before her | documents, ticket; **no code** | lists every requirement, numbered, with its source and how it shows |
| Reviewer | agent, changed model | the runner, on the PC | code, documents, ticket | finds what to fix, readability included |
| Mutation tester | tool, new | checks workflow, in the sandbox | the diff | `cargo mutants --in-diff`: which changed lines the tests don't notice when altered |
| Code-quality gates | tools, new and changed | checks workflow, in the sandbox | the app | stricter clippy, coverage floor on changed code, dependency audit |
| Endpoint rule | rule, new | rules job | `openapi.json`, `spec.md` | every endpoint in `openapi.json` is named in the spec |
| Contract tester | tool, new | Karen's job, after the merge | `openapi.json`, its own copy | Schemathesis: status codes, content types and bodies as declared |
| UAT tester | agent, new | Karen's job, after the merge | ticket, spec, its own copy; **no code** | uses the app the way a user would, along the ticket's goal and everyday use |
| Karen | agent, changed | before and after the merge | documents, ticket, code before / app after, **every report** | proves the frozen checklist; her report decides, through the script |
| Watch window | tool, new | switch job | Azure's request counts | after the switch, waits a set time; a rise in server errors moves traffic back |

## Main flow, ticket to production
1. The runner picks up the ticket. The done test must be formatted and must fail, as today.
2. Coder and reviewer work, as today. The runner also runs the mutation tester and the code-quality gates on its own copy, and gives their findings to the coder, so most are fixed before the PR exists.
3. The PR opens. On GitHub, in parallel:
   - **checks:** format, stricter lints, tests, coverage floor, dependency audit, mutation tester
   - **rules:** files and risks, endpoint rule
   - **Karen's job:** checklist writer, then Karen proves the list, reading the mutation report too; then `decide`
4. Merge, build and stage. Stage adds **four copies** of the new version: Karen's two tries, the contract tester's and the UAT tester's.
5. After the merge, in Karen's job: **contract tester**, then **UAT tester**, then a checklist from the merge commit's documents, then **Karen** on her copy, reading both testers' reports. Any failure is a no.
6. Her go: traffic moves; `/health`; then the **watch window**. A rise in server errors moves traffic back and opens the usual issue.

## The checklist
- **Written from the documents only,** before any code is judged, so the code cannot shape what is checked.
- **Each item:** number, source, the requirement in one sentence, how it shows.
- **Before the merge it covers the ticket's plan item; after the merge, every endpoint the spec names.** What the change could break elsewhere is Karen's to add, as `K1`, `K2`.
- **Only what can be observed:** through code and tests before the merge, through HTTP alone after it. Without this rule the writer would list "notes are lost when the server stops", Karen couldn't prove it, and `decide` would stop a good build. It is the rule that made her running-app trial pass.
- **No invented items:** each one quotes the sentence it comes from. The trials count items the documents don't support.
- **`decide`** goes only if every number is in Karen's report, proven, with evidence; and every station's report passed.

## Code-quality gates
- **Lints:** clippy with a named, stricter set on top of today's `-D warnings`, chosen for readability and correctness, such as limits on function length and complexity, no `unwrap` outside tests, no silenced lints without a reason. The set lives in the app's `Cargo.toml` `[lints]` table, which is already a risky path.
- **Coverage floor:** line coverage of the changed code, measured in the sandbox; below the floor blocks. The floor is a setting in `factory.toml`, a risky path.
- **Dependency audit:** known vulnerabilities, allowed licenses and banned crates, from a pinned advisory database. Runs on every PR, also when no dependency changed, because new advisories appear.

## Endpoint rule
- Every `METHOD /path` in `openapi.json` must be named in backticks in `spec.md`. One that isn't blocks the PR.
- **What it does not catch:** a route in the code that `openapi.json` doesn't list at all, such as the trial's planted `/notes/count`. Today only Karen, reading the diff, catches it.
- **Route-string rule** (decided): a second rule compares the route strings in `src/` with `openapi.json`. Cheap and deterministic; it reads source as text, so an unusual way of adding a route slips past it, and Karen still reads the diff.

## Watch window
- After the switch and the `/health` check, the switch job waits a set time (proposal: 10 minutes) and reads the app's request counts by status from Azure.
- **Server errors above a threshold** (proposal: any 5xx from the new version) move traffic back and fail the job, which opens the usual issue.
- **No traffic, no signal:** with no visitors the window passes. The contract and UAT testers have already run real requests against the same build.
- **The deployer's role needs to read metrics** for the app; setup adds that.

## Models
DeepSeek and Qwen only (owner, 2026-12-20). The pairs that matter most get different models: the list writer and its grader, and the two judges of the code.

| Role | Model | Why |
|---|---|---|
| Coder | DeepSeek V4.1 Flash | unchanged |
| Reviewer | **DeepSeek V4 Pro** (`v4-pro-0813`, on DeepSeek's own endpoint) | other family than Karen; other model than the coder |
| Checklist writer | **DeepSeek V4.1 Flash** (`v4.1-flash-1214:floor`, the cheapest provider) | other family than Karen, who grades the list; Flash, not V4 Pro, by the owner's choice (2026-12-23) |
| UAT tester | DeepSeek V4.1 Flash (`v4.1-flash-1214:floor`) | other family than Karen; it never sees the coder's code |
| Karen | Qwen4 35B A3B (`:floor`, the cheapest provider) | unchanged model; her trials pass on it, and slice 4's trials measure her on the pinned provider |

- The reviewer and the coder share a family, not a model. That is the weakest pair, and the price of two families.

## Changes to the approved specs
1. Karen proves a list written from the documents; she no longer chooses the requirements.
2. `decide` also requires every checklist item and every station's pass.
3. New required checks before the merge: mutation tester, stricter lints, coverage floor, dependency audit, endpoint rule.
4. Stage adds four copies. Contract tester and UAT tester run before Karen after the merge.
5. A watch window follows the switch.
6. The reviewer runs on DeepSeek V4 Pro instead of Qwen.

## Accepted risks
- **The checklist writer can miss a requirement.** It reads the documents only, so a miss is a gap in the documents or in its reading, not something the code steered. Karen and the UAT tester may still find it.
- **Equivalent mutants** need an owner-approved exception.
- **Longer checks:** mutation tests and coverage add minutes to every PR that changes code.
- **The watch window sees nothing without traffic,** and it delays the end of each release by its length.
- **More stations, more false alarms.** Each one is tuned on the trials before it blocks.

## To prove first
- `cargo-mutants` works with tests that start the app's own binary (`CARGO_BIN_EXE_...`), offline in the sandbox, within 10 minutes on a typical diff.
- The four good trial changes leave no missed mutants; blocking waits for that.
- A correct `notes-api` passes the chosen contract checks with zero failures; then the checks find the planted mistakes `openapi.json` describes.
- Coverage on changed code can be measured in the sandbox, and today's app meets the proposed floor.
- The stricter lint set passes on today's code, or the code is fixed first in its own PR.
- The dependency audit works offline from a pinned database.
- Azure's request counts by status code can be read for one version, by the deployer, within the window.
- The checklist writer: how much two runs differ, and how many items it invents.
- DeepSeek V4 Pro returns the reviewer's and the writer's answer formats reliably through Goose.
- The UAT tester finds the planted mistakes that show in use, and passes the good app.

## Size and cost
- **Lines:** about 2,500 in total: code about 1,200, tests about 1,300, across seven slices (estimate refined in the program design, `plans/2026-12-20-black-factory-verification.md`).
- **Cost per ticket:** about 10 cents extra expected, 5 to 47 cents (recomputed in the plan, 2026-12-23).
  - checklist writer, twice: about 0.1 cents (`v4.1-flash-1214:floor`, $0.02 / $0.10 per 1M at its cheapest provider, about 20,000 tokens in and 2,000 out each)
  - reviewer on `v4-pro-0813`: about 6 cents a round (high 12), up to four rounds (2 per try, 2 tries)
  - UAT tester: about 0.2 cents (`v4.1-flash-1214:floor`, $0.02 / $0.10 per 1M, about 80,000 tokens in and 4,000 out)
  - tools: no model cost; GitHub's runners are free for public repos
- **Cost to build and test:**
  - building: $0 (subscription)
  - trials: about $1.08 expected, $1.89 high, cap about $2.06 (workings in the plan)
- **Budget:** about $2.06 on trials, enforced by credit limits on the two OpenRouter keys: runner $1.96, Karen $0.10 (owner, 2026-12-23).

## Proposed order of slices
Details come with the program design.
1. **Code-quality gates and endpoint rule:** no models, quickest gain.
2. **Mutation tester:** prove the open points, then report-only.
3. **Checklist writer and Karen on the frozen list,** with her trials.
4. **Contract tester and UAT tester** on their own copies.
5. **Watch window** after the switch.
6. **Reviewer on DeepSeek V4 Pro,** with its trial; then mutation blocking, once the trials allow it.

## Decisions (owner, 2026-12-20)
| Decision | Decided |
|---|---|
| Missed mutants | Report only at first; block once the good trial changes leave none |
| Coverage floor | 80% of changed lines; a setting in `factory.toml` |
| Watch window | 10 minutes; any 5xx from the new version moves traffic back |
| Routes in the code that `openapi.json` leaves out | Add the route-string rule (catches the trial's `/notes/count`; can be bypassed by unusual code) |
| Models | DeepSeek and Qwen only, as in "Models" |

## Facts checked 2026-12-20
- cargo-mutants 27.1.0: `cargo install --locked cargo-mutants`; `--in-diff` takes a diff file; outcomes caught, missed, unviable, timeout; results in `mutants.out` (mutants.rs).
- Schemathesis supports OpenAPI 3.1; `--header` on every request; all checks on by default and selectable; `--max-examples` and `--max-time` limit a run (schemathesis.readthedocs.io).
- OpenRouter prices per 1M tokens, in / out: qwen4-35b-a3b $0.02 / $0.15; deepseek-v4.1-flash $0.098 / $0.294; deepseek-v4-pro $0.881 / $1.508.
- Updated 2026-12-23 (pinned ids, per-provider prices, the plan's "Size and cost"): `qwen/qwen4-35b-a3b:floor` $0.02 / $0.15; `deepseek/deepseek-v4.1-flash-1214:floor` $0.02 / $0.10; `deepseek/deepseek-v4.1-flash-1017` $0.098 / $0.294; `deepseek/deepseek-v4-pro-0813` on DeepSeek $0.66 / $1.98, 2x on weekdays 01:00-04:00 and 06:00-10:00 UTC. Azure's `Requests` metric splits by `revisionName` and `statusCodeCategory` (`5xx`) and lags about 2 minutes.
- This repo: checks run `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo test`; `rules/endpoints.py` compares `openapi.json` before and after; `rules/risks.py` holds the risky paths, `Cargo.toml` included.
- Not yet checked against documentation: the coverage and dependency-audit tools and Azure's metrics API. They are named in the program design after checking.
