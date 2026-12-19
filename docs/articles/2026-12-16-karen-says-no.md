# Karen says no

*What has to be true before an AI can merge code that nobody has read?*

Meet Karen. She reviews code for me.

She trusts nobody. She doesn't care that the tests pass. She reads the spec, writes her own tests, and sometimes breaks the code on purpose to see if anyone notices. And you can't ask for her manager. I'm her manager, and short of switching her off, I can't overrule her either.

Karen is an AI agent, of course. This week I set a trap for her.

The app was tiny: it stores notes. The spec said an empty note must be refused with error code 422. I gave her a version that returned 400, along with a test that expected 400. The code was wrong, the test was wrong, and they agreed with each other perfectly. Everything was green.

Two and a half minutes later, Karen said no. The test, she wrote, "was written to match the code and cannot fail on this."

I have worked with humans who would have missed that. I have been that human.

## Why I hired her

Coding agents now write code faster than I can read it. So I have three choices: read faster, stop reading, or build something that earns the right to merge without me.

I'm trying the third. I think of it as three stages:

1. **The helper.** An agent writes code. I read all of it and I merge it.
2. **The software factory.** A ticket goes in. Agents write, test and review the code. Safe changes merge by themselves, and risky ones wait for me.
3. **The black factory.** The lights are off. Tickets go in, working software comes out, and nobody reads the code in between.

Most talk about stage three is about the checking: more reviewers, more tests, more Karens. But a reviewer can only say no. She can't turn bad code into good code. If what reaches her is a mess, all you get is a very expensive way to reject messes.

So the real question comes earlier: **how do you get agents to write code worth approving?** Two things have made the biggest difference for me.

## 1. Build it the way a person would

Nobody sane writes 5,000 lines of code and then runs them for the first time. You write a small piece, run it, see it work, and add the next piece.

Left alone, agents love to do the opposite. First the whole database, then all the logic, then every screen, and at the very end, the surprise.

The fix is vertical slices, and I took the idea from Dex Horthy. He and Matt Pocock both teach it, sometimes under the name "tracer bullets". Each slice is thin but goes all the way through. Here is the same notes app, planned both ways.

**Without slices:**

```
1. Build all the storage          Can I try it?  No
2. Build all the logic            Can I try it?  No
3. Build all the web endpoints    Can I try it?  Finally. Good luck.
```

**With slices:**

```
1. Add a note and list it         Try it: add "milk", see "milk"
2. Delete a note                  Try it: delete "milk", it's gone
```

Same app. In the first plan you find out at step three. In the second you find out at step one.

I find this much easier and cheaper to work with. When something breaks, it's in the small piece you just added. And when the plan is wrong, you find out early.

### Six slices of a real build

That was a toy. Here is how I cut up the factory itself, and what happened after each slice. The rule is simple: build one piece, try it for real, and only then decide what comes next.

**Slice 1: a locked room.** A sealed box where an agent's code can run without touching my computer.
*Tried it:* ran one test that should pass, one that should fail, and one that was broken.
*What happened:* it told all three apart. Boring. I like boring.

**Slice 2: put an agent in the room.** Its one job was to prove the agent can't see anything private.
*Tried it:* asked the agent to go looking.
*What happened:* it could reach a folder in my home directory, through a built-in feature that no setting would remove. We changed the design and gave the tool its own sealed container. Almost nothing else had been built yet, so there was almost nothing to redo.

**Slice 3: let it write code.** One small ticket, with a test that says when it's done.
*Tried it:* gave it the same ticket five times.
*What happened:* five out of five. We also found that old leftovers could make a test pass for code that wasn't even there. Fixed before anything depended on it.

**Slice 4: hire the critics.** Karen, plus a reviewer who tells the coder what to fix.
*Tried it:* four good changes and four with mistakes we had planted.
*What happened:* the reviewer got half of them "wrong". Mostly, it kept rejecting our good ones. Then we read its reasons. Our good ones were missing a test, and the reviewer was right. We fixed our examples, not the reviewer.

