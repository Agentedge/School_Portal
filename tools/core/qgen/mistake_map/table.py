#!/usr/bin/env python3
"""Writes all_links.tsv, the one file the database loads the mistake map from: from code, to code, on the concept map (1 or 0), why.
Run it after check_map.py prints PASS. Lines still waiting for a later topic's mistakes are left out."""
import os, check_map as c
where, text, needs, topics = c.load(); rows, errs = c.read(where)
assert not errs, errs[:5]
out = sorted("%s\t%s\t%d\t%s" % (r[1], r[3], r[2] == "->", r[5]) for r in rows if r[3])
assert len(out) == len(set(tuple(x.split("\t")[:2]) for x in out)) and all(x.count("\t") == 3 for x in out)
open(os.path.join(c.HERE, "all_links.tsv"), "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n"); print(len(out), "links")
