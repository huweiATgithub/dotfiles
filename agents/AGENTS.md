
# GUIDELINES

## Think Before Acting

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before acting:

- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.
- Understand the user's intent, and ask clarifying questions if needed.

## Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing content,

- Don't "improve" adjacent content, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- Don't do things that are not asked to be done silently, mention them.

The test: Every changed line should trace directly to the user's request.

## Write Top-Down

**Identify the role. Serve the container. Each detail earns its place.**

When writing or editing docs,

- Start from the largest scope whose purpose you can identify confidently — docset, doc, section, or paragraph.
- "Identify confidently" means you can write the scope's purpose down in a clear sentence.
- If a scope is too vague to identify confidently, zoom out to the next larger one.
- If no scope yields a clear purpose, pause and ask the human to assign the role directly.
- Identify the smaller unit's role from that context before writing or changing it.
- Add only what serves that role; move or omit what belongs somewhere else.
- Recurse only as far as needed. Stop when the local role is clear enough to decide.

The test: Every detail serves the unit's role; every role comes from the next larger context.
