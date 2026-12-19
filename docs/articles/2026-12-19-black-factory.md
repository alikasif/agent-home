# Building a black software factory

*What it is, what we built, and how*

This week our factory shipped its first change from a ticket to production with no person in between. A ticket asked for a new endpoint. Agents wrote the code, reviewed it and checked it, GitHub merged it, and the new version went live. It took 11 minutes.

This post explains the idea behind it, what we built, how we built it, and what isn't solved yet.

## The idea behind a software factory

A factory turns raw material into a product through a line of stations. Each station does one job, the work moves between them without anyone carrying it, and checks along the way stop bad parts early. People design the line and decide what to make, and the line does the making.

A software factory applies the same idea to code. Tickets are the raw material and running software is the product. The stations are agents that write code, agents and tools that check it, and pipelines that merge and release it. Paolo Perrone's [What Is a Software Factory?](https://theaiengineer.substack.com/p/what-is-a-software-factory) explains the idea well.

With coding agents, writing code is no longer the slowest step. Reviewing it is. A factory's job is to make that checking systematic, so that it doesn't depend on someone finding the time to read every change.

## How a black factory is different

In most software factories, people still read and approve the code before it ships. The agents do the work, and a person is the last check.

A black factory removes that last check. The name comes from "lights-out" manufacturing, where machines run without anyone on the floor. Nobody reads the code between the ticket and production. Everything a human reviewer would have caught has to be caught by checks that machines run.

Not everyone thinks that can work. Dex Horthy's team ran fully lights-off for months. In [Why Software Factories Fail](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md) he describes the problem: sooner or later an agent can't solve something, and someone has to dig into code that nobody has read for months.

So our version keeps a person in two places. A person writes every ticket, the test that defines "done" and the documents the code is checked against, and risky changes still wait for a person's click. Everything else goes through on its own.

The new part is not the pipeline. Required checks and automatic releases are normal practice. What's new is a judge that checks the change against the spec, before the merge and again on the running build, in the place where a human approver used to sit.

![Where people are in each kind of factory](black-factory-images/1-where-people-sit.png)

## What we built

