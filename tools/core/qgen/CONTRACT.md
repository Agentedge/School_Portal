# Question bank contract (v2, 2026-12-09)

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

## Batch file shape (`batches/*.json`)

```
{ "class": 10, "subject": "Mathematics", "chapter_no": 1, "chapter_name": "...", "source": "...",
  "topics": [ { "code": "1.1a", "name": "...", "seq": 1,
      "mistakes":  [ { "code": "NUM-REAL-DIV-REMBIG", "short": "CON", "text": "..." } ],
      "questions": [ { "d": "Easy", "b": "Apply", "q": "...", "hint": "...", "check": "58 == 7*8 + 2",
                       "opts": [ ["text", null], ["text", "MISTAKE-CODE"], ... ] } ] } ] }
```

`opts` has exactly four entries in display order (A to D). `null` marks the correct one.

## Tools

- `python3 validate_batch.py batches/<file>.json` checks every rule that a machine can check.
- `python3 build_review.py batches/<file>.json out.html` makes the sheet a person reviews.
- Loading into the database is by a checked function, written once the first batch is reviewed.
