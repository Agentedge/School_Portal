#!/usr/bin/env python3
"""Turns a briefs file (briefs/*.json) into the SQL that puts its topics in the generator queue.
   python3 queue_sql.py briefs/<file>.json [--force] > queue.sql      then run the SQL on the database."""
import json, sys
def lit(s): return "'" + str(s).replace("'", "''") + "'"
b = json.load(open(sys.argv[1], encoding="utf-8")); force = "--force" in sys.argv
out = []
for t in b["topics"]:
    assert len(t["mistakes"]) >= 3, t["code"]
    out.append("select ae_curriculum.qgen_queue(%d::smallint, %s, %d::smallint, %s, %s, %s, %s, %d::smallint, %s::jsonb, %s::jsonb, 'gemini-3.7-flash', %s);" % (
        b["class"], lit(b["subject"]), b["chapter_no"], lit(b["chapter_name"]), lit(b.get("block", "")), lit(t["code"]), lit(t["name"]), t["seq"],
        lit(json.dumps(t["brief"], ensure_ascii=False)), lit(json.dumps(t["mistakes"], ensure_ascii=False)), "true" if force else "false"))
print("\n".join(out))
