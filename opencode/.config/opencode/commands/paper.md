---
description: Research a topic and write an evidence-based paper with verified citations
---

# Research paper

Load the `academic-research` skill and produce a complete, citation-audited paper for: $ARGUMENTS

Parse `$ARGUMENTS`:

- If it contains a depth word (`quick`, `standard`, or `deep`), use that depth.
- If it starts with a filesystem path, use that path as the workspace; otherwise use
  `research/<topic-slug>/` in the current project.
- The remaining text is the topic. If no topic or workspace path is given, ask for one and stop.

Follow the full skill workflow: create or resume the workspace, gather and verify
sources, record claim-level notes, build the outline, then write `paper.md` in Pandoc
Markdown with `[@key]` citations backed by `references.bib` and `sources.md`. Run the
citation checker, fix every error and warning, and verify claims against the saved
evidence before finishing.

Report the workspace path, files written, source count, key findings, caveats or
unverified items, and a render command such as `pandoc paper.md --citeproc -o paper.pdf`.
