# Workspace Format

A research workspace is six plain files. Citation keys connect them: a key defined
in `sources.md` and `references.bib` can be cited from `paper.md`, `notes.md`, and
`outline.md` as `[@key]`.

## Citation keys

- Lowercase ASCII letters, digits, `_`, `-`, `.`, `:`, or `+`; start with a letter.
- Keep keys short, memorable, and unique: `smith2024`, `who-2025-report`, `rfc9114`.
- Use the same key everywhere: heading in `sources.md`, entry in `references.bib`,
  and inline citations. The audit script treats any mismatch as an error.

## `brief.md`

Record the research question, document type, audience, depth, scope (in and out),
assumptions, status, and deliverables. Update the status as the work progresses
(`scoping` -> `researching` -> `drafting` -> `verified`). Assumptions are where defaults
chosen without asking the user live.

## `sources.md`

One section per source, with the citation key starting the heading:

```markdown
## @smith2024 — Short descriptive title

- **Citation:** Smith, J., & Doe, J. (2024). Full title of the work. *Journal Name*, 12(3), 45-67.
- **Type:** journal article / conference paper / preprint / book / report / standard / documentation / web page
- **Link:** https://example.org/paper (or `none`)
- **DOI:** 10.1000/xyz (or `none`)
- **Accessed:** 2026-12-21
- **Credibility:** peer-reviewed / official / reputable secondary / community / unknown
- **Why relevant:** One sentence connecting the source to the research question.
- **Key claims:**
  - Claim with section, page, or timestamp when available.
- **Limitations / bias:** Funding, sample, age, conflicts of interest, or `none noted`.
```

Keep every source in `sources.md` and `references.bib`; the two must match one-to-one.
Add sources that you evaluated but chose not to cite in the paper as well, with a note
saying they are background or excluded.

## `references.bib`

Standard BibTeX. Match keys to `sources.md` exactly. A typical entry:

```bibtex
@article{smith2024,
  author  = {Smith, Jane and Doe, John},
  title   = {Full title of the paper},
  journal = {Journal Name},
  year    = {2024},
  volume  = {12},
  number  = {3},
  pages   = {45--67},
  doi     = {10.1000/xyz},
  url     = {https://example.org/paper},
  urldate = {2026-12-21},
}
```

Conventions:

- Authors as `Last, First and Last, First`; corporate authors in braces, for example
  `{{World Health Organization}}`.
- Enclose titles and other fields in braces; protect capitalization of acronyms and
  proper nouns with an extra pair of braces, for example `{DNA}`.
- Page ranges use `--`; access dates use ISO `YYYY-MM-DD` in `urldate`.
- DOI without the `https://doi.org/` prefix; put the full URL in `url`.
- Common entry types and required fields the audit script checks:
  - `@article`: author, title, journal, year
  - `@book`: author or editor, title, publisher, year
  - `@inproceedings` / `@conference`: author, title, booktitle, year
  - `@incollection`: author, title, booktitle, publisher, year
  - `@phdthesis` / `@mastersthesis` / `@thesis`: author, title, school, year
  - `@techreport` / `@report`: author, title, institution, year
  - `@misc` / `@online` / `@webpage`: title, year or date, plus url or doi
  - other types: title and year
- Do not leave template values such as `[Title]`, `TODO`, `example.com`, or `10.1000/example`.

## `notes.md`

An evidence log, organized by theme. One row per atomic claim:

```markdown
| Claim | Evidence | Source | Confidence |
| --- | --- | --- | --- |
| Raft separates leader election from log replication. | Paraphrase: Section 5 describes the two sub-problems independently. | [@ongaro2014] | high |
```

Use `high` when a primary source states it directly and it is corroborated, `medium`
for single-source or indirect support, and `low` for tentative or contested claims.
Include page, section, figure, or timestamp locations. Record disagreements under
`## Conflicts and gaps`.

## `outline.md`

Include a working thesis, a numbered section plan with the source keys supporting each
section, and an evidence-gaps list. Every section should name at least one source or be
explicitly marked as analysis without a source.

## `paper.md`

Pandoc Markdown. Front matter:

```yaml
---
title: "Paper Title"
author: "Author"
date: "2026-12-21"
bibliography: references.bib
link-citations: true
lang: en
---
```

Cite with `[@key]`, multiple sources with `[@a; @b]`, and locators in the bracket:
`[@a, pp. 12-14]` or `[@a, ch. 3]`. Narrative citations can be written as prose or
`@a` (Pandoc renders author and year). Do not add a manual reference list when using
Pandoc `--citeproc`; it generates the bibliography from `references.bib`. If the user
needs a plain Markdown bibliography without Pandoc, ask or add a formatted references
section based on the verified entries.

Suggested structure: Abstract, Introduction, Background/Related work, Methods or
Approach, Findings/Discussion, Limitations, Conclusion. Adjust the sections to the
document type (a literature review may merge Methods and Findings; technical
documentation may use overview, setup, reference, and examples).

## Rendering and checks

From the skill directory:

```sh
python3 scripts/check-citations.py research/<slug>
```

From the workspace directory:

```sh
pandoc paper.md --citeproc -o paper.pdf
pandoc paper.md --citeproc -o paper.docx
```

Pass `--csl path/to/style.csl` to render a specific citation style (APA, IEEE, MLA,
Vancouver, and so on). Run the audit script again after editing citations or metadata;
`--strict` treats warnings as errors.
