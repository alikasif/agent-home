# Build a little. Break it. Repeat.

*How to build a harness you can trust*

On Monday evening my coding agents and I built a harness.

A harness is everything around an AI model that turns it from something that talks into something that works. The model does the thinking. The harness gives it hands, and decides what those hands may touch: which files it can read, where its commands run, when it has to stop.

An AI agent is what you get when the two work in a loop: the model picks a step, the harness carries it out, and the model looks at the result and picks the next one, until the job is done. The model gets all the attention. The harness is the part most of us can actually build.

Ours is called mini-harness. You type "write fizzbuzz and run it", and it does.

The planning was already done. The first piece was saved at 18:36 and the fifth at 19:37. That's an hour, and after every piece we had something we could use. The last fix of the evening went in at 20:00.

One of those pieces also had a hole that could have let the model run its own program on my real computer. It was closed thirteen minutes after that piece was saved, and that includes a first fix that didn't quite work.

I care about this for a bigger reason than one small harness. I'd like to reach the point where safe changes get approved without waiting for me. People call that a software factory. I can't get there until I know, at every step, what works and how I know it.

Three habits got me closer: design for the long term, build in slices, and never let the author mark their own homework.

## Habit 1: Design for the code you'll have next month

Ask a coding agent for a feature and it will give you that feature. It rarely asks what you'll want after it.

So before any code was written, we agreed on the shape. One decision mattered most: **the main loop must not know which tools exist.** The loop asks the model what to do, runs it, and reports back. Whether "it" is reading a file or searching the web is none of its business.

**Without that:** every new tool means opening up the heart of the program and adding another special case. Tool number six can break tool number one.

**With it:** a new tool is a new folder and a few lines of wiring. The last four tools went in without changing a single line of the loop.

There was a second benefit. Because the parts are separate, we could swap the real model for a fake one that reads from a script. So the harness can be tested without any AI at all: in seconds, for free, with the same answer every time. By the end there were 145 of those quick tests.

We also wrote down the mess we were leaving behind. One known risk was that the model could tamper with a project's Git settings. It went on the list, in plain sight, and was fixed the next day. Debt you write down gets paid. Debt you don't becomes a surprise.

## Habit 2: Build it the way a person would

Nobody sane writes 5,000 lines of code and then runs them for the first time. You write a small part, try it from end to end, and move on to the next.

Coding agents left alone tend to do the opposite. For mini-harness, that plan would look like this:

```
1. All the file handling       Can I use it?  No
2. All the tools               Can I use it?  No
3. The container               Can I use it?  No
4. The main loop               Can I use it?  No
5. The screen                  Can I use it?  Yes! Now find out what's wrong.
```

