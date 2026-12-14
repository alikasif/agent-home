# Control tower: email life record, slice 1 ("Needs you")

Status: approved 2026-12-13.

Marks: **[you]** = you decided it. **[call]** = my proposal, change anything.

## Context
- **[you]** The inbox holds a person's whole life: shopping, salary, taxes, reminders, people. It may know more about you than you do. You want it organised and used efficiently.
- **[you]** Four pains: noise, missed items, slow replies, chores created by mail.
- **[you]** The starting point each day is your own web app, which later becomes a control tower (WhatsApp and others).
- **Outcome of slice 1:** open one local page and see every bill, deadline and person waiting on you, with a suggested reply when you want one.

## Approval covers
1. Writing this design to `docs/superpowers/specs/2026-12-13-control-tower-design.md` (on a branch, in `agent-home`).
2. A sign-in test, now Task 1 of the plan because Google's docs settled the main doubt.
3. Writing the task-by-task plan in `docs/superpowers/plans/`, which you review before any product code.

## Scope
| | |
|---|---|
| **In** | Gmail read-only sync, "Needs you" page, reply suggestions, ask box, corrections, activity log |
| **Later slices** | Money, Purchases, Taxes, People pages; unsubscribe list; chore preparation |
| **Later projects** | Control tower sources (WhatsApp, calendar); mailboxes for agents (separate product, own brainstorm) |
| **Never in v1 [you]** | Changing Gmail in any way: no send, label, archive, delete or Gmail drafts |

**This fails if:** you still have to check Gmail "just in case", items can't be traced to an email, or mail content leaks.

## Approaches
| Approach | Trade-off | |
|---|---|---|
| A. Organise every email up front | Complete, but highest cost and rigid types | |
| B. Work out when asked | Quickest, but slow pages, shaky totals, no reminders | |
| **C. Organise what matters, search the rest** | Reliable and cheaper, but two paths to build | **[you] picked** |

## How it works
```
Gmail --read-only--> local copy (SQLite + text search)
                         |
                         +-> 1 rules: skip promos, social, forums     (no AI)
                         +-> 2 triage: sender + subject + snippet      (cheap model)
                         +-> 3 extract: full text -> items             (better model)
                         |
                  "Needs you" page        ask box (items first, then mail search)
```

**Items in slice 1** (each is its own plug-in folder)
- **Due:** bill or deadline, with date, amount and sender. Closes when you press Done.
- **Waiting:** a real person asked you something and you haven't replied. Who wrote last comes from the thread, not AI. Closes itself when you reply in Gmail.

**Behaviour [call]**
- Every item shows the sender's real address and links to its source email.
- Actions: `Done`, `Snooze`, `Wrong`. `Wrong` lets you fix the details or ignore that sender for that item type.
- Reply suggestions are written only when you click, using your recent replies to that person for tone. You copy them into Gmail.
- History: 12 months is synced for search, but only the last 60 days is turned into items, since older ones are mostly past. This cuts cost a lot.
- The first run shows an estimated cost and waits for your OK. A daily spending cap applies after that.
- Checks for mail every 5 minutes while running. If Gmail's change history has expired, it does a full re-sync.
- Sync or sign-in failures show as a banner with the last good sync time. An old list must never look current.
- Attachments aren't read yet. The item says "details in attachment".

## Safety and privacy
- **[you]** Cloud AI is fine; the record stays on this machine.
- **Gmail access [call]:** the `gmail.readonly` permission, so Google itself blocks changes.
- **Hostile mail:** email text goes to the model as data. The model has no web, shell or Gmail-changing tools. The ask box can only search local mail and items.
- **Display:** mail and AI output appear as plain text. No remote images, no clickable links from mail.
- **Scam bills:** a first-time sender asking for money gets a visible warning.
- **AI provider [call]:** OpenRouter (you already use it), with `data_collection: "deny"` and `zdr: true` on every call. Also set the account to "ZDR only", otherwise providers that keep data for abuse checks can still be used.
- **Local app:** listens on `127.0.0.1` only, checks the Host header, and protects form posts from other sites.
- **Storage:** data and tokens live in `~/.control-tower/`, outside any repo. Log files never contain mail text; the local activity page shows sender and subject. The database is not encrypted by the app, so check that Windows device encryption is on.

