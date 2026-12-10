# Class 10 Mathematics, Chapter 1: Real Numbers

Source: SCERT Telangana, *Mathematics, Class X*, first published 2014, 2024-25 impression, pp. 1-27.
Official copy: https://scert.telangana.gov.in/pdf/publication/ebooks/10%20mathematics%20em%202024-25.pdf
Read on 2026-12-09. No 2026-27 dated copy could be found online. The school (Stephen) confirmed on
9 Dec 2026 that the syllabus is unchanged for 2026-27. That is his word, not a page-by-page comparison;
a teacher should still check this topic list against the book used in class.

Textbook sections: 1.1 Introduction (division algorithm, Euclid's algorithm, Exercise 1.1);
1.2 The Fundamental Theorem of Arithmetic (Exercise 1.2); 1.2.1 Rational numbers and their decimal
expansions; 1.2.2 Non-terminating, recurring decimals (Exercise 1.3); 1.3 Irrational numbers
(Exercise 1.4); 1.4 Exponentials revision; 1.4.1 Exponentials and logarithms, properties of
logarithms (Exercise 1.5). Theorems 1.1 to 1.6.

Note: this chapter is NOT the same as the NCERT chapter. The state book includes logarithms.

## Topic list (23 topics, all unverified)

| Block | Code | Topic | Status |
|---|---|---|---|
| A | 1.1a | Division algorithm: a = bq + r with 0 <= r < b | 12 questions drafted |
| A | 1.1b | HCF of two numbers by Euclid's algorithm | 12 questions drafted |
| A | 1.1c | Forms of positive integers from the division algorithm; squares and cubes | 12 questions drafted |
| B | 1.2a | Prime factorisation and the Fundamental Theorem of Arithmetic | 12 questions drafted |
| B | 1.2b | HCF by prime factorisation | 12 questions drafted |
| B | 1.2c | LCM by prime factorisation | 12 questions drafted |
| B | 1.2d | HCF x LCM = product of the two numbers | 12 questions drafted |
| B | 1.2e | Last-digit and composite-number arguments (can 6^n end in 0?) | 12 questions drafted |
| C | 1.2.1a | Terminating decimal to p/q form | 12 questions written by the generator |
| C | 1.2.1b | Terminating decimals: denominator of the form 2^n 5^m (Theorems 1.3, 1.4) | 12 questions written by the generator |
| C | 1.2.1c | Number of decimal places from the powers of 2 and 5 | 12 questions written by the generator |
| C | 1.2.2a | Non-terminating recurring decimals and the repeating block (Theorem 1.5) | 12 questions written by the generator |
| C | 1.2.2b | Recurring decimal to p/q form | 12 questions written by the generator |
| D | 1.3a | Telling rational from irrational numbers | 12 questions drafted |
| D | 1.3b | If a prime p divides a^2 then p divides a (Theorem 1.6) | 12 questions drafted |
| D | 1.3c | Proving that the square root of a prime is irrational (proof by contradiction) | 12 questions drafted |
| D | 1.3d | Sums and products of a rational and an irrational number | 12 questions drafted |
| E | 1.4a | Laws of exponents (revision) | 12 questions drafted |
| E | 1.4.1a | Logarithm and exponential forms: a^x = N and log_a N = x | 12 questions drafted |
| E | 1.4.1b | Evaluating logarithms; log 1, log_a a; why log of 0 does not exist | 12 questions drafted |
| E | 1.4.1c | Product rule: log xy = log x + log y | 12 questions drafted |
| E | 1.4.1d | Quotient rule: log (x/y) = log x - log y | 12 questions drafted |
| E | 1.4.1e | Power rule: log x^m = m log x; expanding and combining logs | 12 questions drafted |

At 5 Easy + 4 Medium + 3 Hard, this chapter is 276 questions. All 23 topics are now drafted (Blocks A to E).

## Block A briefs

### 1.1a Division algorithm
- Core idea: for positive integers a and b there is exactly one pair q, r with a = bq + r and 0 <= r < b.
- Must know: r can be 0; r is never equal to or more than b; q and r are unique; if a < b then q = 0 and r = a.
- Easy tests: the condition on r, finding q and r, spotting a correct line.
- Medium tests: building the number from b, q and r; counting possible remainders; finding the fault in a line.
- Hard tests: what happens to the remainder when the number changes; uniqueness; the case a < b.
- Named mistakes: REMBIG, RNOTZERO, SWAPQR, SWAPAB, DROPREM, REMFIXED, CALC.

### 1.1b Euclid's algorithm for HCF
- Core idea: divide, then divide the old divisor by the remainder, until the remainder is 0. The last divisor is the HCF.
- Must know: which pair is divided next; the HCF is the last divisor, not the last quotient and not an earlier remainder.
- Easy tests: the rule in words, short two- and three-step runs, the next step.
- Medium tests: longer runs, word problems that need "the largest number that divides both", finding a mistake.
- Hard tests: working backwards from the steps, three numbers, judging a faulty method that lands on the right answer.
- Named mistakes: STOPEARLY, QUOT, SMALLER, WRONGDIV, DROPREM (added in the back-check: leaves the remainder out when building a number back from a step), CALC.

### 1.1c Forms of positive integers
- Core idea: dividing by b sorts every positive integer into exactly b forms: bq, bq + 1, ..., bq + (b - 1).
- Must know: which forms are odd or even; a proof must cover every form; squares are 3m or 3m + 1; cubes are 9m, 9m + 1 or 9m + 8.
- Easy tests: the forms for b = 2 and b = 3, odd and even forms, placing a number in a form.
- Medium tests: remainder of a square, forms of squares, odd integers as 6q + 1, 6q + 3, 6q + 5.
- Hard tests: forms of cubes, exactly one of n, n + 2, n + 4 divisible by 3, judging an incomplete proof.
- Named mistakes: REMRANGE, ODDEVEN, ONECASE, SAMEREM, QDEP, SQEXP, DROPCONST (added in the back-check: forgets the constant term after expanding, so calls the number a multiple of 3), CALC.

## Block B briefs

Textbook facts used: Theorem 1.2; Example 3 (4^n cannot end in 0); Example 4 (HCF and LCM of 12 and 18);
HCF = product of the smallest power of each common prime factor; LCM = product of the greatest power of
each prime factor; "for any two positive integers a and b, HCF(a, b) x LCM(a, b) = a x b" (the book states
it for two numbers and does not discuss three); Do This (2310; 120 and 90; 50 and 60; 37 and 49);
Exercise 1.2 (140, 156, 3825, 5005, 7429; 12, 15, 21; 17, 23, 29; 8, 9, 25; 72, 108; 306, 657; 6^n;
7 x 11 x 13 + 13; 7 x 6 x 5 x 4 x 3 x 2 x 1 + 5; (17 x 11 x 2) + (17 x 11 x 1 x 5); units digit of 6^100).
The Try This item prints as "3n 4m cannot end with the digit 0 or 5"; the sign between the two powers is
missing in the online copy. It is taken as 3^n x 4^m here. A teacher should confirm from the printed book.

### 1.2a Prime factorisation and the theorem
- Core idea: every composite number is a product of primes in exactly one way, apart from order.
- Must know: every factor must be prime; 1 is not a prime; repeated primes are written as powers.
- Named mistakes: NONPRIME, ONEPRIME, MISSREP, ORDER, PRIMECOMP, CALC.

### 1.2b HCF by prime factorisation
- Core idea: HCF = product of the smallest power of each common prime factor.
- Must know: only common primes count; no common prime means HCF = 1; the HCF cannot exceed the numbers.
- Named mistakes: GREATEST, ALLPRIMES, NOPOWER, NOCOMMON, ATLEAST and PRODUCT (both added in the back-check: thinks the HCF only has to divide both numbers; multiplies the numbers), CALC.

### 1.2c LCM by prime factorisation
- Core idea: LCM = product of the greatest power of each prime factor of the numbers.
- Must know: primes in only one number still count; the LCM is the product only when no prime is shared.
- Named mistakes: SMALLEST, PRODUCT, NOPOWER, COMMONONLY, CALC.

### 1.2d HCF x LCM = product
- Core idea: for two positive integers, HCF x LCM = product of the numbers.
- Must know: it is for two numbers; rearranging it finds a missing LCM, HCF or number; a failed check means a wrong value.
- Named mistakes: THREE, INVERT, SWAP, ADD, RESTRICT, CALC.

### 1.2e Using the theorem
- Core idea: a number ends in 0 only if 2 and 5 are both prime factors; a sum with a common factor is composite.
- Must know: reason from the prime factors, not from trying values; "product of primes plus a prime" is composite only when the added prime is a factor of the product.
- Named mistakes: NEEDFIVE, TRYFEW, SUMPRIME, ODDPRIME, EXPFIVE (added in the back-check: thinks an exponent of 5, or a multiple of 5, brings in the prime factor 5), CALC.

## Block C briefs

Kept as data in `class10_mathematics_ch01_blockC.json` (the generator reads briefs as JSON). Textbook facts used:
Theorems 1.3 to 1.5, Examples 5 and 6, the Do This items on pp. 11-12 and Exercise 1.3 (pp. 10-14).
Two things for a teacher to confirm from the printed book: (1) the rule "decimal places = the larger of the powers
of 2 and 5" is used in topic 1.2.1c as a consequence of the book's method; one generated hint calls it "the theorem
from the textbook"; (2) Exercise 1.3 item 4 was garbled in the online copy and is taken as 43.123456789,
0.120120012000120000... and 43.123456789 recurring.
Added in the back-check (10 Dec 2026), recorded here and in the batch file, not in the briefs JSON: 1.2.1c
NUM-REAL-PLACES-DIFF (takes the difference of the powers of 2 and 5 as the number of places); 1.2.2b NUM-REAL-RTOF-DENOM
(thinks the denominator of a terminating decimal can have primes other than 2 and 5). The descriptions of
NUM-REAL-REC-BLOCK and NUM-REAL-REC-DIV were sharpened in the batch file (see Back-check).

## Block D briefs

Textbook facts used (pp. 14-17): definition of an irrational number; examples √2, √3, √15, π, 0.10110111011110...;
Theorem 1.6 (a prime p dividing a² divides a) and its Do This (p = 2, 3, 5, 7 against a² = 1, 4, 9, 25, 36, 49, 64, 81);
√d is irrational when d is a positive integer that is not a perfect square (√6, √8, √15, √24); Example 7 (√2),
Example 8 (5 - √3), Example 9 (3√2), Example 10 (√2 + √3); the note that √2 + (-√2) = 0 and √2 × 3√2 = 6;
Exercise 1.4 (1/√2, 3 + √5, 6 + √2, √5, 3 + 2√5).
Exercise 1.4 item 2 was garbled in the online copy (it read "p√q"; the printed book most likely has √p + √q). No question uses it.

### 1.3a Telling rational from irrational
- Core idea: irrational means it cannot be written as p/q. In decimals: non-terminating and non-recurring.
- Named mistakes: ROOTALL, ENDLESS, PATTERN, PIFRAC, SQUARE.

### 1.3b Theorem 1.6
- Core idea: if a prime p divides a², then p divides a. It can fail for a number that is not prime (4 divides 36 but not 6).
- Named mistakes: COMPOSITE, SQUAREP, REVERSE, CALC.

### 1.3c Proof by contradiction
- Core idea: assume √p = a/b with no common factor; get p divides a, then p divides b; that contradicts the assumption.
- Named mistakes: NOCOPRIME, ORDER, ASSUME, EXAMPLE, SQUARE.

### 1.3d Rational with irrational
- Core idea: rational ± irrational is irrational; non-zero rational × irrational is irrational; two irrationals can give a rational.
- Named mistakes: IRRIRR, RATKILL, ZERO, ROOTADD, ISOLATE, APPROX (added in the back-check: treats a decimal value of a root, such as √3 = 1.7, as exact).

## Block E briefs

Textbook facts used (pp. 17-27): the seven laws of exponents for non-zero a, b and integers m, n; the Do This on p. 17
(2^1, (4.73)^0, (-1)^4, (0.25)^-1; 16 x 64, 25 x 125, 128 / 32 in exponential form); 2^x = 4, 3^y = 81, 10^z = 100000; the table
and curve of y = 2^x (x from -3 to 3) and the reading that x in 2^x = 5 lies between 2 and 3 and is called log_2 5; the
definition "log_a N = x means a^x = N, for positive a and N with a not equal to 1"; base 10 is the common logarithm and is
written without a base; the Do This and Try This on changing forms (7 = 2^x, 10 = 5^b, 100 = 10^z, log_10 100 = 2,
log_5 25 = 2, log_2 2 = 1, log_2 32, log_5 625, log_10 10000); Think and Discuss (does log_2 0 exist; log_b b = 1;
log_b 1 = 0; log_b b^x = x; log_x 16 = 2 gives x = 4); the product, quotient and power rules with their proofs;
log_10 100000 from 1000 x 100; log_2 32 from 2^5; 2^x = 3^5 gives x = 5 log_2 3; a raised to log_a N is N;
Examples 11 to 14; Exercise 1.5 items 1 to 5 and 9, and log_10 2 = 0.3010 from the Optional Exercise.

For a teacher to confirm from the printed book (the online copy loses many symbols on these pages):
1. Law (iii) reads "(ab)^m = a^m a^m" in the online copy. It is taken as (ab)^m = a^m b^m.
2. The signs for "not equal to" are missing, so "a is not 1" in the definition and in the three rules is read from the
   summary on p. 27 and from the standard definition.
3. These items could not be read and NO question uses them: Do This p. 17 items (vi) and (vii); Do This p. 21 items 1(iii),
   1(v) and 2(iv); the Do This after the power rule (p. 24, four items); Try This p. 24 item (iv); Exercise 1.5 items
   1(viii), 1(ix), 2(iii) to 2(v), 6 and 8; Optional Exercise item 3.
4. Example 13 prints as "3x = 5x2" and is taken as 3^x = 5^(x-2). No question copies it; 1.4.1e has one question of the
   same kind with other numbers (2^(x+1) = 3^x).
5. The value log 3 = 0.4771 is given inside one question (1.4.1c); it is not printed in this chapter.
6. Small raised and lowered letters (as in a^m, log_a) are typed as special characters in the batch file. Check that they
   show properly on the school's phones before these questions reach students.

### 1.4a Laws of exponents (revision)
- Core idea: for the same base, multiplying adds the exponents, dividing subtracts them, a power of a power multiplies them.
- Must know: a^0 = 1 for non-zero a; a^-m = 1/a^m (a reciprocal, not a negative number); (ab)^m and (a/b)^m give the exponent to every part; write numbers to the same base before using a law.
- Easy tests: the product law, a^0, a negative exponent, one-step values.
- Medium tests: writing numbers as powers of one base, two laws in a row, a fraction with a negative exponent, spotting the expression that is not equal.
- Hard tests: finding an unknown exponent, judging a three-step working, two bases with a negative exponent in the denominator.
- Named mistakes: MULTEXP, ADDPOW, DIVEXP, ZERO, NEGSIGN, BASEEXP, PARTPOW, CALC.

### 1.4.1a Logarithm and exponential forms
- Core idea: log_a N = x says the same thing as a^x = N. The logarithm is the exponent.
- Must know: which of the three numbers is the base, the exponent and the number; a and N are positive and a is not 1; log with no base means base 10; a logarithm need not be a whole number (log_2 5 lies between 2 and 3).
- Easy tests: the definition, changing one form into the other, the base of a common logarithm.
- Medium tests: a negative exponent and a fraction, finding the number from the logarithm, where the logarithm is not defined.
- Hard tests: two statements in a chain, judging "log_2 5 has no value", a fraction as the base.
- Named mistakes: SWAPNX, SWAPBASE, EXPBASE, BASETEN, TIMES, DOMAIN, WHOLEONLY, SIGN.

### 1.4.1b Evaluating logarithms
- Core idea: to find log_a N, ask "a raised to which power gives N?".
- Must know: log_a a = 1 and log_a 1 = 0; the logarithm of 0 does not exist because no power of a positive base is 0; a number between 0 and 1 has a negative logarithm (base above 1); a root gives a fraction (log_25 5 = 1/2); a base is never negative.
- Easy tests: whole-number values, log 1 and log_a a, why log_2 0 does not exist.
- Medium tests: negative values, a fractional value, log_x 16 = 2.
- Hard tests: log_27 9 through a common base, solving log_a (2x - 5) = 0, judging "the reciprocal has the reciprocal logarithm".
- Named mistakes: DIVIDE, ONEZERO, ZEROLOG, NEGLOG, INVERT, NEGBASE, ZEROEXP (added in the back-check: forgets that a⁰ = 1, so says logₐ 1 does not exist), CALC.

### 1.4.1c Product rule
- Core idea: log_a (xy) = log_a x + log_a y, because a^m x a^n = a^(m+n).
- Must know: it is for a product, never for a sum; the bases must be the same; it works both ways (expanding and joining).
- Easy tests: the rule, one expansion, log 2 + log 5, spotting a correct use.
- Medium tests: log_2 15 from log_2 3 and log_2 5, three terms, the key line of the proof, log 6 from given values.
- Hard tests: solving log_2 x + log_2 4 = 5, judging log (2 + 3) = log 2 + log 3, log_2 60.
- Named mistakes: SUMLOG, MULTLOG, ADDARG, MINUS, BASEMIX, EXPLAW, NOLOG, CALC.

### 1.4.1d Quotient rule
- Core idea: log_a (x/y) = log_a x - log_a y, because a^m / a^n = a^(m-n).
- Must know: the top number's logarithm comes first; log x / log y is not log (x/y); log x - log y is not log (x - y).
- Easy tests: the rule, one expansion, log_2 16 - log_2 2, spotting a correct use.
- Medium tests: log_2 (5/3) in terms of x and y, two subtractions, the key line of the proof, log 5 from log 2.
- Hard tests: log_2 7.5 (product and quotient together), judging log_2 8 / log_2 2, solving log x - log 5 = 1.
- Named mistakes: DIVLOG, SUBARG, ORDER, PLUS, NOLOG, CALC.

### 1.4.1e Power rule; expanding and combining
- Core idea: log_a x^m = m log_a x. With the product and quotient rules it expands any product of powers and joins any sum of multiples.
- Must know: the exponent becomes a multiplier of the logarithm, not of the number; an exponent belongs only to its own letter; (1/2) log x is the logarithm of the square root; a raised to log_a N is N.
- Easy tests: the rule, one expansion, 3 log 2 as one logarithm, log_2 32 from 2^5, 2 raised to log_2 7.
- Medium tests: log (8/27), 2 log 3 - 3 log 2, log (x^2 y^3 z^4), finding x as in Example 14.
- Hard tests: solving 2^(x+1) = 3^x, judging log (xy^2) = 2 log (xy), the identity from x^2 + y^2 = 25xy (Exercise 1.5 item 5).
- Named mistakes: POWLOG, COEFIN, DROPCOEF, ALLPOW, SIGN, RATIO, INVERSE, CALC.

## Back-check (CONTRACT.md rule 15, done after drafting)

### Block A (10 Dec 2026): blind solve 36 of 36; tag check 97 of 108, 10 changed
- 1.1a q1 D (0 ≤ r < q): tag SWAPQR to SWAPAB. The option compares r with the quotient in place of the divisor.
- 1.1a q5 C (q = 17, r = 0): tag CALC to SWAPAB. The student puts the divisor 17 in the quotient's place.
- 1.1a q9 D (infinitely many remainders): tag SWAPQR to REMBIG. Only a student who lets the remainder be as big as he likes gets no limit.
- 1.1b q4 C (divide 102 by 3): tag QUOT to WRONGDIV. Dividing the remainder by the quotient is the wrong pair, as WRONGDIV says.
- 1.1b q6 C: option 17 replaced by 255 (SMALLER). No named mistake gave 17; it is only a smaller common factor.
- 1.1b q9 D: option 85 litres replaced by 40 litres (CALC: 850 - 680 slipped to 160 gives 680 = 160 × 4 + 40, 160 = 40 × 4). No named mistake gave 85.
- 1.1b q10 B (a = 126): new named mistake NUM-REAL-EUC-DROPREM (STEP) for this topic; it was tagged CALC, but 63 × 2 without the 21 is the remainder left out, not a slip.
- 1.1c q2 D (3q + 1 as the odd form): tag ODDEVEN to ONECASE. 3q + 1 is odd only for some q (q = 0 gives 1), the same reasoning as q3 C.
- 1.1c q6 D (remainder 0): new named mistake NUM-REAL-FORM-DROPCONST (STEP). Checking any one value gives 1, so ONECASE could not lead to 0; forgetting the 4 in 9q² + 12q + 4 does.
- 1.1c q7 D: option "3m + 1 or 3m + 2" (tagged CALC, needed two mistakes at once) replaced by "3m + 1 only" (REMRANGE: leaves remainder 0 out, so only 3q + 1 and 3q + 2 are squared).
- Kept: 1.1c q2 B (2q + 2) stays REMRANGE, though the agent said ODDEVEN. 2q + 2 is not a division-algorithm form at all (remainder 2 equals the divisor), and A (2q) already carries ODDEVEN.
- Kept, from the solver's notes: 1.1c q1 B and q9 D list true but redundant forms (2q + 2, 6q + 7). The stems say "using the division algorithm", which needs 0 ≤ r < b, so they are not its forms; the solver also chose the keyed answer.

### Block B (10 Dec 2026): blind solve 60 of 60; tag check 158 of 180, 20 changed
- 1.2a q9 A (2 appears 3 times in 96): tag NONPRIME to MISSREP. The answer is a power that is too small, which is what MISSREP describes.
- 1.2a q10 D ("both are prime factorisations"): tag ORDER to NONPRIME. It accepts 7 × 143; the order of primes plays no part.
- 1.2a q12 C and D: options replaced; no named mistake led to "6 has no prime factorisation at all" or "the two lines are the same". New C: "6 is itself a prime" (PRIMECOMP). New D: "2 × 3 and 3 × 2 already show more than one factorisation" (ORDER).
- 1.2b q10 A, B, C: options k = 3, k = 1 and "any k from 2 upwards" had no named mistake behind them. New A: "the HCF always has 2³" (GREATEST). New B: "the HCF is always 2 × 3 = 6" (NOPOWER). C kept, now tagged with a new named mistake NUM-REAL-HCF-ATLEAST (CON): thinks the HCF only has to divide both numbers. Key (k = 2) unchanged; the check line shows k = 3 gives 108.
- 1.2b q11 D (p⁵ × q⁴): new named mistake NUM-REAL-HCF-PRODUCT (CON): multiplies the numbers. It was tagged CALC.
- 1.2c q5 D: option 86 (adding the numbers; no named mistake) replaced by "There is no LCM, because 37 and 49 have no common prime" (COMMONONLY). Check line trimmed to match.
- 1.2c q10 B (k = 3): tag SMALLEST to CALC (720 factorised with only 2³). SMALLEST cannot give any k here.
- 1.2c q10 D: option k = 2 (no named mistake) replaced by "No value of k works: the LCM can have at most 2³" (SMALLEST).
- 1.2d q1 D: option a² × b² (no named mistake) replaced by "a × b, but only when a and b are both prime" (RESTRICT).
- 1.2d q9 D ("divide by 12 first, then it holds for three numbers"): tag INVERT to THREE. The belief behind it is that the relation can be made to work for three numbers.
- 1.2d q10 B (HCF 12) and q12 B (HCF 7.5): tag CALC to SWAP. Both report the wrong quantity (12 is 3 × 4; 7.5 blames the HCF when the LCM is wrong); neither has an arithmetic slip.
- 1.2e q3 A, q6 B, q7 B, q10 A, q11 C: tag NEEDFIVE to a new named mistake NUM-REAL-FTA-EXPFIVE (CON): thinks an exponent of 5 or a multiple of 5 brings in the factor 5. NEEDFIVE (forgetting that both 2 and 5 are needed) does not lead to these options.
- Kept: 1.2a q7 C (5 × 11 × 91) stays PRIMECOMP, though the agent said NONPRIME. 91 is the number students most often take for a prime, so the misjudgement is the cause; B (5 × 7 × 143) carries NONPRIME.
- Kept: 1.2b q7 D (HCF 18 for 306 and 657) stays ALLPRIMES, though the agent said CALC. 18 = 2 × 3² is the HCF with the non-common prime 2 added, which is what ALLPRIMES describes.

### Block C (10 Dec 2026): blind solve 60 of 60 (first solve by a separate Claude agent); tag check 162 of 180, 14 options or tags changed
- 1.2.1b q3 C (17/24): tag FACTOR to ANY25. 24 = 2³ × 3 is factorised correctly; choosing it means accepting the 2 despite the 3.
- 1.2.1b q9 C: option "terminates only if the powers of 2 and 5 are equal" (no named mistake) replaced by "Nothing is wrong: both 2 and 5 are there, and that is enough" (BOTH). The keyed answer D was reworded to say that the conclusion happens to be right (27/150 = 9/50) while the reason is wrong, as the solver pointed out; its meaning is unchanged.
- 1.2.1b q10 D: option k = 13 (no named mistake) replaced by "No such k exists, because 360 always keeps its factor 3" (NOREDUCE: does not see that k can cancel the 3s).
- 1.2.1c q1 B (0.035): tag CALC to SUM. 20 = 2² × 5 gives 2 + 1 = 3 places, so 35 written to 3 places.
- 1.2.1c q1 D (0.7): tag CALC to ONESIDE. 7/10 changes only the denominator.
- 1.2.1c q2 D (2 places for 2³ × 5): new named mistake NUM-REAL-PLACES-DIFF (CON): takes the difference of the powers (the power of the multiplier still needed) as the number of places.
- 1.2.1c q5 D: option "n × m places" replaced by "the difference of n and m places" (DIFF). No named mistake multiplies the powers.
- 1.2.1c q8 C: option 10 (2 × 5, no named mistake) replaced by 3 (DIFF: 5 - 2).
- 1.2.1c q10 C: option k = 3 (MIN cannot give it) replaced by "No such k: the number of places can be at most 3" (MIN: min(3, k) can never be 4).
- 1.2.1c q10 D (k = 7): tag CALC to DIFF. Places = k - 3 = 4 gives k = 7.
- 1.2.2a: descriptions sharpened. BLOCK now says a wrong block length makes a digit position counted wrongly; DIV now says "counts one place off". So q7 B (4) and q11 A (1) stay BLOCK: a 7-digit block gives the 6th digit 4 for position 20 and the 1st digit 1 for position 50. The off-by-one options (q7 A, q11 B) stay DIV.
- 1.2.2b q1 D: option 9 (no named mistake) replaced by 10000 (TENS: clears the four digits shown as if the decimal ended).
- 1.2.2b q3 B: option 0.125 (a terminating decimal; no mistake of this topic calls it irrational) replaced by 1.2777... (NONREC: a recurring decimal taken as not rational).
- 1.2.2b q5 A and D: new named mistake NUM-REAL-RTOF-DENOM (CON): mixes up the rules and thinks a terminating decimal's denominator can have other primes. They were tagged NONREC and CALC, which do not lead there. The answer space is small, so both carry it.
- Kept: 1.2.2a q2 D (0.18 as the repeating block) stays TERMINATES, though the agent said BLOCK. The digits of the block are right; the option is the decimal cut off after one block, as if it ended.
- Kept: 1.2.2a q4 B ("non-terminating recurring, with block 4") stays BLOCK, though the agent said NOREDUCE. A already carries NOREDUCE; B reads 0.4 as 0.444..., a block where there is none.

### Block D (10 Dec 2026): blind solve 48 of 48 (first solve by a separate agent); tag check 122 of 144, 13 options or tags changed
- 1.3a: two descriptions widened so that they say what the options really test. ENDLESS now includes "not a real number at all" (q3 D). SQUARE (the CE code) now includes slips in taking a root, such as halving or squaring instead (q4 C: 24.5; q8 B: 16/81). Tags kept.
- 1.3a q7 D: option "x irrational and y rational" (needed two opposite beliefs at once) replaced by "Both are rational, because in y the block 45 keeps coming back" (PATTERN). It shares its conclusion with B; the answer space here has only four shapes and the fourth has no single mistake behind it.
- 1.3b q2 D (36 divides 6): tag REVERSE to COMPOSITE. It uses the theorem with 36, which is not prime.
- 1.3b q3 B (n = 6, a = 6) and D (n = 4, a = 8): tags COMPOSITE and CALC to REVERSE. Both are cases where the result holds, picked as failures, which is what REVERSE describes.
- 1.3b q5 D (p must be a perfect square): tag SQUAREP to COMPOSITE. Any wrong answer to "p must be" misses that p must be prime; SQUAREP is about p² dividing a.
- 1.3b q6 D: option "14 divides a" (no named mistake) replaced by "√7 divides a" (CALC: slip in taking a square root). Check line trimmed to match.
- 1.3b q9 A: option "only 2, because only 2 is squared in a" (no named mistake) replaced by "It cannot be decided: Theorem 1.6 only goes from a² to a" (REVERSE: reads the theorem's direction wrongly).
- 1.3b q10 D (p⁴ divides a²): tag CALC to SQUAREP. If p² divided a, p⁴ would divide a²; it follows from SQUAREP, not from a slip.
- 1.3b q11 C (her conclusion is false): tag COMPOSITE to REVERSE. It denies a true conclusion.
- 1.3c q4 D (a and b have no common factor, as the next step): tag NOCOPRIME to ORDER. It puts the assumption at the wrong place.
- 1.3c q6 D (Q, S, T; P and R not needed): tag NOCOPRIME to ORDER. It stops and concludes at the wrong line, the same reasoning as q5 A, which stays ORDER.
- 1.3c q7 D (a² = 3c²): tag ORDER to SQUARE. It is a wrong substitution.
- 1.3c: SQUARE description now includes "drops or misplaces the root sign", so q2 C (assume 2 = a/b) stays SQUARE, though the agent said ASSUME; A already carries ASSUME.
- 1.3d q2 D (5 - 1.7 = 3.3): new named mistake NUM-REAL-OPS-APPROX (CON): treats a decimal value of a root as exact. It was tagged ROOTADD.
- Kept: 1.3a q11 A ("both right") stays ROOTALL, though the agent said SQUARE: a student who thinks every root is irrational agrees with both; C and D carry SQUARE.
- Kept: 1.3b q12 C (144) stays SQUAREP, though the agent said CALC: taking 12² to divide a gives 144 as the smallest a.
- Kept: 1.3c q5 A ("2 divides a" as the contradiction) stays ORDER, though the agent said NOCOPRIME: it concludes at the wrong line; C carries NOCOPRIME.
- Kept: 1.3d q8 B (0 × √7 = √7) stays ROOTADD (a root multiplied wrongly), though the agent said ZERO; A and D carry ZERO.
- Kept: 1.3d q12 C (√8 × √2) stays ROOTADD, though the agent said IRRIRR: it catches √8 × √2 taken as √10; A already tests the product form of IRRIRR.

### Block E (10 Dec 2026): tag check 197 of 216, 9 options or tags changed (the blind solve was done when the block was written)
- 1.4a: DIVEXP description widened to "mixes up the rules for multiplying and dividing powers", so q1 C (aᵐ⁻ⁿ for a product) stays DIVEXP, though the agent said CALC.
- 1.4a q4 D: option 4¹² (needed two mistakes at once) replaced by 2⁻¹ (DIVEXP: subtracts the exponents when multiplying).
- 1.4.1b q3 C: option 7 (no named mistake) replaced by "It does not exist", with a new named mistake NUM-REAL-LOGVAL-ZEROEXP (CON): forgets that a⁰ = 1.
- 1.4.1b q5 C ("yes, it is 1, because 2⁰ = 1"): tag ONEZERO to ZEROLOG. It gives log₂ 0 a value; ONEZERO is about log 1 and log a.
- 1.4.1b: DIVIDE description widened to "divides one of N and a by the other", so q7 C (log₂₅ 5 = 25 ÷ 5) and q10 A (log₂₇ 9 = 27 ÷ 9) stay DIVIDE; the agent had found no match.
- 1.4.1c q6 C: option log₂ (x + y) (no clean named mistake) replaced by 3 (ADDARG: log₂ 3 + log₂ 5 joined as log₂ 8).
- 1.4.1c q7 D: option log 17 (3 × 4 + 5, multiplying and adding mixed) replaced by log 20 (CALC: the factor 3 left out). Check line updated.
- 1.4.1c q8 D: option "xy = aᵐ + aⁿ" (no clean match) replaced by "logₐ (xy) = mn" (MULTLOG).
- 1.4.1e q5 B (14): tag COEFIN to INVERSE. It does not see that 2 raised to log₂ 7 gives back 7; COEFIN is about m log x.
- 1.4.1e q9 A: option 8 (reached both by dropping both coefficients and by COEFIN on both terms) replaced by 24 (DROPCOEF: the ½ left out, 9 × 16 ÷ 6). Check line updated.
- 1.4.1e q10 A (x = 1 ÷ (log 3 − log 2)): tag CALC to DROPCOEF. The factor log 2 on the right is left out.
- Kept: 1.4a q5 A (−0.25) stays BASEEXP, though the agent said NEGSIGN: 0.25 × (−1) multiplies the base by the exponent; C (−4) carries NEGSIGN.
- Kept: 1.4.1a q4 C (base 1) stays DOMAIN and D (base 25) stays SWAPBASE, though the agent said BASETEN for both. Every wrong answer here misses base 10; the tags record why each particular base is chosen.
- Kept: 1.4.1b q5 B ("0, because 0 ÷ 2 = 0") stays DIVIDE, though the agent said ZEROLOG: its reason is division; D carries ZEROLOG.
- Kept: 1.4.1c q4 A (log 8 = log 3 + log 5) and q8 C (x + y = aᵐ⁺ⁿ) stay SUMLOG, though the agent said ADDARG: both split the logarithm of a sum. q11 B ("log 2 + log 3 is equal to log 5") stays ADDARG, though the agent said SUMLOG: it joins the two logarithms; A carries SUMLOG.
- Kept: 1.4.1c q7 A (log 12) stays ADDARG, though the agent said CALC: 3 + 4 + 5 = 12 (it is also 3 × 4, but D now carries the factor-left-out slip).
