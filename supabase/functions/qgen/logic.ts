// Question generator: the parts with no network in them, so they can be tested with plain Node.
//   buildWritePrompt  - what the model is asked to write
//   checkQuestions    - the rules of tools/core/qgen/CONTRACT.md that a machine can check
//   evalCheck         - recomputes a question's `check` (plain arithmetic only)
//   buildSolvePrompt / compareSolve - the second pass: solve without the answer key, then compare
// tools/core/qgen/validate_batch.py stays the final judge when a batch file is written to the repo.

export const SHORT: Record<string, string[]> = {
  "Mathematics": ["SE", "CE", "CON", "STEP", "UNIT", "NOT"],
  "Physical Science": ["CON", "FORM", "UNIT", "CALC", "DIA", "MECH"],
  "Biological Science": ["TERM", "DIA", "LABEL", "PROC", "EX", "MECH"],
  "Social Studies": ["FACT", "CHRON", "CAUSE", "DEF", "MAP", "ANAL"],
};
export const BLOOM: Record<string, string[]> = {
  Easy: ["Remember", "Understand", "Apply"],
  Medium: ["Understand", "Apply", "Analyze"],
  Hard: ["Apply", "Analyze", "Evaluate"],
};
export const DEPTH: Record<string, number> = { Easy: 5, Medium: 4, Hard: 3 };
const NEEDS_CHECK = ["Mathematics", "Physical Science"];
const TOTAL = 12;

export type Mistake = { code: string; short: string; text: string };
export type Job = {
  class: number; subject: string; chapter_no: number; chapter_name: string;
  topic_code: string; topic_name: string; brief: Record<string, unknown>; mistakes: Mistake[];
  problems?: string[] | null; questions?: StoredQuestion[] | null;
};
export type StoredQuestion = { d: string; b: string; q: string; hint: string; check?: string; opts: [string, string | null][] };

function lines(v: unknown): string {
  if (Array.isArray(v)) return v.map((x) => "  - " + String(x)).join("\n");
  return "  " + String(v == null ? "" : v);
}

export function buildWritePrompt(job: Job): string {
  const b = job.brief || {};
  const needsCheck = NEEDS_CHECK.indexOf(job.subject) >= 0;
  const parts: string[] = [];
  parts.push(
    "You write multiple-choice practice questions for Class " + job.class + " students of the Telangana state board (SCERT Telangana textbook, English medium). " +
    "Subject: " + job.subject + ". Chapter " + job.chapter_no + ": " + job.chapter_name + ". " +
    "Topic " + job.topic_code + ": " + job.topic_name + ".");
  parts.push("WHAT THE TEXTBOOK TEACHES IN THIS TOPIC (stay inside this; do not bring in methods or terms the book does not use here):");
  for (const key of Object.keys(b)) parts.push(key.replace(/_/g, " ").toUpperCase() + ":\n" + lines(b[key]));
  parts.push("NAMED MISTAKES STUDENTS MAKE IN THIS TOPIC (the only mistake codes you may use):\n" +
    job.mistakes.map((m) => "  " + m.code + " = " + m.text).join("\n"));
  parts.push([
    "WRITE EXACTLY " + TOTAL + " QUESTIONS: 5 Easy, then 4 Medium, then 3 Hard.",
    "RULES. Every one is checked by a program; a broken rule means the whole set is thrown away.",
    "1. Each question asks the student to do or decide something in the subject. It has exactly 4 options and EXACTLY ONE is correct.",
    "2. Never write a question whose task is to name or classify a mistake code. A 'find the error' question is fine, but then the correct option is the true description of the error and has m = null.",
    "3. Each wrong option is the answer a student gets by making ONE of the named mistakes above. Put that mistake's code in m. The correct option has m = null. Work out each wrong option by actually making the mistake; do not invent arbitrary wrong numbers.",
    "4. Every named mistake must be used by at least one option somewhere in the 12 questions.",
    "5. Thinking level b must be one of: Easy -> Remember, Understand, Apply. Medium -> Understand, Apply, Analyze. Hard -> Apply, Analyze, Evaluate. Tag honestly: a plain calculation is Apply, not Analyze.",
    "6. Hard does not mean bigger numbers. A Hard question needs more than one idea, working backwards, a judgement about a method or a proof, or an unfamiliar setting.",
    "7. Variety: at most 3 of the 12 questions may have the same shape (for example 'Find the X of a and b'). Mix direct questions, word problems with Telangana names and settings, find-the-error, what-comes-next, and true-statement questions. Use different numbers from the textbook's worked examples where you can.",
    "8. Plain text only. No LaTeX, no dollar signs, no backslashes, no markdown. Write powers with Unicode superscripts (2³, 5², x²) or a caret for letters (2^n), multiplication as ×, fractions as 7/8.",
    "9. hint: one short line that points to the method without giving the answer.",
    "10. Put the correct option in a different position from question to question (A, B, C, D roughly equally).",
    needsCheck
      ? "11. check: for every question with b = Apply, Analyze or Evaluate, give ONE line of plain arithmetic that is true and proves the numbers the correct answer rests on, and where possible the numbers behind the wrong options too. Allowed: whole numbers and decimals, + - * / // % **, == != < <= > >=, and, or, not, brackets, and the functions gcd(), lcm(), abs(), min(), max(), int(). Nothing else: no letters or variables, no words, no lists. Example: \"58 == 7*8 + 2 and 2 < 7\". Remember questions may leave check out."
      : "11. Leave check out.",
    "12. Use the textbook's own words for ideas. Be exact; every number must be right. Solve each question yourself before you write the options.",
  ].join("\n"));
  if (job.problems && job.problems.length) {
    parts.push("YOUR LAST SET WAS THROWN AWAY FOR THESE REASONS. Write a fresh set that avoids them:\n" +
      job.problems.slice(0, 15).map((p) => "  - " + p).join("\n"));
  }
  parts.push('ANSWER WITH JSON ONLY, in this shape:\n{"questions":[{"d":"Easy","b":"Apply","q":"question text","hint":"...","check":"...","opts":[{"t":"option text","m":null},{"t":"...","m":"MISTAKE-CODE"},{"t":"...","m":"MISTAKE-CODE"},{"t":"...","m":"MISTAKE-CODE"}]}]}');
  return parts.join("\n\n");
}

