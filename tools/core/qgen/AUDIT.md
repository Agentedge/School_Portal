# Back-check of finished blocks (CONTRACT.md rule 15)

Blocks drafted before 10 Dec 2026 had a blind solve (most of them) but no blind tagging: nobody had checked that
each wrong option carries the right named mistake. The scheduled task "Class 10 question bank: back-check" works
down this list, the first line marked `to do` first, following `RUNBOOK.md` step 6 on a block that already exists.
Blocks drafted from 10 Dec 2026 on are checked when they are written and are not listed here.

Statuses: `to do`, `checked (<results>)`, `stuck (<reason>)`. "Solve too" means the block never had a blind solve by
a separate Claude agent (Chapter 1 Blocks A, B and D had none; Block C was solved only by the Gemini model that wrote it),
so the run does both checks on it; on every other block it does the tag check only.

| Subject | Chapter | Block | File | Questions | Wrong options | Checks | Status |
|---|---|---|---|---|---|---|---|
| Mathematics | 1 Real Numbers | A | `class10_mathematics_ch01_blockA.json` | 36 | 108 | solve too + tags | checked (tags 97 of 108 agree; 10 fixed; solve 36 of 36) |
| Mathematics | 1 Real Numbers | B | `class10_mathematics_ch01_blockB.json` | 60 | 180 | solve too + tags | checked (tags 158 of 180 agree; 20 fixed; solve 60 of 60) |
| Mathematics | 1 Real Numbers | C | `class10_mathematics_ch01_blockC.json` | 60 | 180 | solve too + tags | checked (tags 162 of 180 agree; 14 fixed; solve 60 of 60) |
| Mathematics | 1 Real Numbers | D | `class10_mathematics_ch01_blockD.json` | 48 | 144 | solve too + tags | checked (tags 122 of 144 agree; 13 fixed; solve 48 of 48) |
| Mathematics | 1 Real Numbers | E | `class10_mathematics_ch01_blockE.json` | 72 | 216 | tags | checked (tags 197 of 216 agree; 9 fixed) |
| Mathematics | 2 Sets | A | `class10_mathematics_ch02_blockA.json` | 60 | 180 | tags | checked (tags 171 of 180 agree; 5 fixed) |
| Mathematics | 2 Sets | B | `class10_mathematics_ch02_blockB.json` | 60 | 180 | tags | checked (tags 165 of 180 agree; 13 fixed) |
| Mathematics | 2 Sets | C | `class10_mathematics_ch02_blockC.json` | 60 | 180 | tags | checked (tags 170 of 180 agree; 5 fixed) |
| Mathematics | 2 Sets | D | `class10_mathematics_ch02_blockD.json` | 60 | 180 | tags | checked (tags 173 of 180 agree; 5 fixed) |
| Mathematics | 3 Polynomials | A | `class10_mathematics_ch03_blockA.json` | 60 | 180 | tags | checked (tags 165 of 180 agree; 11 fixed) |
| Mathematics | 3 Polynomials | B | `class10_mathematics_ch03_blockB.json` | 72 | 216 | tags | checked (tags 196 of 216 agree; 13 fixed) |
| Mathematics | 3 Polynomials | C | `class10_mathematics_ch03_blockC.json` | 60 | 180 | tags | checked (tags 170 of 180 agree; 8 fixed) |
| Mathematics | 3 Polynomials | D | `class10_mathematics_ch03_blockD.json` | 60 | 180 | tags | checked (tags 164 of 180 agree; 13 fixed) |
| Mathematics | 4 Pair of Linear Equations in Two Variables | A | `class10_mathematics_ch04_blockA.json` | 60 | 180 | tags | checked (tags 171 of 180 agree; 7 fixed) |
| Mathematics | 4 Pair of Linear Equations in Two Variables | B | `class10_mathematics_ch04_blockB.json` | 48 | 144 | tags | checked (tags 128 of 144 agree; 12 fixed) |
| Mathematics | 4 Pair of Linear Equations in Two Variables | C | `class10_mathematics_ch04_blockC.json` | 60 | 180 | tags | checked (tags 154 of 180 agree; 22 fixed) |
| Mathematics | 4 Pair of Linear Equations in Two Variables | D | `class10_mathematics_ch04_blockD.json` | 48 | 144 | tags | checked (tags 128 of 144 agree; 12 fixed) |
| Mathematics | 4 Pair of Linear Equations in Two Variables | E | `class10_mathematics_ch04_blockE.json` | 48 | 144 | tags | checked (tags 125 of 144 agree; 16 fixed) |
| Mathematics | 4 Pair of Linear Equations in Two Variables | F | `class10_mathematics_ch04_blockF.json` | 48 | 144 | tags | checked (tags 129 of 144 agree; 9 fixed) |
| Mathematics | 4 Pair of Linear Equations in Two Variables | G | `class10_mathematics_ch04_blockG.json` | 36 | 108 | tags | checked (tags 93 of 108 agree; 10 fixed) |
| Mathematics | 5 Quadratic Equations | A | `class10_mathematics_ch05_blockA.json` | 60 | 180 | tags | checked (tags 165 of 180 agree; 8 fixed) |
| Mathematics | 5 Quadratic Equations | B | `class10_mathematics_ch05_blockB.json` | 60 | 180 | tags | checked (tags 173 of 180 agree; 6 fixed) |
| Mathematics | 5 Quadratic Equations | C | `class10_mathematics_ch05_blockC.json` | 48 | 144 | tags | checked (tags 128 of 144 agree; 9 fixed) |
| Mathematics | 5 Quadratic Equations | D | `class10_mathematics_ch05_blockD.json` | 60 | 180 | tags | checked (tags 162 of 180 agree; 15 fixed) |
| Mathematics | 5 Quadratic Equations | E | `class10_mathematics_ch05_blockE.json` | 60 | 180 | tags | checked (tags 161 of 180 agree; 7 fixed) |
| Mathematics | 5 Quadratic Equations | F | `class10_mathematics_ch05_blockF.json` | 60 | 180 | tags | checked (tags 159 of 180 agree; 17 fixed) |
| Mathematics | 6 Progressions | A | `class10_mathematics_ch06_blockA.json` | 60 | 180 | tags | checked (tags 162 of 180 agree; 11 fixed) |
| Mathematics | 6 Progressions | B | `class10_mathematics_ch06_blockB.json` | 60 | 180 | tags | checked (tags 164 of 180 agree; 13 fixed) |
| Mathematics | 6 Progressions | C | `class10_mathematics_ch06_blockC.json` | 60 | 180 | tags | checked (tags 169 of 180 agree; 10 fixed) |
| Mathematics | 6 Progressions | D | `class10_mathematics_ch06_blockD.json` | 36 | 108 | tags | checked (tags 102 of 108 agree; 4 fixed) |
| Mathematics | 6 Progressions | E | `class10_mathematics_ch06_blockE.json` | 36 | 108 | tags | checked (tags 99 of 108 agree; 7 fixed) |
| Mathematics | 6 Progressions | F | `class10_mathematics_ch06_blockF.json` | 36 | 108 | tags | checked (tags 100 of 108 agree; 7 fixed) |
| Mathematics | 7 Coordinate Geometry | A | `class10_mathematics_ch07_blockA.json` | 48 | 144 | tags | checked (tags 136 of 144 agree; 1 fixed) |
| Mathematics | 7 Coordinate Geometry | B | `class10_mathematics_ch07_blockB.json` | 48 | 144 | tags | checked (tags 129 of 144 agree; 13 fixed) |
| Mathematics | 7 Coordinate Geometry | C | `class10_mathematics_ch07_blockC.json` | 36 | 108 | tags | checked (tags 101 of 108 agree; 7 fixed) |
| Mathematics | 7 Coordinate Geometry | D | `class10_mathematics_ch07_blockD.json` | 36 | 108 | tags | checked (tags 104 of 108 agree; 1 fixed) |
| Mathematics | 7 Coordinate Geometry | E | `class10_mathematics_ch07_blockE.json` | 48 | 144 | tags | checked (tags 136 of 144 agree; 7 fixed) |
| Mathematics | 7 Coordinate Geometry | F | `class10_mathematics_ch07_blockF.json` | 48 | 144 | tags | checked (tags 126 of 144 agree; 15 fixed) |
| Mathematics | 8 Similar Triangles | A | `class10_mathematics_ch08_blockA.json` | 48 | 144 | tags | checked (tags 142 of 144 agree; 2 fixed) |
| Mathematics | 8 Similar Triangles | B | `class10_mathematics_ch08_blockB.json` | 60 | 180 | tags | checked (tags 164 of 180 agree; 8 fixed) |
| Mathematics | 8 Similar Triangles | C | `class10_mathematics_ch08_blockC.json` | 60 | 180 | tags | checked (tags 172 of 180 agree; 2 fixed) |
| Mathematics | 8 Similar Triangles | D | `class10_mathematics_ch08_blockD.json` | 36 | 108 | tags | checked (tags 104 of 108 agree; 1 fixed) |
| Mathematics | 8 Similar Triangles | E | `class10_mathematics_ch08_blockE.json` | 36 | 108 | tags | checked (tags 96 of 108 agree; 9 fixed) |
| Mathematics | 8 Similar Triangles | F | `class10_mathematics_ch08_blockF.json` | 48 | 144 | tags | checked (tags 136 of 144 agree; 7 fixed) |
| Mathematics | 8 Similar Triangles | G | `class10_mathematics_ch08_blockG.json` | 36 | 108 | tags | checked (tags 99 of 108 agree; 5 fixed) |
| Mathematics | 9 Tangents and Secants to a Circle | A | `class10_mathematics_ch09_blockA.json` | 48 | 144 | tags | checked (tags 119 of 144 agree; 9 fixed) |
| Mathematics | 9 Tangents and Secants to a Circle | B | `class10_mathematics_ch09_blockB.json` | 48 | 144 | tags | checked (tags 109 of 144 agree; 25 fixed) |
| Mathematics | 9 Tangents and Secants to a Circle | C | `class10_mathematics_ch09_blockC.json` | 36 | 108 | tags | checked (tags 87 of 108 agree; 11 fixed) |
| Mathematics | 9 Tangents and Secants to a Circle | D | `class10_mathematics_ch09_blockD.json` | 48 | 144 | tags | checked (tags 135 of 144 agree; 5 fixed) |
| Mathematics | 10 Mensuration | A | `class10_mathematics_ch10_blockA.json` | 72 | 216 | tags | checked (tags 189 of 216 agree; 7 fixed) |
| Mathematics | 10 Mensuration | B | `class10_mathematics_ch10_blockB.json` | 48 | 144 | tags | checked (tags 137 of 144 agree; 3 fixed) |
| Mathematics | 10 Mensuration | C | `class10_mathematics_ch10_blockC.json` | 48 | 144 | tags | checked (tags 136 of 144 agree; 3 fixed) |
| Mathematics | 10 Mensuration | D | `class10_mathematics_ch10_blockD.json` | 60 | 180 | tags | checked (tags 171 of 180 agree; 6 fixed) |
| Mathematics | 11 Trigonometry | A | `class10_mathematics_ch11_blockA.json` | 48 | 144 | tags | checked (tags 119 of 144 agree; 10 fixed) |
| Mathematics | 11 Trigonometry | B | `class10_mathematics_ch11_blockB.json` | 36 | 108 | tags | checked (tags 94 of 108 agree; 6 fixed) |
| Mathematics | 11 Trigonometry | C | `class10_mathematics_ch11_blockC.json` | 36 | 108 | tags | checked (tags 94 of 108 agree; 7 fixed) |
| Mathematics | 11 Trigonometry | D | `class10_mathematics_ch11_blockD.json` | 36 | 108 | tags | checked (tags 89 of 108 agree; 9 fixed) |
| Mathematics | 11 Trigonometry | E | `class10_mathematics_ch11_blockE.json` | 48 | 144 | tags | checked (tags 128 of 144 agree; 10 fixed) |
| Mathematics | 11 Trigonometry | F | `class10_mathematics_ch11_blockF.json` | 48 | 144 | tags | checked (tags 121 of 144 agree; 10 fixed) |

