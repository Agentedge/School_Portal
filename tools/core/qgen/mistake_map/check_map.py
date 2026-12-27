#!/usr/bin/env python3
"""Checks and helps write the mistake map. See README.md in this folder."""
import collections, csv, glob, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SUBJECT = {"M": "Mathematics", "S": "General Science", "B": "Biological Science", "P": "Physical Science", "O": "Social Studies"}

def load():
    where, text = {}, {}
    for f in sorted(glob.glob(os.path.join(HERE, "..", "batches", "*.json"))):
        b = json.load(open(f, encoding="utf-8"))
        for t in b["topics"]:
            for m in t["mistakes"]:
                where.setdefault(m["code"], []).append((b["class"], b["subject"], t["code"])); text[m["code"]] = m["text"]
    needs, topics = collections.defaultdict(set), set()
    for r in csv.reader(open(os.path.join(HERE, "topic_links.tsv"), encoding="utf-8"), delimiter="\t"):
        if r[0] == "class": continue
        a, b = (int(r[0]), r[1], r[2]), (int(r[3]), r[4], r[5]); needs[a].add(b); topics |= {a, b}
    return where, text, needs, topics

def before(needs, topic):
    """Every topic this one rests on, with the number of steps back."""
    seen, line = {topic: 0}, [topic]
    for x in line:
        for y in needs.get(x, ()):
            if y not in seen: seen[y] = seen[x] + 1; line.append(y)
    del seen[topic]; return seen

def read(where):
    rows, errs = [], []
    for f in sorted(glob.glob(os.path.join(HERE, "links", "*.txt"))):
        for no, line in enumerate(open(f, encoding="utf-8"), 1):
            line = line.strip()
            if not line or line[0] == "#": continue
            m = re.match(r"^([A-Z0-9-]+) (->>?) (?:\? (\d+)/([A-Z])/(\S+)|([A-Z0-9-]+)) \| (.{15,})$", line)
            at = "%s:%d" % (os.path.basename(f), no)
            if not m: errs.append("%s not understood: %s" % (at, line[:90])); continue
            wait = (int(m[3]), SUBJECT.get(m[4]), m[5]) if m[3] else None
            for c in (m[1], m[6]):
                if c and len(where.get(c, [])) != 1: errs.append("%s: code %s is in %d topics" % (at, c, len(where.get(c, []))))
            rows.append((at, m[1], m[2], m[6], wait, m[7]))
    return rows, errs

def main(a):
    where, text, needs, topics = load()
    if a and a[0] == "before":
        c, s = int(a[1]), a[2]; have = collections.defaultdict(list)
        for code, w in where.items():
            for x in w: have[x].append(code)
        for t in a[3:]:
            print("== %s needs" % t)
            for x, n in sorted(before(needs, (c, s, t)).items(), key=lambda i: i[1]):
                for code in have.get(x, []): print("  %d back, class %d %s %s  %s: %s" % (n, x[0], x[1], x[2], code, text[code][:200]))
        return 0
    if a and a[0] == "after":
        c, s = int(a[1]), a[2]; have = collections.defaultdict(list)
        for code, w in where.items():
            for x in w: have[x].append(code)
        for t in a[3:]:
            print("== %s leads to" % t)
            later = sorted((before(needs, x)[(c, s, t)], x) for x in topics if (c, s, t) in before(needs, x))
            for n, x in later:
                if n > 4: continue
                if x not in have: print("  %d on, class %d %s %s  (no mistakes written yet)" % (n, x[0], x[1], x[2]))
                for code in have.get(x, []): print("  %d on, class %d %s %s  %s: %s" % (n, x[0], x[1], x[2], code, text[code][:200]))
        return 0
    rows, errs = read(where)
    if a and a[0] == "waiting":
        done = {x for w in where.values() for x in w}
        for at, frm, _, _, w, why in rows:
            if w: print("%s  %s -> %d %s %s  %s  | %s" % ("READY  " if w in done else "waiting", frm, w[0], w[1], w[2], at, why))
        return 0
    seen, nxt, n = set(), collections.defaultdict(set), collections.Counter()
    for at, frm, kind, to, w, why in rows:
        if len(where.get(frm, [])) != 1 or (to and len(where.get(to, [])) != 1): continue
        a_, b_ = where[frm][0], w or where[to][0]
        if w and w not in topics: errs.append("%s: no topic %s" % (at, w)); continue
        if (frm, to or w) in seen: errs.append("%s: repeated" % at)
        seen.add((frm, to or w))
        path = a_ in before(needs, b_)
        if kind == "->" and not path: errs.append("%s: no path in the concept map from %s to %s; use ->> or leave it out" % (at, a_, b_))
        if kind == "->>" and path: errs.append("%s: there is a path; use ->" % at)
        if b_[0] < a_[0] or a_ == b_ or a_ in topics and b_ in before(needs, a_): errs.append("%s: the second mistake is not later than the first" % at)
        if to: nxt[frm].add(to)
        n["waiting" if w else "on the concept map" if path else "beside the concept map"] += 1
        if not w: n["class %d to class %d" % (a_[0], b_[0])] += 1
    state = {}
    def walk(x):
        state[x] = 1
        for y in nxt.get(x, ()):
            if state.get(y) == 1: errs.append("loop through %s and %s" % (x, y))
            elif y not in state: walk(y)
        state[x] = 2
    for x in list(nxt):
        if x not in state: walk(x)
    print(json.dumps(n))
    for e in errs: print("ERROR", e)
    print("PASS" if not errs else "FAIL: %d problem(s)" % len(errs))
    return 1 if errs else 0

if __name__ == "__main__": sys.exit(main(sys.argv[1:]))
