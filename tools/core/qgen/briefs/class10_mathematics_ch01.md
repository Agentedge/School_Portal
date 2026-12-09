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
| E | 1.4a | Laws of exponents (revision) | to do |
| E | 1.4.1a | Logarithm and exponential forms: a^x = N and log_a N = x | to do |
| E | 1.4.1b | Evaluating logarithms; log 1, log_a a; why log of 0 does not exist | to do |
| E | 1.4.1c | Product rule: log xy = log x + log y | to do |
| E | 1.4.1d | Quotient rule: log (x/y) = log x - log y | to do |
| E | 1.4.1e | Power rule: log x^m = m log x; expanding and combining logs | to do |

At 5 Easy + 4 Medium + 3 Hard, this chapter is about 276 questions.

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
- Named mistakes: STOPEARLY, QUOT, SMALLER, WRONGDIV, CALC.

### 1.1c Forms of positive integers
- Core idea: dividing by b sorts every positive integer into exactly b forms: bq, bq + 1, ..., bq + (b - 1).
- Must know: which forms are odd or even; a proof must cover every form; squares are 3m or 3m + 1; cubes are 9m, 9m + 1 or 9m + 8.
- Easy tests: the forms for b = 2 and b = 3, odd and even forms, placing a number in a form.
- Medium tests: remainder of a square, forms of squares, odd integers as 6q + 1, 6q + 3, 6q + 5.
- Hard tests: forms of cubes, exactly one of n, n + 2, n + 4 divisible by 3, judging an incomplete proof.
- Named mistakes: REMRANGE, ODDEVEN, ONECASE, SAMEREM, QDEP, SQEXP, CALC.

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
- Named mistakes: GREATEST, ALLPRIMES, NOPOWER, NOCOMMON, CALC.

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
- Named mistakes: NEEDFIVE, TRYFEW, SUMPRIME, ODDPRIME, CALC.

## Block C briefs

Kept as data in `class10_mathematics_ch01_blockC.json` (the generator reads briefs as JSON). Textbook facts used:
Theorems 1.3 to 1.5, Examples 5 and 6, the Do This items on pp. 11-12 and Exercise 1.3 (pp. 10-14).
Two things for a teacher to confirm from the printed book: (1) the rule "decimal places = the larger of the powers
of 2 and 5" is used in topic 1.2.1c as a consequence of the book's method; one generated hint calls it "the theorem
from the textbook"; (2) Exercise 1.3 item 4 was garbled in the online copy and is taken as 43.123456789,
0.120120012000120000... and 43.123456789 recurring.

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
- Named mistakes: IRRIRR, RATKILL, ZERO, ROOTADD, ISOLATE.