59 blocks, 3000 questions, 9000 wrong options to check.

## Run log (newest first; one line per block: date, block, results, what was fixed, anything a person must look at)

- 2026-12-11: Maths Ch 11 Block F. Tag check 121 of 144; 10 options or tags changed: 2 tags corrected, 8 options replaced (11.5a q1; 11.5b q8, q12; 11.5c q1, q7, q10; 11.5d q8, q11; keys unchanged); 8 descriptions widened; 3 tags kept with reasons. Chapter 11 is now fully back-checked, and so is every block on this list. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 11 Block E. Tag check 128 of 144; 10 options or tags changed: 7 tags corrected, 3 options replaced or reworded (11.4a q9, q10; 11.4d q12; keys unchanged), 1 new named mistake (TRIG-COMP-OPP); 5 descriptions widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 11 Block D. Tag check 89 of 108; 9 options or tags changed: 5 tags corrected, 4 options replaced (11.3f q9; 11.3g q2, q5, q11; keys unchanged); 2 descriptions widened; 10 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 11 Block C. Tag check 94 of 108; 7 options or tags changed: 3 tags corrected, 4 options replaced (11.3b q4; 11.3c q6; 11.3d q4, q8; keys unchanged); 4 descriptions widened or sharpened; 7 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 11 Block B. Tag check 94 of 108; 6 options or tags changed: 2 tags corrected, 4 options replaced (11.3a q4, q5, q9, q12; keys unchanged); 5 descriptions widened or sharpened; 8 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 11 Block A. Tag check 119 of 144; 10 options or tags changed: 7 tags corrected, 3 options replaced (11.2.1a q7; 11.2.1b q6, q7; keys unchanged); 8 descriptions widened or sharpened; 15 tags kept with reasons (most of them options the agent could not name because the descriptions were too narrow). Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 10 Block D. Tag check 171 of 180; 6 options or tags changed: 2 tags corrected, 4 options replaced (10.4a q2, q8; 10.4c q8; 10.4d q11; keys unchanged); 7 descriptions widened or sharpened; 4 tags kept with reasons. Chapter 10 is now fully back-checked. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 10 Block C. Tag check 136 of 144; 3 tags corrected, 1 new named mistake (MEN-VADD-RULE); 5 descriptions widened; 5 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 10 Block B. Tag check 137 of 144; 3 options or tags changed: 1 tag corrected, 2 options replaced (10.2c q6, q10; keys unchanged); 5 descriptions widened or sharpened; 4 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 10 Block A. Tag check 189 of 216; 7 options or tags changed: 4 tags corrected, 3 options replaced (10.1c q1, 10.1f q2, q4; keys unchanged); 12 descriptions widened or sharpened; 3 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 9 Block D. Tag check 135 of 144; 5 options or tags changed: 3 tags corrected, 2 options replaced (9.4a q2, 9.4.1a q3; keys unchanged); 4 descriptions widened; 1 tag kept with a reason. Chapter 9 is now fully back-checked. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 9 Block C. Tag check 87 of 108; 11 options or tags changed: 5 tags corrected, 6 options replaced (9.3d q9, q12; 9.3e q1, q2, q7, q8; keys unchanged); 10 descriptions widened; 3 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 9 Block B. Tag check 109 of 144; 25 options or tags changed: 18 tags corrected, 1 question rewritten (9.2.1a q9: lines at 2, 5 and 8 cm, answer now "2 cm and 8 cm", key letter unchanged), 4 options replaced (9.3a q8, 9.3b q1, 9.3.1a q1, q9; keys unchanged); 10 descriptions widened; 2 tags kept with reasons. A teacher should look at 9.2.1a q9 (changed question).
- 2026-12-11: Maths Ch 9 Block A. Tag check 119 of 144; 9 options or tags changed: 3 tags corrected, 6 options replaced (9.1.1a q2, q10; 9.2a q8; 9.2b q4 (two), q7; keys unchanged); 12 descriptions widened or sharpened; 5 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 8 Block G. Tag check 99 of 108; 5 tags corrected; 3 descriptions widened; 4 tags kept with reasons. Chapter 8 is now fully back-checked. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 8 Block F. Tag check 136 of 144; 7 options or tags changed: 4 tags corrected, 3 options replaced (8.6b q6, 8.6d q5, 8.6d q6; keys unchanged); 1 description widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 8 Block E. Tag check 96 of 108; 9 options or tags changed: 6 tags corrected (3 to a new named mistake 8.5b WHYSIM), 3 options replaced (8.5c q1, q5, q11; keys unchanged); 3 descriptions widened or sharpened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 8 Block D. Tag check 104 of 108; 1 tag corrected (8.4g q2 B); 1 description widened; 2 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 8 Block C. Tag check 172 of 180; 2 tags corrected (8.4e q12 A and C, to a new named mistake READBACK); 3 descriptions widened; 2 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 8 Block B. Tag check 164 of 180; 8 tags corrected; 5 descriptions widened; 8 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 8 Block A. Tag check 142 of 144; 2 tags corrected (both in 8.2c q6, which asks only for an angle); 1 description widened. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 7 Block F. Tag check 126 of 144; 15 options or tags changed: 7 tags corrected, 8 options replaced; 3 descriptions widened; 3 tags kept with reasons. More than 10 changes: a teacher should look at 7.9.1a q10, 7.9.2b q3 and 7.9.2b q9 first.
- 2026-12-11: Maths Ch 7 Block E. Tag check 136 of 144; 7 options or tags changed: 2 tags corrected, 5 options replaced; 2 descriptions widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 7 Block D. Tag check 104 of 108; 1 tag corrected; 3 descriptions widened; 4 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 7 Block C. Tag check 101 of 108; 7 options or tags changed: 4 tags corrected, 3 options replaced; 1 description widened. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 7 Block B. Tag check 129 of 144; 13 options or tags changed: 9 tags corrected, 4 options replaced; 2 descriptions widened; 2 tags kept with reasons. More than 10 changes: a teacher should look at 7.4c q1, 7.4c q9 and 7.4e q2 first.
- 2026-12-11: Maths Ch 7 Block A. Tag check 136 of 144; 1 tag corrected; 4 descriptions widened; 7 tags kept with reasons (4 of them in questions that ask only which line two points lie on). Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 6 Block F. Tag check 100 of 108; 7 options or tags changed: 4 tags corrected, 3 options replaced; 2 descriptions widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 6 Block E. Tag check 99 of 108; 7 options or tags changed: 2 tags corrected, 5 options replaced (6.5b q4 reworded to ask which list is a GP; same book lists, answer 4, 20, 100, 500); 2 descriptions widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 6 Block D. Tag check 102 of 108; 4 options or tags changed: 2 tags corrected, 2 options replaced; 1 description widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 6 Block C. Tag check 169 of 180; 10 options or tags changed: 3 tags corrected, 7 options replaced; 1 description widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 6 Block B. Tag check 164 of 180; 13 options or tags changed: 6 tags corrected, 7 options replaced or reworded; 1 description widened; 2 tags kept with reasons. More than 10 changes: a teacher should look at 6.3a q6, 6.3b q5 and 6.3c q10 first.
- 2026-12-11: Maths Ch 6 Block A. Tag check 162 of 180; 11 options or tags changed: 3 tags corrected, 8 options replaced; 5 descriptions widened; 2 tags kept with reasons. More than 10 changes: a teacher should look at 6.2d q10, 6.2d q11 and 6.2d q12 first.
- 2026-12-11: Maths Ch 5 Block F. Tag check 159 of 180; 17 options or tags changed: 10 tags corrected, 7 options replaced; 5 descriptions widened; 4 tags kept with reasons. More than 10 changes: a teacher should look at 5.5d q11, 5.5d q12 and 5.5e q12 first.
- 2026-12-11: Maths Ch 5 Block E. Tag check 161 of 180; 7 options or tags changed: 1 tag corrected, 6 options replaced; 6 descriptions widened; 5 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 5 Block D. Tag check 162 of 180; 15 options or tags changed: 6 tags corrected, 9 options replaced; 2 descriptions widened; 3 tags kept with reasons. More than 10 changes: a teacher should look at 5.4b q9, 5.4d q9 and 5.4d q12 first.
- 2026-12-11: Maths Ch 5 Block C. Tag check 128 of 144; 9 options or tags changed: 3 tags corrected, 6 options replaced; 5 descriptions widened; 6 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 5 Block B. Tag check 173 of 180; 6 options or tags changed: 2 tags corrected, 4 options replaced; 1 description widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 5 Block A. Tag check 165 of 180; 8 options or tags changed: 3 tags corrected, 5 options replaced, 1 new named mistake (ALG-QUAD-DEF-SCALE); 5 descriptions widened; 3 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 4 Block G. Tag check 93 of 108; 10 options or tags changed: 5 tags corrected, 5 options replaced; 3 descriptions widened; 6 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 4 Block F. Tag check 129 of 144; 9 options or tags changed: 5 tags corrected, 4 options replaced; 3 descriptions widened; 6 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-11: Maths Ch 4 Block E. Tag check 125 of 144; 16 options or tags changed: 8 tags corrected, 8 options replaced, 2 new named mistakes (AGEDIGIT-TWOFACTS, AGEDIGIT-GAPFIXED); 2 descriptions widened; 3 tags kept with reasons. More than 10 changes: a teacher should look at 4.3.2c q8, 4.3.2c q12 and 4.3.2d q8 first.
- 2026-12-11: Maths Ch 4 Block D. Tag check 128 of 144; 12 options or tags changed: 6 tags corrected, 6 options replaced or reworded; 4 descriptions widened or sharpened; 5 tags kept with reasons. More than 10 changes: a teacher should look at 4.2.3f q10, 4.3.1a q8 and 4.3.1b q5 first.
- 2026-12-11: Maths Ch 4 Block C. Tag check 154 of 180; 22 options or tags changed: 6 tags corrected, 16 options replaced or reworded (4.2.3d q9's question reworded to ask for which k the lines are parallel; same answer), 1 new named mistake (FINDK-CONSTMEET); 5 descriptions widened or sharpened; 4 tags kept with reasons. More than 10 changes: a teacher should look at 4.2.3d q9, 4.2.3d q10 and 4.2.3e q11 first.
- 2026-12-11: Maths Ch 4 Block B. Tag check 128 of 144; 12 options or tags changed: 2 tags corrected, 10 options replaced or reworded (6 of them in 4.2.1c, the topic on the words consistent and dependent); 1 description widened; 4 tags kept with reasons. More than 10 changes: a teacher should look at 4.2.1c q2, q3 and q9 first.
- 2026-12-11: Maths Ch 4 Block A. Tag check 171 of 180; 7 options or tags changed: 4 tags corrected, 3 options replaced (the key of 4.2a q9 reworded, answer unchanged); 2 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-10: Maths Ch 3 Block D. Tag check 164 of 180; 13 options or tags changed: 7 tags corrected, 6 options replaced; 1 description widened; 3 tags kept with reasons. More than 10 changes: a teacher should look at 3.7c q5, 3.7c q10 and 3.7e q12 first.
- 2026-12-10: Maths Ch 3 Block C. Tag check 170 of 180; 8 options or tags changed: 2 tags corrected, 6 options replaced (five of them needed two mistakes at once or none); 1 description widened; 2 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-10: Maths Ch 3 Block B. Tag check 196 of 216; 13 options or tags changed: 6 tags corrected, 7 options replaced or reworded; 5 descriptions widened or sharpened; 7 tags kept with reasons. More than 10 changes: a teacher should look at 3.4.2b q9, q10 and q11 and 3.4.3b q11 first.
- 2026-12-10: Maths Ch 3 Block A. Tag check 165 of 180; 11 options or tags changed: 4 tags corrected, 7 options replaced or given reasons (five of them needed two mistakes at once); 1 description widened; 3 tags kept with reasons. More than 10 changes: a teacher should look at 3.2a q7, 3.2a q11 and 3.2.2a q12 first.
- 2026-12-10: Maths Ch 2 Block D. Tag check 173 of 180; 5 options or tags changed: 3 tags corrected, 2 options replaced; 1 description widened; 1 tag kept with a reason. Nothing for a person beyond the usual teacher review.
- 2026-12-10: Maths Ch 2 Block C. Tag check 170 of 180; 5 options or tags changed: 4 tags corrected, 1 option replaced; 5 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-10: Maths Ch 2 Block B. Tag check 165 of 180; 13 options or tags changed: 8 tags corrected, 4 options replaced (2.4.1b q5 B and C reworked), 1 new named mistake (LIST-PATTERN); 3 descriptions widened or sharpened; 1 tag kept with a reason. More than 10 changes: a teacher should look at 2.4.1b q5 and 2.4a q11 first.
- 2026-12-10: Maths Ch 2 Block A. Tag check 171 of 180; 5 options or tags changed: 2 tags corrected, 2 options replaced, 1 new named mistake (MEM-ISSET); 2 descriptions widened; 2 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-10: Maths Ch 1 Block E. Tag check 197 of 216; 9 options or tags changed: 3 tags corrected, 6 options replaced, 1 new named mistake (LOGVAL-ZEROEXP); 2 descriptions widened; 8 tags kept with reasons. Nothing for a person beyond the usual teacher review.
- 2026-12-10: Maths Ch 1 Block D. Blind solve 48 of 48. Tag check 122 of 144; 13 options or tags changed: 10 tags corrected, 3 options replaced, 1 new named mistake (OPS-APPROX); 3 descriptions widened; 6 tags kept with reasons. More than 10 changes: a teacher should look at 1.3a q7 and 1.3b q9 first.
- 2026-12-10: Maths Ch 1 Block C. Blind solve 60 of 60. Tag check 162 of 180; 14 options or tags changed: 7 tags corrected, 7 options replaced, 2 new named mistakes (PLACES-DIFF, RTOF-DENOM), 1 keyed answer reworded (1.2.1b q9, meaning unchanged); 2 descriptions sharpened, 2 tags kept with reasons. More than 10 changes: a teacher should look at 1.2.1c q10 and 1.2.2b q5 first.
- 2026-12-10: Maths Ch 1 Block B. Blind solve 60 of 60. Tag check 158 of 180; 20 changed: 13 tags corrected, 7 options replaced (1.2b q10 was reworked), 3 new named mistakes (HCF-ATLEAST, HCF-PRODUCT, FTA-EXPFIVE). More than 10 changes: a teacher should look at 1.2a q12, 1.2b q10 and 1.2c q10 first.
- 2026-12-10: Maths Ch 1 Block A. Blind solve 36 of 36. Tag check 97 of 108; 10 changed: 5 tags corrected, 3 options replaced (no named mistake led to them), 2 new named mistakes (EUC-DROPREM, FORM-DROPCONST). Nothing for a person beyond the usual teacher review.

