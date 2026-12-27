#!/usr/bin/env python3
"""Checks a question batch against CONTRACT.md. Structure and tagging only, plus the recomputation
checks. It does not judge whether a question is good; a person does that."""
import json, re, sys
from math import gcd, lcm, sqrt, log, log10, log2, isclose

SHORT = {"Mathematics": {"SE", "CE", "CON", "STEP", "UNIT", "NOT"},
         "Physical Science": {"CON", "FORM", "UNIT", "CALC", "DIA", "MECH"},
         "Biological Science": {"TERM", "DIA", "LABEL", "PROC", "EX", "MECH"},
         "General Science": {"TERM", "DIA", "LABEL", "PROC", "EX", "MECH", "UNIT", "CALC"},
         "Social Studies": {"FACT", "CHRON", "CAUSE", "DEF", "MAP", "ANAL"},
         "English": {"GRAM", "VOCAB", "SPELL", "STRUCT", "CONT", "L1"},
         "Telugu": {"GRAM", "SCRIPT", "VOCAB", "SPELL", "STRUCT", "REG"},
         "Hindi": {"GRAM", "SCRIPT", "VOCAB", "SPELL", "STRUCT", "REG"}}
BLOOM = {"Easy": {"Remember", "Understand", "Apply"}, "Medium": {"Understand", "Apply", "Analyze"},
         "Hard": {"Apply", "Analyze", "Evaluate"}}
DEPTH = {"Easy": 5, "Medium": 4, "Hard": 3}
NEEDS_CHECK = {"Mathematics", "Physical Science"}
SAFE = {"__builtins__": {}, "gcd": gcd, "lcm": lcm, "sqrt": sqrt, "log": log, "log10": log10, "log2": log2,
        "isclose": isclose, "divmod": divmod, "range": range, "all": all, "any": any, "sum": sum, "set": set,
        "len": len, "min": min, "max": max, "abs": abs, "round": round, "pow": pow, "int": int, "float": float}

def validate(batch):
    errs, warns, pos, seen_codes, n = [], [], [0, 0, 0, 0], {}, 0
    subject = batch.get("subject")
    if subject not in SHORT: errs.append("unknown subject %r" % subject)
    for k in ("class", "chapter_no", "chapter_name", "source"):
        if not batch.get(k): errs.append("batch is missing %s" % k)
    topics = batch.get("topics") or []
    if not topics: errs.append("no topics")
    if len({t.get("code") for t in topics}) != len(topics): errs.append("topic codes repeat")
    for t in topics:
        tc = t.get("code", "?")
        if not re.match(r"^\d+(\.\d+){1,2}[a-z]?$", str(tc)): errs.append("%s: topic code is not section + letter" % tc)
        if not str(t.get("name", "")).strip(): errs.append("%s: no name" % tc)
        if not isinstance(t.get("seq"), int): errs.append("%s: no seq" % tc)
        own = {}
        for m in t.get("mistakes") or []:
            c = m.get("code", "")
            if not re.match(r"^[A-Z]+(-[A-Z0-9]+){2,}$", c): errs.append("%s: bad mistake code %r" % (tc, c))
            if c in seen_codes: errs.append("%s: mistake code %s already used in %s" % (tc, c, seen_codes[c]))
            seen_codes[c] = tc; own[c] = 0
            if m.get("short") not in SHORT.get(subject, set()): errs.append("%s: %s short code %r is not a %s code" % (tc, c, m.get("short"), subject))
            if len(str(m.get("text", "")).strip()) < 12: errs.append("%s: %s has no real description" % (tc, c))
        if len(own) < 3: errs.append("%s: fewer than 3 named mistakes" % tc)
        count, uniq = {"Easy": 0, "Medium": 0, "Hard": 0}, set()
        for i, q in enumerate(t.get("questions") or [], 1):
            n += 1; tag = "%s q%d" % (tc, i); d, b = q.get("d"), q.get("b")
            if d not in BLOOM: errs.append("%s: difficulty %r" % (tag, d)); continue
            count[d] += 1
            if b not in BLOOM[d]: errs.append("%s: thinking level %r is not allowed for %s" % (tag, b, d))
            if len(str(q.get("q", "")).strip()) < 15: errs.append("%s: question text too short" % tag)
            if len(str(q.get("hint", "")).strip()) < 8: errs.append("%s: no hint" % tag)
            opts = q.get("opts") or []
            if len(opts) != 4: errs.append("%s: needs exactly 4 options" % tag); continue
            right = [k for k, o in enumerate(opts) if o[1] is None]
            if len(right) != 1: errs.append("%s: needs exactly one correct option" % tag); continue
            pos[right[0]] += 1
            texts = [str(o[0]).strip().lower() for o in opts]
            if len(set(texts)) != 4 or not all(texts): errs.append("%s: options repeat or are empty" % tag)
            for o in opts:
                if o[1] is not None:
                    if o[1] not in own: errs.append("%s: option mistake %s is not one of this topic's" % (tag, o[1]))
                    else: own[o[1]] += 1
            key = (str(q.get("q")).strip().lower(), texts[right[0]])
            if key in uniq: errs.append("%s: same question and answer appears twice" % tag)
            uniq.add(key)
            if "check" in q:
                try:
                    if eval(q["check"], dict(SAFE), {}) is not True: errs.append("%s: recomputation check is FALSE: %s" % (tag, q["check"]))
                except Exception as e: errs.append("%s: recomputation check failed to run: %s" % (tag, e))
            elif subject in NEEDS_CHECK and b in ("Apply", "Analyze", "Evaluate"):
                errs.append("%s: %s question has no recomputation check" % (tag, b))
        for d, need in DEPTH.items():
            if count[d] < need and not (d == "Hard" and count[d] == 0 and t.get("no_hard_reason")):
                errs.append("%s: %d %s questions, needs %d" % (tc, count[d], d, need))
        for c, used in own.items():
            if used == 0: errs.append("%s: mistake %s is named but no option tests it" % (tc, c))
    if n >= 20:
        for k, c in enumerate(pos):
            if not 0.15 <= c / n <= 0.35: warns.append("correct answer is option %s in %d of %d questions" % ("ABCD"[k], c, n))
    return errs, warns, {"topics": len(topics), "questions": n, "mistakes": len(seen_codes), "correct_position": dict(zip("ABCD", pos))}

if __name__ == "__main__":
    errs, warns, stats = validate(json.load(open(sys.argv[1], encoding="utf-8")))
    print(json.dumps(stats))
    for w in warns: print("WARN ", w)
    for e in errs: print("ERROR", e)
    print("PASS" if not errs else "FAIL: %d problem(s)" % len(errs))
    sys.exit(1 if errs else 0)