## Build choices [call]
- New folder `agent-foundry/control-tower`. Python 3.13 with uv, FastAPI with server-rendered pages, SQLite with FTS5. No agent framework: the ask box is a small tool loop.
- Models are set in config and chosen by the accuracy test below.

```
control-tower/
  src/control_tower/
    cli.py                 # entry point: login, sync, serve
    config.py
    record/                # shared types, SQLite store, text search
    sources/               # registry + base
      gmail/               # sign-in, sync, message parsing
    llm/                   # OpenRouter client, spending cap
    items/                 # registry + base
      due/                 # extraction prompt, rules
      waiting/             # thread check, extraction prompt
    pipeline/              # rules, triage, extract, scheduler
    assist/                # ask box, reply suggestions
    web/                   # routes, templates
  tests/                   # mirrors src
  evals/                   # accuracy test code (your mail is never committed)
```
**Dependency direction:** `record` imports nothing internal. `sources`, `llm` → `record`. `items` → `record`, `llm`. `pipeline` → `sources`, `items`, `llm`, `record`. `assist` → `record`, `llm`. `web` → `assist`, `pipeline`, `record`. Only `cli.py` imports everything.

**Adding WhatsApp or Money later** means a new folder under `sources/` or `items/`, with no core edits.

**Patterns to reuse (adapt, don't import across projects)**
- `newsletter_digest/src/newsletter_digest/gmail_mcp.py`: `html_to_text`, `prepare_email_text`, read-only tool filtering idea.
- `self-improving-harness/src/harness/memory/store.py`: SQLite + FTS5 store.
- `self-improving-harness/src/harness/metering/`: cost estimate and usage.
- Not reused: the Gmail MCP server. It asks for send and modify access and has no change-history sync in our wrapper.

## Risks
| # | Risk | Action |
|---|---|---|
| 1 | Sign-in expiring every 7 days (Google's Testing mode) | Use Google's **Personal mode**: its docs say it is [not subject to the 7-day expiry](https://support.google.com/cloud/answer/15549945?hl=en) and needs no verification. It needs a **new** Cloud project. Still to confirm in real use on day 8. Fallback: app password over IMAP (full access, so only our code would keep it read-only) |
| 2 | A missed bill destroys trust | Accuracy test below; skipped mail stays searchable and is listed in the log with the reason |
| 3 | WhatsApp: official API looks business-only, unofficial libraries risk a ban | Outside this slice. Check Meta's own docs before planning it |

## Verification
- **Automated:** `uv run pytest`, `ruff check`, `pyrefly check`. Gmail and the model are faked. Covers expired history, duplicate sync, auto-close on reply, spending cap, and hostile emails ("ignore your instructions...").
- **Accuracy [call]:** you label about 100 of your own emails locally. Target: at least 95% of true Due and Waiting items found, and at most 1 in 5 shown items wrong.
- **Read-only proof:** the granted permission list is exactly `gmail.readonly`; the app refuses to start with anything broader.
- **Real use:** one week beside Gmail. Pass = no bill, deadline or waiting person missed, and sign-in still works on day 8.

## Next actions
1. **You:** do the setup steps in `docs/superpowers/plans/2026-12-13-control-tower.md` ("Before Task 1"), and review that plan.
2. **Me:** build from the plan once you approve it, starting with the sign-in test.

## Changes after approval (2026-12-13)
- Bulk mail is no longer skipped by the rules, because bills are often sent as bulk mail. Forums are skipped instead.
- Risk 1 and the sign-in test were updated after reading Google's Personal mode docs.
