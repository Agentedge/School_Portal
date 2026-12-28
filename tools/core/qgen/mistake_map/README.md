# Mistake map

Which mistake in an earlier topic can lead to which mistake in a later one, from Class 6 up to Class 10.
Asked for by the owner on 27 Dec 2026. Written by Claude from the textbooks. **Every link is unverified**: it says what is
likely, and only real exam results can show whether students who make the first mistake go on to make the second.

- `topic_links.tsv`: the concept map as it stood in the database on 27 Dec 2026 (2,936 links: a topic and the topic it needs).
- `links/<batch file name>.txt`: the links of one block, one per line, `#` for notes:

```
FROM-CODE -> TO-CODE | why the first leads to the second
FROM-CODE ->> TO-CODE | why            (the two topics are not joined in the concept map; look at the concept map too)
FROM-CODE -> ? <class>/<subject>/<topic> | why      (waiting: that topic's mistakes are not written yet)
```

Rules: the second mistake is in a later topic, or a later class. `->` needs a path from the first topic to the second in
`topic_links.tsv`. One clear reason per link, in plain words. No link just because two topics are near each other.

How a block is done (Classes 6, 7, 8, 9, 10 in that order): when a block's named mistakes are written, link **from** the
mistakes of earlier blocks and classes **to** this block's mistakes (put the line in this block's file), and settle every
waiting line that points at its topics. Links to Class 10 can be made at once where Class 10's mistakes already exist.

- `python3 check_map.py` checks every file (codes exist, right order, path exists, no loops, no repeats) and counts.
- `python3 check_map.py before <class> "<subject>" <topic> ...` lists the earlier mistakes on the route to these topics.
- `python3 check_map.py after <class> "<subject>" <topic> ...` lists the later topics, up to four steps on, with their mistakes.
- `python3 check_map.py waiting` lists the waiting lines and says which can now be filled in.

In the database since 28 Dec 2026, on the owner's yes: table `biz_001.mistake_links` (`sql/068_mistake_links.sql`), read by teachers and the principal on
the Mistake map page. After a change here: `python3 check_map.py`, `python3 table.py` (writes `all_links.tsv`), then load that file again as the SQL file says.
