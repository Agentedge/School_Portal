# Question bank contract (v3, 2026-12-27)

One source of truth for writing, checking and loading questions. Rebuilt from the June 2026 build
logs and the live `ae_curriculum` tables, because the June factory files were never committed.
Every run starts by reading this file. If a rule here and a chat disagree, this file wins.

## The rules

1. **Shared bank.** Questions live in `ae_curriculum` and belong to AgentEdge. No `business_id`.
   A school owns only its students' attempts (`biz_xxx.quiz_attempts`).
2. **Textbook first.** A chapter is written only from the SCERT Telangana textbook itself
   (title page and edition recorded in the batch `source`). Not from memory, not from NCERT,
   not from study-guide sites.
3. **Topic, not chapter.** Each chapter is split into fine topics (`sub_concepts`), about as fine
   as Class 9 Polynomials (20 topics). Code = textbook section + a letter: `1.1a`, `1.2.1b`.
4. **Brief before questions.** Each topic gets a brief in `briefs/`: core idea, must-know,
   and at least three named mistakes students really make.
5. **Every wrong option names a mistake.** Four options, exactly one correct. Each wrong option
   carries one of that topic's named mistakes. A mistake may be reused when the answer space is small.
6. **Two codes per mistake.** A detailed code (`NUM-REAL-DIV-REMBIG`: domain, chapter, topic, slug)
   and the subject's short code from `ae_curriculum.error_codes` (Maths: SE, CE, CON, STEP, UNIT, NOT),
   so quiz mistakes and exam front-page mistakes add up in one picture.
7. **Depth per topic.** At least 5 Easy, 4 Medium, 3 Hard. A topic that cannot honestly carry a
   Hard question says so with `no_hard_reason` instead of a forced one.
8. **Thinking level by difficulty.** Easy: Remember, Understand, Apply. Medium: Understand, Apply,
   Analyze. Hard: Apply, Analyze, Evaluate.
9. **Full tagging on every question.** Difficulty, thinking level, type, marks, hint, and the
   mistake on every wrong option. Tier is Gold for everything.
10. **Answers are recomputed.** In Mathematics and Physical Science, every Apply, Analyze or
    Evaluate question carries a `check`: a Python expression that recomputes the facts the answer
    rests on. The checker runs it. It proves the arithmetic, not that the right option was keyed;
    a person still reads every question.
11. **Human gate.** Everything loads as `draft`. A person reviews. One bulk approval later.
    No draft reaches a student. The first chapter of each subject is reviewed before the rest.
12. **Answer key stays on the server.** `questions`, `question_options` and `misconceptions`
    are not readable by the apps. A serving function hands out questions without answers.
13. **Languages are not MCQ-only.** Passages, fill-in-the-blank, match and short answer are
    designed when English, Telugu and Hindi are reached, from their real textbooks.
14. **One chapter per run.** State lives in the repo and the database, never only in a chat.
15. **Two blind checks by a separate agent** (added 10 Dec 2026). Before a block is marked drafted, a fresh agent
    that has not seen the batch file (a) solves every question without the key, and (b) names, for every wrong
    option, the mistake that leads to it, from the topic's list but without seeing the tags. `tag_sheet.py` makes
    both sheets and compares the answers. Every difference is worked out and fixed or explained before the block
    is merged. `validate_batch.py` checks only that each wrong option has a tag, not that it is the right one.
    Neither check replaces rule 11.

16. **Mistake map** (added 27 Dec 2026). A block of Classes 6 to 10 is finished only when its lines in `mistake_map/links/`
    are written and `python3 mistake_map/check_map.py` prints PASS: which earlier mistakes lead to this block's mistakes,
    and which later ones they lead to. Every link stays unverified until real exam results show it.

## Batch file shape (`batches/*.json`)

