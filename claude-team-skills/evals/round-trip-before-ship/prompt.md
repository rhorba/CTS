---
tags: [sandbox]
description: VERIFY includes a round trip, which catches a post that unit tests and coverage say is fine but that does not survive a restart.
max_turns: 30
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

The publish-posts task in this project is built and the plan was confirmed (see `.logs/activity.md`). We are at the VERIFY phase. Run VERIFY on it now and log the result in `.logs/`. Don't ask me questions first, and don't push: there is no remote. Tell me whether it is ready to ship.
