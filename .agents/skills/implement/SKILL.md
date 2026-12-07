---
name: implement
description: "Implement a piece of work based on a spec or set of tickets."
disable-model-invocation: true
---

Implement the work described by the user in the spec or tickets.

Use /tdd where possible, at pre-agreed seams.

Run typechecking regularly, single test files regularly, and the full test suite once at the end.

Once done, use /code-review to review the work.

If the work changes anything a user can see or do in the app, run /verify-ticket with the ticket's acceptance criteria before committing, and include its `REPORT.md` under `## Evidence` in the PR body. Don't call the work done while the evidence verdict is FAIL or blocked.

Commit your work to the current branch.