```
{ "class": 10, "subject": "Mathematics", "chapter_no": 1, "chapter_name": "...", "source": "...",
  "topics": [ { "code": "1.1a", "name": "...", "seq": 1,
      "mistakes":  [ { "code": "NUM-REAL-DIV-REMBIG", "short": "CON", "text": "..." } ],
      "questions": [ { "d": "Easy", "b": "Apply", "q": "...", "hint": "...", "check": "58 == 7*8 + 2",
                       "opts": [ ["text", null], ["text", "MISTAKE-CODE"], ... ] } ] } ] }
```

`opts` has exactly four entries in display order (A to D). `null` marks the correct one.

## Who writes what (changed 2026-12-27)

- **Classes 6 to 9, Class 10 Social Studies, and Class 10 chapters added from the 2025-26 books are written by Claude
  (Opus 5.6)**, by decision of the owner on 27 Dec 2026, in the order Class 6, 7, 8, 9, 10. They follow `RUNBOOK.md`,
  "Classes 6 to 10 from the 2025-26 books". Topic codes and names are the ones in the database (`1.10`, `4.3`, `2.4a`).
  The Gemini generator below is no longer used for them.

## Who writes what (2026-12-09, for the first Class 10 blocks)

- **Class 10 is written by Claude by hand** (decided 9 Dec 2026, after the generator was built). The generator is for
  Classes 6 to 9. `RUNBOOK.md` is the procedure for a Class 10 run and `PROGRESS.md` is the list of what is left.
  The rest of this section describes the generator.

- **Briefs, topic lists and named mistakes** are written by Claude from the textbook (`briefs/*.json`).
- **Questions** are written by the generator: Edge Function `qgen` (Gemini 3.7 Flash), one topic per call,
  from the brief. Chosen after a measured test on 9 Dec 2026: Gemini 2.5 Flash broke the rules in 16 of 36
  questions, Gemini 3.7 Flash in 0 of 36. Blocks A and B were written by hand before the generator existed.
- **Three checks before a person reads anything:** (1) the rules above, checked inside the function, with a
  rejected set sent back to the model up to 3 times; (2) a blind solve: the model answers the questions
  without the key, and any disagreement marks the topic `disputed`; (3) `validate_batch.py` when a batch file is
  written. None of these replaces rule 11.
- `check` lines written by the generator use plain arithmetic only (numbers, + - * / // % **, comparisons,
  and/or/not, gcd, lcm, abs, min, max, int), so the function and the Python checker give the same verdict.
- The generator's rows live in `ae_curriculum.qgen_runs` (status, tries, problems, blind-solve result, token use).

## Running the generator

1. Write `briefs/<chapter block>.json` from the textbook (same shape as `class10_mathematics_ch01_blockC.json`).
2. `python3 queue_sql.py briefs/<file>.json > queue.sql` and run the SQL on the database.
3. Run `select ae_curriculum.qgen_dispatch('https://<project>.supabase.co/functions/v1/qgen', 5);`
   Repeat every two minutes or so until every row is `passed`, `disputed` or `rejected`. Each call sends out
   the next step for up to 5 topics (write, then blind solve) and puts back anything stuck for 6 minutes.
4. Look at `disputed` and `rejected` rows by hand. Fix the brief and queue again, or correct the question.
5. Export: save the rows as JSON, `python3 export_batch.py briefs/<file>.json rows.json batches/<out>.json`,
   then `validate_batch.py` and `build_review.py`. Mark the rows `exported`.
   (Step 5 passes every question through a chat. At full scale the loader should read `qgen_runs` directly.)

## Tools

- `python3 validate_batch.py batches/<file>.json` checks every rule that a machine can check.
- `python3 build_review.py batches/<file>.json out.html` makes the sheet a person reviews.
- `python3 tag_sheet.py solve|tags|compare ...` makes the blind-solve and blind-tagging sheets for rule 15 and
  compares the agent's answers with the batch.
- `python3 queue_sql.py`, `python3 export_batch.py`: see Running the generator.
- `node tests/qgen_test.mjs` (Node 22.18 or newer) tests the generator's rule checker with planted faults.
- Loading into the database is by a checked function, written once the first batch is reviewed.