// ---- recomputation: a small calculator for the `check` line (Python-style arithmetic) ----
type Tok = { k: "num" | "op" | "id"; v: string };
const FUNCS: Record<string, (a: number[]) => number> = {
  gcd: (a) => a.reduce((x, y) => { x = Math.abs(x); y = Math.abs(y); while (y) { const t = x % y; x = y; y = t; } return x; }, 0),
  lcm: (a) => a.reduce((x, y) => (x === 0 || y === 0) ? 0 : Math.abs(x * y) / FUNCS.gcd([x, y]), 1),
  abs: (a) => Math.abs(a[0]), min: (a) => Math.min(...a), max: (a) => Math.max(...a), int: (a) => Math.trunc(a[0]),
};
function tokenize(s: string): Tok[] {
  const out: Tok[] = []; let i = 0;
  while (i < s.length) {
    const c = s[i];
    if (/\s/.test(c)) { i++; continue; }
    const num = /^(\d+\.\d+|\d+|\.\d+)/.exec(s.slice(i));
    if (num) { out.push({ k: "num", v: num[0] }); i += num[0].length; continue; }
    const id = /^[A-Za-z_]+/.exec(s.slice(i));
    if (id) { out.push({ k: "id", v: id[0] }); i += id[0].length; continue; }
    const op = /^(\*\*|\/\/|==|!=|<=|>=|[-+*\/%<>(),])/.exec(s.slice(i));
    if (op) { out.push({ k: "op", v: op[0] }); i += op[0].length; continue; }
    throw new Error("unexpected character '" + c + "'");
  }
  return out;
}
export function evalCheck(src: string): boolean {
  const t = tokenize(String(src)); let p = 0;
  const peek = (v?: string) => p < t.length && (v === undefined || t[p].v === v) ? t[p] : null;
  const take = (v: string) => { if (!peek(v)) throw new Error("expected '" + v + "'"); p++; };
  const num = (x: unknown): number => {
    if (typeof x !== "number" || !isFinite(x)) throw new Error("not a number");
    if (Math.abs(x) > Number.MAX_SAFE_INTEGER) throw new Error("number too large to check");
    return x;
  };
  const orE = (): unknown => { let a = andE(); while (peek("or")) { p++; const b = andE(); a = Boolean(a) || Boolean(b); } return a; };
  const andE = (): unknown => { let a = notE(); while (peek("and")) { p++; const b = notE(); a = Boolean(a) && Boolean(b); } return a; };
  const notE = (): unknown => { if (peek("not")) { p++; return !notE(); } return cmp(); };
  const cmp = (): unknown => {
    let left = add(); let any = false; let ok = true;
    while (p < t.length && ["==", "!=", "<", "<=", ">", ">="].indexOf(t[p].v) >= 0) {
      const op = t[p].v; p++; const right = add(); any = true;
      const a = num(left), b = num(right);
      const r = op === "==" ? a === b : op === "!=" ? a !== b : op === "<" ? a < b : op === "<=" ? a <= b : op === ">" ? a > b : a >= b;
      ok = ok && r; left = right;
    }
    return any ? ok : left;
  };
  const add = (): unknown => { let a = mul(); while (peek("+") || peek("-")) { const op = t[p].v; p++; const b = mul(); a = op === "+" ? num(a) + num(b) : num(a) - num(b); } return a; };
  const mul = (): unknown => {
    let a = unary();
    while (peek("*") || peek("/") || peek("//") || peek("%")) {
      const op = t[p].v; p++; const b = num(unary()); const x = num(a);
      if (op !== "*" && b === 0) throw new Error("division by zero");
      a = op === "*" ? x * b : op === "/" ? x / b : op === "//" ? Math.floor(x / b) : x - b * Math.floor(x / b);
    }
    return a;
  };
  const unary = (): unknown => { if (peek("-")) { p++; return -num(unary()); } if (peek("+")) { p++; return num(unary()); } return power(); };
  const power = (): unknown => { const a = atom(); if (peek("**")) { p++; const b = num(unary()); return num(Math.pow(num(a), b)); } return a; };
  const atom = (): unknown => {
    const tk = t[p]; if (!tk) throw new Error("ends too early");
    if (tk.k === "num") { p++; return Number(tk.v); }
    if (tk.v === "(") { p++; const v = orE(); take(")"); return v; }
    if (tk.k === "id") {
      if (tk.v === "True") { p++; return true; }
      if (tk.v === "False") { p++; return false; }
      const f = FUNCS[tk.v]; if (!f) throw new Error("'" + tk.v + "' is not allowed");
      p++; take("("); const args: number[] = [];
      if (!peek(")")) { args.push(num(orE())); while (peek(",")) { p++; args.push(num(orE())); } }
      take(")"); if (!args.length) throw new Error(tk.v + "() needs a number");
      return num(f(args));
    }
    throw new Error("unexpected '" + tk.v + "'");
  };
  const v = orE();
  if (p !== t.length) throw new Error("unexpected '" + t[p].v + "'");
  return v === true;
}

