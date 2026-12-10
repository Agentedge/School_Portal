#!/usr/bin/env python3
"""Sheets for the two checks a separate agent does on a batch (CONTRACT.md rule 15).

  python3 tag_sheet.py solve batches/<file>.json             questions and options, no key (blind solve)
  python3 tag_sheet.py tags  batches/<file>.json             question, correct answer, each wrong option and the
                                                             topic's named mistakes, but NOT which mistake each
                                                             option carries (blind tagging)
  python3 tag_sheet.py compare batches/<file>.json <answers> compare the agent's answers with the file

The agent answers one line per item:
  solve: "<topic> q<n>: <letter>"                    e.g.  8.6e q4: D
  tags:  "<topic> q<n> <letter>: <MISTAKE-CODE>"      e.g.  8.6e q4 B: GEO-SIM-PALG-RECIP   (or NONE)
compare reads both kinds from the same answers file and prints every difference.
Give the agent only the sheet, never the batch file."""
import json, re, sys

L = "ABCD"

def load(path):
    return json.load(open(path, encoding="utf-8"))

def solve_sheet(b):
    out = []
    for t in b["topics"]:
        for i, q in enumerate(t["questions"], 1):
            out.append("%s q%d [%s] %s" % (t["code"], i, q["d"], q["q"]))
            for k, o in enumerate(q["opts"]):
                out.append("   %s) %s" % (L[k], o[0]))
    return "\n".join(out)

def tags_sheet(b):
    out = []
    for t in b["topics"]:
        out.append("== Topic %s: %s" % (t["code"], t["name"]))
        out.append("Named mistakes for this topic:")
        for m in t["mistakes"]:
            out.append("   %s: %s" % (m["code"], m["text"]))
        for i, q in enumerate(t["questions"], 1):
            right = [k for k, o in enumerate(q["opts"]) if o[1] is None][0]
            out.append("%s q%d: %s" % (t["code"], i, q["q"]))
            out.append("   correct answer: %s) %s" % (L[right], q["opts"][right][0]))
            for k, o in enumerate(q["opts"]):
                if k != right:
                    out.append("   wrong option %s) %s" % (L[k], o[0]))
        out.append("")
    return "\n".join(out)

def compare(b, answers):
    key, tags = {}, {}
    for t in b["topics"]:
        for i, q in enumerate(t["questions"], 1):
            for k, o in enumerate(q["opts"]):
                if o[1] is None: key["%s q%d" % (t["code"], i)] = L[k]
                else: tags["%s q%d %s" % (t["code"], i, L[k])] = o[1]
    got_key, got_tags = {}, {}
    for line in open(answers, encoding="utf-8"):
        line = line.strip()
        m = re.match(r"^(\S+ q\d+) ([ABCD]):\s*(\S+)", line)
        if m: got_tags["%s %s" % (m.group(1), m.group(2))] = m.group(3).upper(); continue
        m = re.match(r"^(\S+ q\d+):\s*([ABCD])\b", line)
        if m: got_key[m.group(1)] = m.group(2)
    diffs = 0
    if got_key:
        miss = [k for k in key if k not in got_key]
        bad = [(k, key[k], got_key[k]) for k in key if k in got_key and got_key[k] != key[k]]
        print("blind solve: %d of %d agree, %d not answered" % (len(key) - len(miss) - len(bad), len(key), len(miss)))
        for k, a, g in bad: print("  KEY  %s: file %s, agent %s" % (k, a, g))
        for k in miss: print("  KEY  %s: not answered" % k)
        diffs += len(bad) + len(miss)
    if got_tags:
        miss = [k for k in tags if k not in got_tags]
        bad = [(k, tags[k], got_tags[k]) for k in tags if k in got_tags and got_tags[k] != tags[k]]
        print("tag check: %d of %d agree, %d not answered" % (len(tags) - len(miss) - len(bad), len(tags), len(miss)))
        for k, a, g in bad: print("  TAG  %s: file %s, agent %s" % (k, a, g))
        for k in miss: print("  TAG  %s: not answered" % k)
        diffs += len(bad) + len(miss)
    if not got_key and not got_tags: print("no answers found"); diffs = 1
    return diffs

if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in ("solve", "tags", "compare"):
        print(__doc__); sys.exit(2)
    b = load(sys.argv[2])
    if sys.argv[1] == "solve": print(solve_sheet(b))
    elif sys.argv[1] == "tags": print(tags_sheet(b))
    else: sys.exit(1 if compare(b, sys.argv[3]) else 0)
