---
description: Explore a topic and build a research packet (sources, notes, outline)
---

# Research packet

Load the `academic-research` skill and build or continue a research packet for: $ARGUMENTS

Parse `$ARGUMENTS`:

- If it contains a depth word (`quick`, `standard`, or `deep`), use that depth.
- If it starts with a filesystem path, use that path as the workspace; otherwise use
  `research/<topic-slug>/` in the current project.
- The remaining text is the topic. If no topic is given, ask for one and stop.

Follow the skill workflow through the outline deliverable: scope the topic, search and
verify sources, record them in `sources.md` and `references.bib`, capture claim-level
evidence in `notes.md`, and map the paper in `outline.md`. If `$ARGUMENTS` also asks for
a draft or full paper, complete `paper.md` too.

Finish by running the citation checker, fixing errors and warnings, and reporting the
workspace path, source count, key findings, and open gaps.
