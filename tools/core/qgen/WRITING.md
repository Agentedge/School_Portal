# How to write a block (Classes 6 to 10, 2025-26 books)

Read this with `CONTRACT.md`. It is the practical version, for whoever writes the next block. The two model blocks are
`batches/class9_biological_science_ch01_blockA.json` and `batches/class6_mathematics_ch01_blockA.json`.

## The draft
Write a text draft in the format at the top of `text_to_batch.py`, then turn it into the batch file. Every topic has
4 or 5 named mistakes and 12 questions: 5 E, 4 M, 3 H. Thinking levels: E Remember, Understand or Apply; M Understand,
Apply or Analyze; H Apply, Analyze or Evaluate. Give Remember and Understand their share where the topic has facts.
In Mathematics and Physical Science every Apply, Analyze or Evaluate question needs the fourth part, a `check`: a Python
expression that is `True` and recomputes the answer from the numbers in the question (not `True` or `1 == 1`). When there
is nothing to compute, use Understand, or check the fact that decides the answer.

## Named mistakes
- What a student wrongly thinks or does, in plain words, then "instead of" and what is right. Specific enough that a stranger
  can say which wrong option comes from it, and different enough from the topic's other mistakes that only one fits.
- Code: DOMAIN-CHAPTERWORD+CLASS-TOPICWORD-SLUG, capitals and digits, for example `NUM-KNOW6-RND-HALF`, `BIO-FOOD6-ING-SRC`.
  Domain: NUM, ALG, GEO, MEN, STA (Mathematics); PHY, CHE (Physical Science); BIO; SCI (General Science, or the fitting one);
  GEOG, HIS, POL, ECO (Social Studies). Never a code that is already used.
- Short code: Mathematics SE CE CON STEP UNIT NOT; Physical Science CON FORM UNIT CALC DIA MECH; Biological Science TERM
  DIA LABEL PROC EX MECH; General Science the same six, and UNIT CALC for measuring; Social Studies FACT CHRON CAUSE DEF MAP ANAL.
- Every named mistake is used by at least one wrong option.

## Questions
- Only what this chapter of the book teaches, or what a student can work out from it. Facts come from the pages; where the
  book is wrong or doubtful, ask something else and note it in your report.
- For the age: short sentences, everyday Indian names and situations, no trick wording, no double negatives, no "all of the
  above", no LaTeX. Fractions as 3/4, powers as x^2 or in words. Do not write "the book says" or "Activity-3": the
  student should not need the page.
- Exactly one option is right, and a careful teacher could not defend a second one. Check each wrong option once for this.
- Each wrong option is what its mistake really produces (work the wrong method through and use that number). Do not fill up with
  a random number. If only two mistakes fit, use one of them twice in different ways.
- Options alike in length and form. The right one must not stand out by being longer, more careful or the only one with a
  reason. Option texts all different, no option that repeats another in other words.
- Hard means two ideas together, working backwards, judging a method or finding the fault in an argument, never just big numbers.
- The hint helps without giving the answer away.
- No question needs a picture. Describe the thing in words if that is honest; if a topic cannot be asked without a picture,
  stop and say so. No song or poem lines, no real living person made to look bad, nothing about caste, religion or
  disability that could hurt a child; in Social Studies ask such topics as the book teaches them, with care.
- Vary the forms: direct, situation, find the mistake, which statement, work backwards, compare two students.

## Before you hand it over
`python3 text_to_batch.py draft.txt batches/<file>.json` and `python3 validate_batch.py batches/<file>.json` must end in PASS, with the
right answer longest in at most about a third. Then read every question once more as a student and once as a teacher.
