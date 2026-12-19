# How to get code you can trust from a coding agent

*Design it first, build it in slices, and let someone else check it*

Published on Substack on 17 December 2026: https://alikasif.substack.com/p/how-to-get-code-you-can-trust-from

Ask a coding agent for a feature and you usually get one. You also get a large pile of new code, a row of green tests and a cheerful summary saying everything is done. Then comes the awkward part, where you have to decide whether to believe it.

You could read every line, which takes longer than you hoped. You could approve it and keep your fingers crossed. Most of us do a bit of both, depending on how close it is to Friday evening.

There is a better option, and it starts before the code exists. If you change how the code gets built, you can check it as it grows, and there is much less to take on faith at the end. It takes three things: a design, small slices, and a reviewer who didn't write the code.

The examples below come from mini-harness, a small project built this way. A harness is the program around an AI model that lets it do things, like read files, run commands or search the web. You tell mini-harness "write fizzbuzz and run it", and it does.

## Agree on the design first

Coding agents are good at solving the problem in front of them. They rarely ask what you'll want next month. Ask for a search tool and you'll get a search tool, wired in wherever was quickest. That's fine today. After ten features built like that, every change breaks something, and nobody can say why.

So, agree on the shape before any code is written. Which parts are there? What is each one responsible for? What should each part *not* know about? A page is often enough.

In mini-harness, the most useful line in the design was this: **the main loop must not know which tools exist.** The loop asks the model what to do, does it, and reports back. It doesn't care whether that means reading a file or searching the web. Four more tools were added later, and the loop didn't change by a single line.

Good boundaries also make testing cheap. Because the model is a separate part, you can swap it for a fake one that reads from a script. That gave mini-harness 145 tests that run in seconds and never call an AI.

If you manage a team, ask to see that page. You don't need to read code to ask, "What happens when we want a second one of these?"

## Build in slices, not layers

Nobody sane writes 5,000 lines of code and then runs them for the first time. You write a small part, try it from end to end, and move on to the next.

Coding agents left alone often work the other way. They build all the file handling, then all the tools, then the main loop, and the screen comes last. You can't use any of it until the final step, and that's when every problem shows up together.

Vertical slices fix this. Think of a big feature as a cake. Most plans bake it layer by layer, and nobody gets a bite until the end. A slice is a thin piece cut from top to bottom: small, but with every layer in it.

Here is mini-harness in five slices, each with something you could ask it to do:

```
1. It talks       "Say hello"
2. It looks       "What files are here, and what do they say?"
3. It writes      "Make a note, then change the second line"
4. It runs code   "Write fizzbuzz, run it, fix any errors"
5. It searches    "Look something up and write a script about it"
```

A slice isn't the whole feature, and it isn't a test. It's one small thing a user can do, working from start to finish. The test is how you prove it. If you can't try it, it isn't a slice yet.

### What a slice saves you

The first slice of mini-harness could only chat, and it already had a bug. If you pressed Ctrl+C to stop a long answer, it took 8 seconds to stop. The cause was the way text was being sent to the screen, so this was a wrong decision rather than a typo.

At that point the whole program was 158 lines. There was hardly anywhere for the bug to hide, and the fix was in six minutes after the slice was saved.

Now picture the same bug turning up at the end. The program is five times bigger. It edits files, runs commands in a container and searches the web. You press Ctrl+C and nothing happens. It could be the model, the loop, the container or the screen, and everything that prints to the screen has been built on that wrong decision.

It's the same bug either way. The difference is how much has been built on top of it.

### What a slice gives a manager

Slices also make progress easy to see. Stop after slice 3 and you have a harness that reads and writes files, which is already useful. Stop three steps into the layer plan and you have three finished parts and nothing that runs. The report says 60% done, and you can use 0% of it.

So, here's a question for any plan, whether a person or an agent wrote it: **if we stopped today, what would we have?**

## Don't let the author check the work

Every slice of mini-harness had a problem in it. Each time, the coding agent that wrote the code had passing tests and had reported the work as done.

A second agent found the problems. It ran on a stronger model, looked at each slice as soon as it was finished, and had no code of its own to defend.

Its best find was in slice 4. Mini-harness runs the model's commands in a sealed container, but the container shares one folder with your computer. The model could leave a fake program called `docker.exe` in that folder. Start the harness from there, and your own computer would run the fake one, outside the container. The first fix left a gap. The reviewer found that too, and it was closed thirteen minutes after the slice was saved.

This is also why slices and reviews work so well together. A reviewer can look hard at 158 lines. Hand over 800 at once and something will slip past. Some things slipped past here as well, and a few more fixes were needed after the last slice, but most of the work was already done.

### Meet Karen

A reviewer who only gives advice can be ignored. So, on the next project, the reviewer got a name and the power to say no. She's called Karen.

Karen gets the approved plan and the code, but not the author's explanations. She writes her own tests. If she says no, the change can't be merged.

To see if she was any good, I set her a trap. The plan said a certain mistake must return error 422. The code returned 400, and so did the test that came with it. Both were wrong, they agreed with each other, and every other check was green.

Karen blocked it in two and a half minutes. The test, she wrote, "was written to match the code and cannot fail on this."

I've worked with humans who would have missed that. I have been that human.

## Where this is going

Put the three together and something interesting happens. The design keeps the next change cheap. Slices keep each change small enough to check. Karen does the checking, and she has no reason to be kind. At that point, does a person really need to approve every safe little change?

That's the idea behind a software factory: tickets go in, tested software comes out, and people spend their time on the decisions that matter. Take it one step further, so that nobody reads the code in between, and you get what some people call a black factory, because the lights can stay off.

I'm not there yet, and not everyone thinks we should go. Dex Horthy's team ran with the lights off, and he wrote about it in an essay called [Why Software Factories Fail](https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md). It's worth reading before you turn anything off.

## Try it on your next feature

1. Ask for a one-page design before any code and ask what it will make harder to change later.
2. Split the work into slices of about 200 lines, each one something you can try yourself.
3. Give every slice to a reviewer who didn't write it. A second agent is fine.
4. Fix what it finds before you start the next slice.

You won't always manage it. The second slice of mini-harness came in at 878 lines once you count the tests. Please don't tell Karen.

I'd love to hear how you do this. When do you first run what your coding agent built? Who checks it? And if this looks like too much process, which part would you drop first? Tell me in the comments, especially if you disagree.

---

## Links

**The projects in this post**

- mini-harness, the example used throughout: https://github.com/alikasif/agent-foundry/tree/main/mini-harness
- black-factory, the project where Karen works: https://github.com/alikasif/black-factory
- agent-home, the rules my coding agents follow: https://github.com/alikasif/agent-home

**Where the ideas come from**

- Dex Horthy, "Why Software Factories Fail", the source of the design step and vertical slices: https://github.com/humanlayer/advanced-context-engineering-for-coding-agents/blob/main/wsff.md
- Matt Pocock's skills, which I also use. He teaches slices as "tracer bullets": https://github.com/mattpocock/skills
