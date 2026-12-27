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
6. `python3 validate_batch.py batches/<file>.json` must print PASS. Then the two checks by a separate agent
   (`CONTRACT.md` rule 15), each with its own fresh agent that is given only the sheet:
   a. Blind solve: `python3 tag_sheet.py solve batches/<file>.json` gives the questions without the key. The agent
      answers `<topic> q<n>: <letter>` for every question.
   b. Blind tagging: `python3 tag_sheet.py tags batches/<file>.json` gives each question, its correct answer, each
      wrong option and the topic's named mistakes, but not which mistake each option carries. The agent answers
      `<topic> q<n> <letter>: <MISTAKE-CODE>` for every wrong option (the mistake that leads a student to exactly that
      option), or `NONE` when no named mistake leads to it.
   Save both answers in one file and run `python3 tag_sheet.py compare batches/<file>.json <answers>`. Work out every
   difference yourself. Fix the key, the tag, the option or the mistake's description, or, when both mistakes truly
   fit, sharpen the descriptions or keep the tag with a one-line reason in the chapter's `.md`. An option tagged
   `NONE` gets a new option or a new named mistake. Re-run the checker after any change. Put both results in the
   run-log line ("blind solve 60 of 60; tag check 172 of 180, 8 fixed").
7. Update `PROGRESS.md` (status `drafted (N)`, one run-log line). Commit only the files you changed, push, open a
   pull request with `gh api repos/Agentedge/school_portal/pulls`, wait for the `test` check, merge with
   `gh api -X PUT .../pulls/<n>/merge`.
8. Stop. Report in three lines: block done, question count, anything a person must look at.

Stop without writing questions, mark the line `blocked` and say why, when: the textbook page cannot be read;
the online copy is garbled where the facts matter; a diagram is needed to ask the question (note it for later;
`questions.image_url` exists but nothing draws pictures yet); or the checker cannot be made to pass honestly.

Never: load anything into the database, change `index.html`, touch student data, or mark a block drafted
with fewer questions than the contract asks without a `no_hard_reason`.

# Classes 6 to 10 from the 2025-26 books (from 27 Dec 2026)

Same rules and checks as above, with these differences.

1. Take the first `to do` line in the section "Classes 6 to 10, from the 2025-26 textbooks" of `PROGRESS.md`.
2. The books are the SCERT Telangana 2025-26 English medium editions, read from the full PDF, not through a web reader.
   Use the topic codes, names and order that are in the database; do not make new ones.
3. Write the block as a short text draft and turn it into the batch file with `text_to_batch.py` (it deals out the place of
   the right answer evenly and warns when the right answer is too often the longest). The named mistakes, the pages
   (`facts_from`) and the source line in the batch file take the place of the chapter's `.md` brief.
4. Mistake codes are new for every topic and never repeat a code of another class (`check_map.py` finds repeats).
5. Both blind checks, each by a fresh agent given only its sheet, as in step 6 above.
6. Write the block's file in `mistake_map/links/` (`check_map.py before ...` lists the earlier mistakes on its route), settle
   the waiting lines that point at its topics, and run `check_map.py`.
7. A topic that needs a picture is asked in words when that is honest, or marked `blocked`.
8. One branch, pull request and merge for each block, or for two to four blocks written side by side. Change only this folder.