// ---- the rules ----
function shapeOf(q: string): string {
  return q.toLowerCase().replace(/[0-9]+([.,][0-9]+)?/g, "#").replace(/[^a-z# ]+/g, " ").split(/\s+/).filter(Boolean).slice(0, 4).join(" ");
}
export function checkQuestions(job: Job, raw: unknown): { ok: boolean; problems: string[]; questions: StoredQuestion[] } {
  const problems: string[] = []; const out: StoredQuestion[] = [];
  const list: any[] = raw && Array.isArray((raw as any).questions) ? (raw as any).questions : [];
  if (list.length !== TOTAL) problems.push("there are " + list.length + " questions, not " + TOTAL);
  const own: Record<string, number> = {}; for (const m of job.mistakes) own[m.code] = 0;
  const count: Record<string, number> = { Easy: 0, Medium: 0, Hard: 0 };
  const pos = [0, 0, 0, 0]; const seen: Record<string, boolean> = {}; const shapes: Record<string, number> = {};
  const needsCheck = NEEDS_CHECK.indexOf(job.subject) >= 0;

  list.forEach((q, i) => {
    const tag = "Q" + (i + 1);
    const d = String(q && q.d), b = String(q && q.b);
    const text = String((q && q.q) || "").trim(), hint = String((q && q.hint) || "").trim();
    if (!BLOOM[d]) { problems.push(tag + ": difficulty '" + d + "' is not Easy, Medium or Hard"); return; }
    count[d]++;
    if (BLOOM[d].indexOf(b) < 0) problems.push(tag + ": thinking level '" + b + "' is not allowed for " + d);
    if (text.length < 15) problems.push(tag + ": question text is missing or too short");
    if (hint.length < 8) problems.push(tag + ": no hint");
    const opts: any[] = Array.isArray(q.opts) ? q.opts : [];
    if (opts.length !== 4) { problems.push(tag + ": needs exactly 4 options"); return; }
    const texts = opts.map((o) => String((o && o.t) == null ? "" : o.t).trim());
    const codes = opts.map((o) => (o && o.m != null && String(o.m).trim() !== "" && String(o.m) !== "null") ? String(o.m).trim() : null);
    const right = codes.map((c, k) => c === null ? k : -1).filter((k) => k >= 0);
    if (right.length !== 1) { problems.push(tag + ": has " + right.length + " options with m = null; exactly one option must be correct"); return; }
    pos[right[0]]++;
    const low = texts.map((x) => x.toLowerCase());
    if (low.some((x) => !x) || low.filter((x, k) => low.indexOf(x) === k).length !== 4) problems.push(tag + ": options repeat or are empty");
    for (const c of codes) {
      if (c === null) continue;
      if (!(c in own)) problems.push(tag + ": mistake code " + c + " is not one of this topic's");
      else own[c]++;
    }
    if ([text, hint].concat(texts).some((x) => /[$\\]|\*\*|`/.test(x))) problems.push(tag + ": uses LaTeX, dollar signs, backslashes or markdown; write plain text");
    if (/which (named )?(mistake|error) code|mistake code|[A-Z]{3,}-[A-Z]{3,}-[A-Z]{2,}/.test(text + " " + texts.join(" "))) problems.push(tag + ": talks about mistake codes; students never see them");
    const key = text.toLowerCase() + "|" + low[right[0]];
    if (seen[key]) problems.push(tag + ": same question and answer appears twice");
    seen[key] = true;
    const sh = shapeOf(text); shapes[sh] = (shapes[sh] || 0) + 1;
    let check: string | undefined = typeof q.check === "string" && q.check.trim() ? q.check.trim() : undefined;
    if (check) {
      try { if (!evalCheck(check)) problems.push(tag + ": its check line is FALSE: " + check); }
      catch (e) { problems.push(tag + ": its check line cannot be worked out (" + (e instanceof Error ? e.message : String(e)) + "): " + check); }
    } else if (needsCheck && ["Apply", "Analyze", "Evaluate"].indexOf(b) >= 0) {
      problems.push(tag + ": " + b + " question has no check line");
    }
    const sq: StoredQuestion = { d, b, q: text, hint, opts: texts.map((x, k) => [x, codes[k]] as [string, string | null]) };
    if (check) sq.check = check;
    out.push(sq);
  });

  for (const d of Object.keys(DEPTH)) if (count[d] !== DEPTH[d]) problems.push("there are " + count[d] + " " + d + " questions; write exactly " + DEPTH[d]);
  for (const c of Object.keys(own)) if (own[c] === 0) problems.push("mistake " + c + " is named but no option uses it");
  for (const sh of Object.keys(shapes)) if (shapes[sh] > 3) problems.push(shapes[sh] + " questions have the same shape ('" + sh + " ...'); at most 3 may");
  if (list.length === TOTAL && Math.max(...pos) > 5) problems.push("the correct answer sits in the same position in " + Math.max(...pos) + " questions; spread it across A, B, C, D");
  return { ok: problems.length === 0, problems, questions: out };
}

// ---- second pass: solve without the key ----
export function buildSolvePrompt(job: Job): string {
  const qs = job.questions || [];
  const body = qs.map((q, i) => (i + 1) + ". " + q.q + "\n" + q.opts.map((o, k) => "   " + "ABCD"[k] + ") " + o[0]).join("\n")).join("\n\n");
  return [
    "You are checking a question paper for Class " + job.class + " " + job.subject + " (Telangana state board), chapter: " + job.chapter_name + ", topic: " + job.topic_name + ".",
    "Solve each question yourself from first principles. Do not assume the paper is right.",
    "For each question answer with one of: A, B, C, D if exactly that option is correct; NONE if no option is correct; MANY if more than one option is correct or the question is unclear or has a wrong fact in it.",
    "Give one short line of working for each.",
    body,
    'ANSWER WITH JSON ONLY: {"answers":[{"n":1,"answer":"A","working":"..."}]}',
  ].join("\n\n");
}
export function compareSolve(job: Job, raw: unknown): { ok: boolean; solve: { agreed: number; total: number; disputes: { n: number; key: string; solver: string; working: string }[] } } {
  const qs = job.questions || [];
  const ans: any[] = raw && Array.isArray((raw as any).answers) ? (raw as any).answers : [];
  const byN: Record<number, any> = {}; for (const a of ans) if (a && typeof a.n === "number") byN[a.n] = a;
  const disputes: { n: number; key: string; solver: string; working: string }[] = []; let agreed = 0;
  qs.forEach((q, i) => {
    const key = "ABCD"[q.opts.findIndex((o) => o[1] === null)];
    const a = byN[i + 1]; const got = a ? String(a.answer).trim().toUpperCase() : "MISSING";
    if (got === key) agreed++;
    else disputes.push({ n: i + 1, key, solver: got, working: a ? String(a.working || "").slice(0, 300) : "" });
  });
  return { ok: disputes.length === 0 && qs.length > 0, solve: { agreed, total: qs.length, disputes } };
}

export function parseJson(text: string): unknown {
  const s = String(text).trim().replace(/^```(?:json)?\s*/i, "").replace(/```\s*$/, "");
  try { return JSON.parse(s); } catch (e) {
    const a = s.indexOf("{"), b = s.lastIndexOf("}");
    if (a >= 0 && b > a) { try { return JSON.parse(s.slice(a, b + 1)); } catch (e2) { return null; } }
    return null;
  }
}
