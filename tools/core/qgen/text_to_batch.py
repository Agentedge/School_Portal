#!/usr/bin/env python3
"""Turns a short text draft into a batch file (CONTRACT.md shape). Used for Classes 6 to 9.

  python3 text_to_batch.py draft.txt batches/<file>.json

Draft:
  class: 9 / subject: ... / chapter: <no> | <name> / block: ... / source: ...
  @ <topic code> | <seq> | <topic name, as in the database> | <pages>
  M <MISTAKE-CODE> | <short code> | <description>
  E|M|H <thinking level> | <question> | <hint> [| <check expression>]
  * <correct option>
  - <end of a mistake code> | <wrong option>
The place of the correct option is dealt out evenly and is the same on every run. It also prints how often the correct
option is the longest one, because a longest-is-right habit gives answers away (keep it under about 40%)."""
import json, random, re, sys

DIFF = {"E": "Easy", "M": "Medium", "H": "Hard"}

def parse(path):
    b = {"class": None, "subject": None, "chapter_no": None, "chapter_name": None, "source": None, "block": None,
         "written_by": "Claude; not yet read by a teacher", "topics": []}
    t = q = None
    for no, raw in enumerate(open(path, encoding="utf-8"), 1):
        line = raw.strip()
        if not line: continue
        part = [p.strip() for p in line.split(" | ")]
        m = re.match(r"^(class|subject|chapter|block|source): (.*)$", line)
        if m and t is None:
            k, v = m.groups()
            if k == "class": b["class"] = int(v)
            elif k == "chapter": b["chapter_no"], b["chapter_name"] = int(v.split(" | ")[0]), v.split(" | ")[1]
            else: b[k] = v
        elif line.startswith("@ "):
            t = {"code": part[0][2:], "seq": int(part[1]), "facts_from": part[3], "name": part[2], "mistakes": [], "questions": []}
            b["topics"].append(t)
        elif re.match(r"^M [A-Z]+-", line):
            t["mistakes"].append({"code": part[0][2:], "short": part[1], "text": " | ".join(part[2:])})
        elif re.match(r"^[EMH] [A-Z][a-z]+ \| ", line):
            if len(part) < 3: sys.exit("line %d: question needs a hint" % no)
            q = {"d": DIFF[line[0]], "b": part[0][2:], "q": part[1], "hint": part[2]}
            if len(part) > 3: q["check"] = " | ".join(part[3:])
            q["opts"] = []; t["questions"].append(q)
        elif line.startswith("* "): q["opts"].append([line[2:].strip(), None])
        elif line.startswith("- "):
            tail, text = line[2:].split(" | ", 1)
            hit = [m["code"] for m in t["mistakes"] if m["code"] == tail or m["code"].endswith("-" + tail)]
            if len(hit) != 1: sys.exit("line %d: %r fits %d mistakes of topic %s" % (no, tail, len(hit), t["code"]))
            q["opts"].append([text.strip(), hit[0]])
        else: sys.exit("line %d not understood: %s" % (no, line[:80]))
    return b

def deal(b):
    n, longest = 0, 0
    rnd = random.Random("%s-%s-%s-%s" % (b["class"], b["subject"], b["chapter_no"], b["block"]))
    qs = [q for t in b["topics"] for q in t["questions"]]
    places = [i % 4 for i in range(len(qs))]; rnd.shuffle(places)
    for q, p in zip(qs, places):
        right = [o for o in q["opts"] if o[1] is None]; wrong = [o for o in q["opts"] if o[1] is not None]
        nums = all(re.match(r"^-?[\d.,]+", o[0]) for o in q["opts"])
        if not nums: rnd.shuffle(wrong)
        q["opts"] = wrong[:p] + right + wrong[p:]
        n += 1
        if right and wrong and len(right[0][0]) > max(len(o[0]) for o in wrong): longest += 1
    print("%d questions; correct option is the longest in %d (%d%%)" % (n, longest, 100 * longest // max(n, 1)))

if __name__ == "__main__":
    if len(sys.argv) != 3: print(__doc__); sys.exit(2)
    b = parse(sys.argv[1]); deal(b)
    json.dump(b, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