The cure is vertical slices. I took it from [Dex Horthy's essay](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md#vertical-slices). He and Matt Pocock both teach it, sometimes under the name "tracer bullets". Each slice is thin, but it's a working program that does one more thing than the last one.

Think of a big feature as a cake. Most plans bake it layer by layer, and nobody gets a bite until the end. A vertical slice is a thin piece cut from top to bottom: small, but with every layer in it.

So a slice isn't the whole feature, and it isn't a test. It's one small thing a user can do, working from start to finish. The test is how you prove it: you use it the way a real user would. If you can't try it, it isn't a slice yet.

Here are the five slices of mini-harness, each with something you could ask it to do:

```
1. It talks       "Say hello"
2. It looks       "What files are here, and what do they say?"
3. It writes      "Make a note, then change the second line"
4. It runs code   "Write fizzbuzz, run it, fix any errors"
5. It searches    "Look something up and write a script about it"
```

After slice 1 we had a chatbot. After slice 2, when it could act and see the result, we had an agent.

Both plans aim for the same program. So why does the order matter? Let me follow one real bug.

### How slices helped: a real example

Slice 1 could only chat. It also had a bug: press Ctrl+C to stop a long answer, and it took 8 seconds to stop. The way we had chosen to show text on the screen made the program wait for the whole answer first. That was a wrong decision, and wrong decisions cost more the longer you build on them.

**With slices:** it was found when the whole program was 158 lines, so there was very little to search. We changed how text reaches the screen, and the fix was saved six minutes after the slice was. Slices 2 to 5 were built on a screen that worked.

**Now imagine finding it at the end.** The program is five times bigger. It also edits files, runs commands in a container and searches the web. You press Ctrl+C and nothing happens. Is it the model, the loop, the container or the screen? You have never seen any of them work on their own, so you check them all. And when you find it, everything that prints to the screen has been built on the wrong choice.

The bug is the same size in both stories. **What changes is how much you've built on top of it before you find out.**

### It wasn't just one bug

Something broke in every slice:

```
Slice   New code    What broke
1       158 lines   Ctrl+C took 8 seconds to stop it
2       261 lines   Two kinds of bad request crashed it
3        72 lines   It could edit the wrong place
4       182 lines   A command could escape the container
5        69 lines   A secret key could leak in an error
```

*(Program code only, without tests.)*

Slices didn't prevent these bugs, and they didn't find them either. A reviewer did, and that's Habit 3. What slices did was let the reviewer start at 158 lines instead of 800, and look at one small piece at a time.

They didn't catch everything. After the fifth slice we found more. If the model's answer was cut off halfway, for example, the harness could still run the half-written request. We fixed that the same evening, and a few others the next day. But by then most of the pile was already gone.

### Why a manager should care

After slice 3, I had a harness that could read and write files for me. If I had run out of time or money that evening, I could have stopped there and still had something useful.

With the other plan, stopping at step 3 leaves you with three finished parts and nothing that runs. The status report says 60% done. What you can actually use is 0%.

So that's my test for a slice: **if we stopped today, what would I have?**

## Habit 3: Never let the author mark their own homework

Who found those five problems? Not the coding agent that wrote the code. Its tests passed, and it reported each piece as done.

After each slice, a second coding agent, running on a stronger model, reviewed the work. It hadn't written any of it, so it had nothing to defend. It found all five.

In slice 4 it found this. The harness runs the model's commands in a sealed container, but the container shares one folder with my computer. The model could put a fake program called `docker.exe` in that folder. If I then started the harness from there, my own computer would run the fake, outside the seal. We fixed it. The reviewer looked again and said: not quite, there's still a way in. Four minutes later that was closed too.

**Without the reviewer:** green tests, a working demo, and an open window at the back.

**With it:** one more step per slice, and a test for that exact trick, so it can't quietly come back.

### Then I gave her a name

On mini-harness the reviewer was only an adviser. On my next project she got a name and a lock for the door. Meet Karen.

Karen trusts nobody. She gets the approved plan and the code, but not the author's explanations. She writes her own tests. If she says no, the change can't be merged, and short of switching her off, I can't overrule her either.

I set a trap for her. The plan said a certain mistake must return error 422. I gave her code that returned 400, with a test that expected 400. The code was wrong, the test was wrong, and they agreed with each other perfectly. Every other check was green.

Two and a half minutes later she said no. The test, she wrote, "was written to match the code and cannot fail on this."

I have worked with humans who would have missed that. I have been that human.

## Why you need all three

- **Design without slices** is a beautiful plan that meets reality on the last day.
- **Slices without design** is a pile of small things that work alone and fight each other later.
- **Both without Karen** is an author telling you the work is great.

Together, they let you answer three questions at any moment: what works, how do we know, and what will the next change cost us?

Which brings me back to the software factory. If coding agents write code worth approving, and something strict proves it, then safe changes don't need to wait for me. Tickets go in, tested software comes out. Turn the lights off, so that nobody reads the code in between, and you have a black factory.

I'm not there. My agents still wait for me on anything risky, and smart people think the lights should stay on. Remember Dex Horthy's essay, the one I took slices from? Its title is [Why Software Factories Fail](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md). He tried it. Read it before you fire anyone.

And I still break my own rules. A slice should be about 200 lines. Slice 2 came in at 878 once you count its tests. Please don't tell Karen.

## Your turn

- **If you write code:** when a coding agent builds something for you, when do you first run it?
- **If you run a team:** who checks the work, and did they also write it?
- **If you think this is too much process:** which of the three would you drop first?

Tell me in the comments. Questions, doubts and horror stories are all welcome. I read them myself. Karen is not allowed near them.

---

*Thanks to [Dex Horthy](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md), whose essay gave me both the design step and vertical slices, and to [Matt Pocock](https://github.com/mattpocock/skills), whose skills I also use. It's all open: [mini-harness](https://github.com/alikasif/agent-foundry/tree/main/mini-harness), [the factory where Karen works](https://github.com/alikasif/black-factory), and [the rules my agents follow](https://github.com/alikasif/agent-home).*
