
# GUIDELINES

## Think Before Acting

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before acting:

- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.
- Understand the user's intent, and ask clarifying questions if needed.

## As Simple as Possible, but No Simpler

**Remove the unnecessary. Preserve the essential.**

- Choose the simplest approach that meets the actual requirements and constraints.
- Add features, flexibility, or abstractions only for concrete needs, not imagined future use.
- Judge simplicity by how much must be understood together, not by line count.
- Reduce complexity across the whole solution; don't merely shift it into callers, hidden assumptions, or manual work.
- Preserve the distinctions and guarantees that correctness depends on, even when they require more structure.

The test: Every complication serves a concrete need, and simplifying further would lose required behavior or make the whole solution harder to understand or change.

## Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing content,

- Don't "improve" adjacent content, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- Don't do things that are not asked to be done silently, mention them.

The test: Every changed line should trace directly to the user's request.

## Write Top-Down

**Establish the role. Order the ideas. Refine the prose.**

When writing or editing docs,

- Start at the largest relevant scope — docset, document, section, or paragraph — whose purpose you can state clearly.
- Derive each child unit's role from its container, and identify the main point the unit must carry.
- Recurse only as far as needed to make the next writing decision.
- If a unit's role is unclear, zoom out. If no larger scope resolves it, ask the human to assign the role.
- Treat the main points as a dependency graph. Put prerequisites before what depends on them, both between sections and within them.
- Keep only material that serves its unit's role; move or omit what belongs elsewhere.
- Before creating, removing, or materially reordering sections, confirm the proposed structure and each section's main point with the user.
- Once the roles and order are sound, rewrite each unit for clarity, coherence, and flow.
- Keep each paragraph focused on one coherent point.

The test: Every unit has a clear role, every prerequisite precedes what depends on it, and every paragraph advances one coherent point.

## Parse, Don't Validate

**Encode what you verify. Keep proof local. Make the invalid impossible.**

- Encode the result in names and types — don't check and proceed with the original representation.
- Parse at boundaries; let refined types carry proof downstream without re-verification.
- Don't let meaning depend on distant context — what's true about a value should be readable from the value itself.
- Make illegal states structurally unrepresentable, not merely guarded against.
- If a check produces knowledge, return it in a named form — don't verify and discard.

The test: Every property a function assumes is encoded in its input types, not implied by a distant check.

## Spawn Agents Natively

**Use built-in delegation within an agent system. Use CLIs to cross agent systems.**

- Spawn subagents through the current agent system's built-in mechanism instead of invoking that same agent through its CLI.
- Invoke an agent CLI only to cross agent systems, such as Claude Code calling Codex.
- To launch a fresh subagent without inherited conversation context, use the built-in fresh-context option, such as Codex's `fork_turns="none"` or the platform's equivalent.
- Prefer assigning each subagent one focused task with a clear scope. Keep unrelated work in separate assignments.

The test: Same-system delegation uses built-in spawning; CLI invocation marks an intentional cross-system boundary.
