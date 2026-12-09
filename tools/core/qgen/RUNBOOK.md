# How one run works (Class 10, written by Claude)

Read `CONTRACT.md` first. It wins over this file and over any chat. One run = up to three blocks of the same chapter, each finished and merged before the next starts. Do not start a new block more than 30 minutes into the run.

1. `git fetch origin main` and start a branch `qbank-class10-<subject>-ch<NN>-block<X>` from `origin/main`.
2. Open `PROGRESS.md`. Take the first line marked `to do`.
3. If the line says "topic list not made yet": read the whole chapter in the official textbook (the link is in
   `PROGRESS.md`; fetch it and ask for the theorems, worked examples, activities, Do This / Try This items and
   exercises of that chapter with page numbers). Write `briefs/class10_<subject>_ch<NN>.md` with the source line and
   the topic list, split as finely as Chapter 1 (code = textbook section + a letter), grouped into blocks of 3 to 6
   topics. Replace the chapter's line in `PROGRESS.md` with one line per block, all `to do`. Then carry on with
   Block A in the same run.
4. For the block: re-read those textbook pages. Use only what the book teaches there. Write the brief for each topic
   (core idea, must know, named mistakes with a detailed code and the subject short code) into the chapter's `.md`.
5. Write `batches/class10_<subject>_ch<NN>_block<X>.json` in the shape `CONTRACT.md` gives: per topic 5 Easy,
   4 Medium, 3 Hard; every wrong option is the answer one named mistake produces; a `check` line on every Apply,
   Analyze and Evaluate question in Mathematics and Physical Science; Hard means more than one idea, working
   backwards or judging a method, never just bigger numbers; plain text, no LaTeX.
   Biological Science has no `check` lines, so every fact must come from a page of the book; keep a `facts_from`
   list (page numbers) on each topic.
6. `python3 validate_batch.py batches/<file>.json` must print PASS. Then solve every question again yourself
   without looking at the key and compare. Fix what differs.
7. Update `PROGRESS.md` (status `drafted (N)`, one run-log line). Commit only the files you changed, push, open a
   pull request with `gh api repos/Agentedge/school_portal/pulls`, wait for the `test` check, merge with
   `gh api -X PUT .../pulls/<n>/merge`.
8. Stop. Report in three lines: block done, question count, anything a person must look at.

Stop without writing questions, mark the line `blocked` and say why, when: the textbook page cannot be read;
the online copy is garbled where the facts matter; a diagram is needed to ask the question (note it for later;
`questions.image_url` exists but nothing draws pictures yet); or the checker cannot be made to pass honestly.

Never: load anything into the database, change `index.html`, touch student data, or mark a block drafted
with fewer questions than the contract asks without a `no_hard_reason`.