**Slice 5: lock the front door.** GitHub blocks the merge unless every check passes.
*Tried it:* broke in. We sent a change that carried its own fake "approved" check.
*What happened:* GitHub happily accepted it. We closed the hole, tried the same trick again, and the fake never ran.

**Slice 6: put Karen on the door.** Now her "no" really stops a merge.
*Tried it:* one good change, and the trap from the start of this post.
*What happened:* yes to the first, no to the second.

Four of those six slices surprised us. Each surprise was small, because we had only just built the thing that caused it. Now imagine meeting all four on the last day, in one big pile, with no idea which part to blame.

## 2. Make it think past Friday

Ask an agent to fix a bug and it will fix the bug. It may also add a flag, a special case, and a second copy of a function you already had. Job done, see you never.

You, on the other hand, still live there.

So before my agents write any code, they show me its shape: which files, which functions, what calls what. Then they answer four questions that a good senior engineer asks without thinking:

- What will we probably want to change next, and where would that go?
- What was the quick option, and why aren't we taking it?
- Does something need cleaning up first?
- What mess are we knowingly leaving behind?

Here's why the first question matters, from that same notes app. One version my agents wrote gave each new note a number like this:

**Without thinking ahead:**

```
number of the new note = how many notes there are + 1
```

It's simple and correct, and every test passes. Now add the next feature, delete:

```
You have notes 1, 2, 3.
You delete note 2. Two notes are left.
The next note gets number 2 + 1 = 3.
You now have two notes called 3.
```

**With "what will we change next?"** the answer is "delete", because it's the very next slice in the plan. So you write this instead:

```
number of the new note = last number used + 1
```

It's about the same amount of work today, and there's no bug waiting for you next week.

I'd love to say my process caught that up front. It didn't. Karen did. She approved the code, because it was right for that slice, and added a note that the next slice "will need to revisit this". Good catch, but the cheap moment had already passed.

The second question has a real example too. In another project, six places in my tests had their own copy of the same Windows-only trick, and it failed the checks on Linux.

- **Without:** patch all six copies and move on.
- **With:** make one shared helper, and fix it there.

The first fix turned out to be not quite right. With the helper, we corrected it once, not six times.

Answering those questions is a short read, and it's the cheapest moment to say "no, not like that". Dex Horthy calls this step program design. His essay [Why Software Factories Fail](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md) shaped a lot of how I work.

Yes, you read that title correctly.

## The awkward part

One of the people I learned the most from says that the thing I'm building doesn't work.

His team went fully lights-off in 2025. After a few months they hit problems the agents couldn't solve, in code nobody had read for months. In the end they decided it was easier to rewrite it from scratch. His advice is to turn the lights back on.

I take that seriously. My bet is that you don't flip the switch, you use a dimmer. Each kind of change earns its way out of my inbox, one at a time. A small new feature with a clear test could merge itself. A new dependency, or removing something other people rely on, waits for me. Going live to real users waits for me too.

## Where the dimmer is today

Karen works. In a small trial she judged 15 of 16 changes correctly, and on the last one she crashed, which I choose to see as a strong opinion. Each inspection cost about a fifth of a cent.

What I don't have yet is the full run: one ticket, from request to merged, with no human touching it. That's slice 7, and going by the score so far, it will surprise me.

And I'm not cured either. My own rule says a slice should stay under about 200 lines. One of mine came in at 969. Please don't tell Karen.

## Your turn

I'm working this out in public, so tell me what I'm missing:

- **If you write code:** what's the first kind of change you'd let an agent merge without you? What would you never let go of?
- **If you run a team:** what would you need to see before you stopped asking "who reviewed this?"
- **If you've tried going lights-off:** what broke first?

Questions, doubts and horror stories are all welcome in the comments. I read them myself. Karen is not allowed near them.

---

*Thanks to [Dex Horthy](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md) for program design and vertical slices, [Matt Pocock](https://github.com/mattpocock/skills) for the skills I use, and Paolo Perrone's [What Is a Software Factory?](https://theaiengineer.substack.com/p/what-is-a-software-factory), which started this build. Everything is open: [the factory](https://github.com/alikasif/black-factory) and [the rules my agents follow](https://github.com/alikasif/agent-home).*
