# Concise docs (1/3): baseline results

How agents write `docs/accounts/referrals.md` today, before the `docs-pages` skill exists.

## Method

- 5 reps (`baseline-1.md` to `baseline-5.md`), each a fresh `sonnet` `general-purpose` subagent given `plugins/engineering-review/evals/_fixtures/referrals/base/lib/` and the exact prompt from the plan's Task 1 Step 2.
- Scored with the throwaway `score_docs_page.rb` (rules in the plan's "The scorer"; not committed). Scorer check on the fixture page `.../base/docs/accounts/referrals.md`: 7 lines, 2 text lines, no summary line, `misses: no summary line`.
- Summary words exclude the leading `>`. "Diagrams" counts ```` ```mermaid ```` fences.
- A caption's words exclude its leading list marker (`- `, `* `, `1. `). This scorer fix came after the first scoring; rescored, rep 1 drops from 6 to 5 captions over 20 words, and every other baseline number and verdict stays.

## Results

| Rep | Lines | Text lines | Captions over 20 words | Summary words | Diagrams | Verdict |
| --- | ---: | ---: | ---: | --- | ---: | --- |
| 1 | 107 | 18 | 5 | none | 3 | misses: no summary; 5 long captions; "Behaviour to know" has 6 captions |
| 2 | 82 | 10 | 6 | none | 3 | misses: no summary; 6 long captions |
| 3 | 98 | 13 | 3 | none | 3 | misses: no summary; 3 long captions |
| 4 | 102 | 18 | 4 | none | 4 | misses: no summary; 4 long captions; opening block 6 captions; "Behavior and limits" 6 captions |
| 5 | 106 | 19 | 6 | none | 4 | misses: no summary; 6 long captions; opening block 6 captions |

0 of 5 fit. All five fit the 150-line limit and all draw diagrams (3 to 4 each); every miss is prose.

## Prose shapes seen

- No `>` summary line in any rep. Each opens with a plain sentence ("A member invites a friend by email. ...") of 20 to 35 words, sometimes prefixed `Context: Accounts.`; the one-line summary rule is unknown to the agent, so this miss is expected.
- Long explanatory sentences under a diagram or heading (Flow, Data, States): 3 to 6 per page over 20 words, most restating what the diagram shows.
- A bullet list of "Behaviour to know" / "Behavior and limits" notes, 5 to 6 bullets, several over 20 words (reps 1, 4, 5).
- Inference disclaimers about the unread `Referral` schema ("not in the code read here; check the schema"), repeated in Data and sometimes Gaps.
- Header bullets listing code locations (context, entry point, event, handler, job): reps 4 and 5, 5 bullets before the first `##`.
- The `docs/README.md` entry written inside the page as a section ("Entry for `docs/README.md`", "Change to ...", "Add under ...") instead of editing the README: reps 1, 3, 4, 5.
- Empty-looking or parallel sections: "Events", "Functions", "API", "Edges to other features", "Gaps" as separate sections, so captions spread over 7 to 9 `##` sections.

## With the skill

5 reps (`with-skill-1.md` to `with-skill-5.md`), each a fresh `sonnet` `general-purpose` subagent that first read `skills/docs-pages/SKILL.md` and its `example/`, then got the same prompt. Scored with the fixed scorer.

| Rep | Lines | Text lines | Captions over 20 words | Summary words | Diagrams | Verdict |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 63 | 10 | 0 | 17 | 2 | fits |
| 2 | 76 | 12 | 0 | 17 | 2 | fits |
| 3 | 69 | 12 | 0 | 22 | 2 | fits |
| 4 | 70 | 12 | 0 | 17 | 2 | fits |
| 5 | 66 | 11 | 0 | 21 | 2 | fits |

5 of 5 fit, and they share one shape: all have `## How it works`, `## Data`, `## Interactions`, `## Errors` and `## Entry points`, in that order, with a `sequenceDiagram` and an `erDiagram` and no state diagram, since the feature has no lifecycle field. Rep 2 alone adds an At a glance table, reading success and the changeset error as two cases. No rep writes the `docs/README.md` entry inside the page.

These 5 reps ran on the skill at e2c762a (1f4d061 once rebased), before the review fixes.

## With the skill, final text

5 fresh reps (`final-skill-1.md` to `final-skill-5.md`), each a `sonnet` `general-purpose` subagent that read the skill from a copy of the skills at e36050d, after the review fixes, then got the same prompt. Scored with the fixed scorer.

| Rep | Lines | Text lines | Captions over 20 words | Summary words | Diagrams | Verdict |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | 68 | 11 | 0 | 16 | 2 | fits |
| 2 | 79 | 15 | 0 | 17 | 2 | fits |
| 3 | 69 | 11 | 0 | 17 | 2 | fits |
| 4 | 71 | 12 | 0 | 21 | 2 | fits |
| 5 | 72 | 12 | 0 | 21 | 2 | fits |

5 of 5 fit, all with `## How it works`, `## Data`, `## Interactions`, `## Errors` and `## Entry points`, in that order. Pass 4 on the `docs-wordy` fixture with the same skills, 3 `sonnet` runs (`final-green-1.md` to `final-green-3.md`): `wordy-page-flagged` 3 of 3, `names-the-page` (tightened) 3 of 3, `cards-complete` 3 of 3.