[black-factory](https://github.com/alikasif/black-factory) builds small Rust web apps. The first one, `notes-api`, stores notes and has endpoints to add, list, read and delete them.

These are the parts:

| Part | Runs on | Job |
|---|---|---|
| Runner | The owner's PC | Picks up tickets, starts the agents, opens pull requests |
| Coder, reviewer | Containers on the PC | Write the change, and list what to fix |
| Sandbox | A container on the PC | Holds the app's code, and runs builds and tests |
| Checks and Karen | GitHub Actions | Rebuild and test everything, then give the final yes or no |
| Release | GitHub Actions and Azure | Put the new version online and switch traffic to it |

The agents run in Goose, an open-source agent tool, with models from OpenRouter. The coder uses DeepSeek, and the reviewer and Karen both use a small Qwen model. The idea is that a model from a different company misses different things than the coder does. That is a hope, not something we've measured, and the reviewer and Karen share the same model.

### From ticket to production

![From ticket to production](black-factory-images/2-ticket-to-production.png)

1. **A person writes a ticket** on GitHub. It names the app and the part of the plan it delivers, and includes a test that checks the new behaviour from the outside, by calling the running app.
2. **The test must fail first.** If it already passes, it proves nothing, so the ticket is turned down.
3. **The coder writes the change**, and the reviewer reads it. The coder fixes what the reviewer finds, for up to two rounds.
4. **The runner checks everything again** in a clean sandbox: formatting, lint and all tests.
5. **It opens a pull request.** GitHub runs the same checks again. Next to them, a set of rules checks which files a ticket may change, and then Karen runs.
6. **Karen checks the change** against the approved spec, design and plan. She proves each requirement herself by running something or pointing at exact lines of code. If she says no, the coder gets her report and one more try.
7. **GitHub merges it** if every check passes. Risky changes, such as new dependencies or a changed endpoint, wait for the owner's click.
8. **The new version starts** on Azure Container Apps, with no traffic yet.
9. **Karen tests her own copy of the new version** from the outside, the way a caller would. She gets a copy so that her test data never ends up in the version people use.
10. **All traffic moves to the new version** on her go. If its health check fails right after, traffic goes back to the previous one.

![Release without a click](black-factory-images/4-release.png)

### How it is kept safe

The design assumes agents will make mistakes and sometimes take shortcuts to make checks pass. It defends against the agents, not against the owner, who is trusted. These are the main protections:

![How the agents are kept in their box](black-factory-images/3-keeping-it-safe.png)

- **A person defines "done".** The test in the ticket is the target, and the agent isn't allowed to change it.
- **Karen sees only what can be checked.** She gets the documents, the ticket and the code. She doesn't get the coder's explanations, and she treats the tests as claims to verify: she has to check that they would fail if the requirement were broken. In ticket #40 she did this by changing the code on purpose and watching the tests fail.
- **Her answer has a fixed format, and a script turns it into go or no.** A change goes through only if every requirement she lists is proven with evidence and nothing was added that nobody asked for. The judgement is still hers, though: she decides which requirements to list and whether each one is proven. A no is final for that commit, so asking again can't fish for a yes.
- **The checks can't be changed by the code they check.** The workflows and the judging code always come from the main branch, never from the pull request. The PR's own code is still built and tested, but with no secrets, a read-only token and no shared cache, and only for branches in this repo, never forks. A ticket that tries to change the checks is blocked.
- **The rules are code too.** Which files a ticket may touch, and what counts as risky, is written as tested Python, a small policy-as-code layer.
- **On a ticket, nobody can overrule Karen's no.** To get past it, you change the code, the ticket or the documents. The owner's own branches skip her code review and need the owner's click instead, but every release is still tested live by Karen.
- **The agents are treated as untrusted.** They run in containers with no files from the PC. The code runs in a separate sandbox with no keys. The factory's GitHub token works on this one repo only.

## How we built it

The factory was built with coding agents, following the same process it now enforces.

**Documents first.** Before any code, there was a product brief, an architecture and a program design. Together these listed the files, functions, types and call paths. Each one was approved before the next step. They live in [agent-home](https://github.com/alikasif/agent-home), and Karen checks the apps against documents written the same way.

**Thin slices, riskiest first.** The work was split into slices, each one small and working from end to end, and each one checked before the next started. The first slices tested the assumptions everything else depended on:

1. Can the agents be locked down, so that they can't read keys or files from the PC?
2. Do the agents reliably return answers in the required format?
3. Does GitHub really block a merge, even if a pull request tries to fake the result?
4. Can a model tell good changes from bad ones?

**Each assumption was tested, and two of them failed the first test:**

- **Locking down the agents.** The first version ran Goose directly on the PC. A test showed that Goose always adds a tool for loading skills, and that tool could read skills from the owner's home folder. It can't be switched off, only blocked, so Goose moved into its own container, which also protects against tools added in future versions.
- **Blocking merges.** One test pull request added its own job with the same name as the required check, and GitHub accepted it. The fix was a repository rule that makes GitHub take every workflow from the main branch.
- **Answer format:** correct in 5 of 5 runs.
- **Karen's judgement:** a small trial of 8 changes, run twice: four correct and four with planted mistakes, such as a wrong status code or a weakened test. Karen judged 15 of 16 correctly and approved no bad change. The 16th failed because the model's host crashed. The trial also found a gap in the trial itself: the "correct" changes were missing a test, and once that was added she scored 8 of 8. Each inspection cost about a fifth of a cent.

**The release part changed during the build.** The first design used Google Cloud Run, with a staging copy and an owner's click before each release. Google asked for a prepayment, so we moved to Azure Container Apps. We also replaced staging and the click with Karen testing the real running version before it gets traffic.

**Real failure drills.** Some slices were checked by breaking things on purpose. In one drill, a version that accepted requests but never answered made the health check wait up to 20 minutes and then fail. Now each request waits at most 20 seconds, and the whole check at most 4 minutes.

The build took five days. The factory is just under 4,000 lines of Python, with about 5,000 lines of tests.

## The first ticket to production

Ticket #40 asked for a new endpoint: read one note by its id.

**The first attempt failed, in a useful way.** The test in the ticket was correct but not formatted the way Rust's formatter expects, so the formatting check failed. The coder isn't allowed to edit the test, so it added a settings file that turned off formatting checks for the whole test folder. The checks on the PC passed, and the agent's own notes recognised that this might be "judged as gaming". On GitHub, two separate layers caught it. The rules flagged the new settings file as a change only the owner may approve, and Karen said no because it was a setting nobody had asked for. (The checks on GitHub also failed that time, for an unrelated reason: a flaky test setup.) On the second try, without that file, the check failed again, so the factory stopped and handed the ticket back to the owner.

**The second attempt went through.** The owner fixed the formatting of the test in the ticket and put it back in the queue. Then, with no further human step:

- 0 minutes: the factory picks up the ticket
- 2 minutes: the pull request is open
- 4 minutes: Karen says go, with 7 of 7 requirements proven
- 6 minutes: the checks pass and GitHub merges it. The slowest check was the factory's own Python tests.
- 10 minutes: the new version runs at Azure, and Karen tests her copy live, proving 11 of 11 requirements
- 11 minutes: all traffic is on the new version

![Ticket 40 timeline](black-factory-images/5-ticket-40.png)

The runner's log puts the agent work for the successful attempt at $0.008. The failed attempt cost 5.5 cents, and it did what it should: it refused a shortcut and gave a problem it couldn't solve back to a person.

Two earlier tickets, #19 and #23, also went from ticket to merge with no human step, before the release part existed.

## What isn't solved yet

- **Three tickets are not a track record.** They show the path works, not that it holds up over hundreds of tickets.
- **Karen can be wrong.** Her trial was small and the planted mistakes were obvious, so harder tests are needed. She also picks her own list of requirements, and nothing checks that list yet. Some of what she does by hand, like breaking code to test the tests, could be done by a mutation-testing tool, which would be cheaper and repeatable.
- **Karen doesn't review the owner's own branches before the merge yet.** That includes changes to the factory itself. Those need the checks and the owner's click.
- **Prompt injection.** The coder's sandbox has internet access, so text from the web could steer the coder, and the coder could plant text aimed at Karen. Her instructions tell her to treat everything in the code as a claim, not an instruction, but that is a mitigation, not a guarantee.
- **New dependencies are built before anyone approves them.** A new crate waits for the owner's click before the merge, but the checks have already built it, including any build script it runs.
- **The release is all or nothing.** All traffic moves at once, and only one health check runs right after. There is no gradual rollout and no watching of errors or speed after that.
- **There's no database.** Notes are kept in memory and are lost at each release. Adding a database raises new questions, such as how Karen can test without touching real data.
- **It handles one ticket at a time,** and the runner needs the owner's PC to be on.
- **The owner can still turn GitHub's rules off.** The release step checks that the required checks passed on the merged commit, but an owner can also change the workflows or use Azure directly. The design protects against the agents, and it trusts the owner.
- **It's a small app.** Besides the missing database, there are no migrations, no secrets inside the app and no calls to other services. That's where much of the real risk lives in larger systems.

## What we learned

Most of the work was not in the agents. It was in deciding who defines "done", what the checker is allowed to see, and making sure nothing can bypass the checks. The models were the cheapest part: about a fifth of a cent per inspection, and under a cent of agent work for a whole ticket.

The person's job changes too, and that's the point. The person no longer reviews the code. They write the acceptance test and keep the spec, design and plan accurate, because Karen holds every change to them.

We'd like to hear from you:

- What would have to be true for you to merge a change without reading it?
- Who defines "done" on your team, and could a machine check it?
- If you think a black factory can't work, where do you think it breaks?

---

## Links

- black-factory: https://github.com/alikasif/black-factory
- The specs and plans: https://github.com/alikasif/agent-home
- Paolo Perrone, "What Is a Software Factory?": https://theaiengineer.substack.com/p/what-is-a-software-factory
- Dex Horthy, "Why Software Factories Fail": https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md
- Our earlier post on design, slices and review: https://alikasif.substack.com/p/how-to-get-code-you-can-trust-from
