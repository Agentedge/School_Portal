#!/usr/bin/env python3
"""Makes the review sheet for a batch: every question, the keyed answer, and the mistake behind each wrong option."""
import json, sys, html
b = json.load(open(sys.argv[1], encoding="utf-8")); e = html.escape; out = []
out.append("<!doctype html><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width, initial-scale=1'>"
  "<title>Review sheet</title><style>body{font-family:system-ui,sans-serif;margin:0;padding:14px;background:#f8fafc;color:#1e293b;line-height:1.45}"
  "h1{font-size:19px;margin:0 0 4px}h2{font-size:16px;margin:22px 0 6px;padding-top:12px;border-top:2px solid #1a1a2e}.s{font-size:12px;color:#64748b}"
  ".q{background:#fff;border-radius:12px;padding:12px;margin:10px 0;box-shadow:0 1px 6px rgba(0,0,0,.07)}.t{font-size:11px;font-weight:700;color:#64748b;text-transform:uppercase;letter-spacing:.4px}"
  ".x{font-weight:700;margin:6px 0 8px}.o{font-size:14px;padding:7px 9px;border-radius:8px;margin:4px 0;background:#f1f5f9}.ok{background:#e6f6ec;border:1.5px solid #38a169;font-weight:700}"
  ".m{display:block;font-size:11.5px;color:#9b2c2c;margin-top:2px;font-weight:400}.h{font-size:12px;color:#475569;margin-top:8px}.b{font-size:12px;background:#fffbeb;border-radius:8px;padding:8px 10px;margin:6px 0}</style></head><body>")
n = sum(len(t["questions"]) for t in b["topics"])
out.append("<h1>Class %s %s, Chapter %s: %s</h1><div class='s'>%s<br>%d questions, all DRAFT and not yet checked by a teacher. Block: %s</div>" %
  (b["class"], e(b["subject"]), b["chapter_no"], e(b["chapter_name"]), e(b["source"]), n, e(b.get("block", "whole chapter"))))
out.append("<div class='b'>How to review: for each question check (1) the green answer is right, (2) no other option is also right, (3) each red line is a mistake a real student makes. Note the question number of anything wrong.</div>")
k = 0
for t in b["topics"]:
    names = {m["code"]: m for m in t["mistakes"]}
    out.append("<h2>Topic %s: %s</h2>" % (e(t["code"]), e(t["name"])))
    out.append("<div class='b'><b>Named mistakes for this topic</b><br>" + "<br>".join("%s [%s]: %s" % (e(m["code"]), e(m["short"]), e(m["text"])) for m in t["mistakes"]) + "</div>")
    for q in t["questions"]:
        k += 1
        out.append("<div class='q'><div class='t'>Q%d · %s · %s</div><div class='x'>%s</div>" % (k, e(q["d"]), e(q["b"]), e(q["q"])))
        for i, o in enumerate(q["opts"]):
            if o[1] is None: out.append("<div class='o ok'>%s. %s &nbsp;✓ correct</div>" % ("ABCD"[i], e(o[0])))
            else: out.append("<div class='o'>%s. %s<span class='m'>%s [%s]: %s</span></div>" % ("ABCD"[i], e(o[0]), e(o[1]), e(names[o[1]]["short"]), e(names[o[1]]["text"])))
        out.append("<div class='h'>Hint: %s</div></div>" % e(q["hint"]))
out.append("</body></html>")
open(sys.argv[2], "w", encoding="utf-8").write("".join(out)); print("wrote", sys.argv[2], k, "questions")
