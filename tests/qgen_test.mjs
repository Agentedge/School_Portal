// Checks the question generator's rule checker (supabase/functions/qgen/logic.ts) without any network.
//   node tests/qgen_test.mjs
import { readFileSync } from "node:fs";
import { checkQuestions, evalCheck, buildWritePrompt, buildSolvePrompt, compareSolve, parseJson } from "../supabase/functions/qgen/logic.ts";
let pass = 0, fail = 0;
const ok = (name, cond, extra) => { if (cond) pass++; else { fail++; console.log("FAIL", name, extra === undefined ? "" : JSON.stringify(extra).slice(0, 400)); } };

// 1. the calculator agrees with Python on the things it supports
const T = [["58 == 7*8 + 2 and 2 < 7", true], ["gcd(72, 108) == 36 and lcm(72,108) == 216", true], ["lcm(12, 15, 21) == 420", true],
  ["7 // 2 == 3 and -7 // 2 == -4 and -7 % 3 == 2", true], ["2**10 == 1024 and -2**2 == -4", true], ["3/8 == 0.375", true],
  ["1 < 2 < 3 and not 3 < 2", true], ["1 < 3 < 2", false], ["7*8 == 54", false], ["int(7/2) == 3 and abs(-4) == 4 and max(1,5,2) == 5", true],
  ["2**-1 == 0.5", true], ["(2 + 3) * 4 == 20 or 1 == 2", true]];
for (const [s, want] of T) { let got; try { got = evalCheck(s); } catch (e) { got = "ERR " + e.message; } ok("calc " + s, got === want, got); }
for (const s of ["__import__('os')", "x == 1", "[1,2] == [1,2]", "1 ==", "open(1)", "9**99 == 1", "1/0 == 1"]) {
  let threw = false; try { evalCheck(s); } catch (e) { threw = true; } ok("calc refuses " + s, threw);
}

// 2. the hand-written batches pass the structural rules (their checks use more Python than the calculator allows, so drop those)
const dir = new URL("../tools/core/qgen/batches/", import.meta.url);
let sample = null;
for (const f of ["class10_mathematics_ch01_blockA.json", "class10_mathematics_ch01_blockB.json"]) {
  const b = JSON.parse(readFileSync(new URL(f, dir), "utf8"));
  for (const t of b.topics) {
    const job = { class: b.class, subject: b.subject, chapter_no: b.chapter_no, chapter_name: b.chapter_name, topic_code: t.code, topic_name: t.name, brief: { core_idea: "x" }, mistakes: t.mistakes };
    const raw = { questions: t.questions.map((q) => { const o = { d: q.d, b: q.b, q: q.q, hint: q.hint, opts: q.opts.map((x) => ({ t: x[0], m: x[1] })) }; try { if (q.check && evalCheck(q.check)) o.check = q.check; } catch (e) {} if (!o.check) o.check = "1 == 1"; return o; }) };
    const r = checkQuestions(job, raw);
    const real = r.problems.filter((p) => !/same shape|same position/.test(p));
    ok("hand-written " + t.code, real.length === 0, real);
    if (!sample) sample = { job, raw };
  }
}

// 3. planted faults are caught
const clone = () => JSON.parse(JSON.stringify(sample.raw));
const caught = (name, mutate, re) => { const raw = clone(); mutate(raw.questions); const r = checkQuestions(sample.job, raw); ok("catches " + name, !r.ok && r.problems.some((p) => re.test(p)), r.problems); };
caught("no correct option", (q) => { q[0].opts.forEach((o) => { o.m = o.m || sample.job.mistakes[0].code; }); }, /exactly one option/);
caught("three correct options", (q) => { q[1].opts[0].m = null; q[1].opts[1].m = null; q[1].opts[2].m = null; }, /exactly one option/);
caught("five options", (q) => { q[2].opts.push({ t: "extra", m: sample.job.mistakes[0].code }); }, /exactly 4 options/);
caught("unknown mistake code", (q) => { const o = q[3].opts.find((x) => x.m); o.m = "NUM-MADE-UP"; }, /not one of this topic/);
caught("repeated option", (q) => { q[4].opts[0].t = q[4].opts[1].t; }, /repeat/);
caught("wrong thinking level", (q) => { q[0].b = "Evaluate"; }, /not allowed for Easy/);
caught("wrong split", (q) => { q[11].d = "Easy"; q[11].b = "Apply"; }, /exactly/);
caught("eleven questions", (q) => { q.pop(); }, /not 12/);
caught("dollar signs", (q) => { q[5].q = "Find $x^2$ when x is 3 exactly."; }, /LaTeX/);
caught("false check", (q) => { q[6].b = "Apply"; q[6].check = "2 + 2 == 5"; }, /FALSE/);
caught("missing check", (q) => { q[7].b = "Apply"; delete q[7].check; }, /no check line/);
caught("mistake-code question", (q) => { q[8].q = "Which mistake code describes this error in the steps?"; }, /mistake codes/);
caught("no hint", (q) => { q[9].hint = ""; }, /no hint/);
caught("same shape", (q) => { q.forEach((x, i) => { if (i < 5) x.q = "Find the HCF of " + (i + 11) + " and " + (i + 40) + " now."; }); }, /same shape/);
caught("same position", (q) => { q.forEach((x) => { const i = x.opts.findIndex((o) => o.m === null); const [c] = x.opts.splice(i, 1); x.opts.unshift(c); }); }, /same position/);

// 4. prompts and the blind-solve comparison
const wp = buildWritePrompt({ ...sample.job, problems: ["Q3: needs exactly 4 options"] });
ok("write prompt names every mistake", sample.job.mistakes.every((m) => wp.includes(m.code)));
ok("write prompt carries last problems", wp.includes("Q3: needs exactly 4 options"));
const stored = checkQuestions(sample.job, sample.raw).questions;
const sjob = { ...sample.job, questions: stored };
const sp = buildSolvePrompt(sjob);
ok("solve prompt hides the key", !sample.job.mistakes.some((m) => sp.includes(m.code)) && !/null/.test(sp));
const keyOf = (q) => "ABCD"[q.opts.findIndex((o) => o[1] === null)];
const good = { answers: stored.map((q, i) => ({ n: i + 1, answer: keyOf(q), working: "w" })) };
ok("solve agrees", compareSolve(sjob, good).ok);
const bad = JSON.parse(JSON.stringify(good)); bad.answers[2].answer = "NONE"; bad.answers.pop();
const cmp = compareSolve(sjob, bad);
ok("solve disputes", !cmp.ok && cmp.solve.disputes.length === 2 && cmp.solve.disputes[0].n === 3 && cmp.solve.disputes[1].solver === "MISSING", cmp.solve);
ok("parseJson strips fences", parseJson("```json\n{\"a\":1}\n```").a === 1 && parseJson("nope") === null);

console.log(pass + " passed, " + fail + " failed");
process.exit(fail ? 1 : 0);
