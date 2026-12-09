#!/usr/bin/env python3
"""Builds a batch file from generator rows.
   python3 export_batch.py briefs/<file>.json rows.json batches/<out>.json
rows.json = the result of this query (run on the database), saved as a JSON list:
   select topic_code, status, questions from ae_curriculum.qgen_runs
    where class = .. and subject = .. and chapter_no = .. and status in ('passed','disputed') order by seq;
Topics, names and mistakes come from the briefs file; only the questions come from the rows.
Run validate_batch.py on the result. It is the final judge."""
import json, sys
briefs = json.load(open(sys.argv[1], encoding="utf-8"))
rows = {r["topic_code"]: r for r in json.load(open(sys.argv[2], encoding="utf-8"))}
out = {k: briefs[k] for k in ("class", "subject", "chapter_no", "chapter_name", "source", "block") if k in briefs}
out["written_by"] = "generator (supabase/functions/qgen), rules-checked and blind-solved; not yet read by a teacher"
out["topics"] = []
missing = []
for t in briefs["topics"]:
    r = rows.get(t["code"])
    if not r or not r.get("questions"): missing.append(t["code"]); continue
    qs = []
    for q in r["questions"]:
        item = {"d": q["d"], "b": q["b"], "q": q["q"], "hint": q["hint"]}
        if q.get("check"): item["check"] = q["check"]
        item["opts"] = [[o[0], o[1]] for o in q["opts"]]
        qs.append(item)
    out["topics"].append({"code": t["code"], "name": t["name"], "seq": t["seq"], "mistakes": t["mistakes"], "questions": qs})
json.dump(out, open(sys.argv[3], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("topics written:", len(out["topics"]), "| missing:", missing or "none")
