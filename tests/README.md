# Screen checks

These run the real screens from `index.html` against a pretend database and click through them.

    cd tests && npm ci && npm test

- `chk.js` compiles the page.
- `ui_test.js` Sakha tab. `exam_test.js` exam papers and front pages (reads every QR code back).
- `marks_test.js` marks entry and results. `fam_test.js` student and parent home, change password.
- `day_test.js` teacher Today, tap-only-absentees attendance (with and without internet), timetable,
  principal Needs attention, parent message preview.
- `app_test.js` the whole page as served: which screen each role lands on, the bottom bar, the
  shortcuts from Today into the tools, sign-out.

They do not touch the live database. Database rules are tested inside each migration run.

## Sakha after-school batch

    node tests/sakha_batch_test.mjs

checks the worker's helpers. With a local Postgres it also runs the database rules and a whole
school day against a pretend Google (nothing here ever calls Google or the live database):

    export PSQL="psql -h /tmp/pgt -p 54329 -U postgres"        # any throwaway Postgres 16
    tests/sakha_batch/db_setup.sh sakha_batch_test             # stand-ins + the real Sakha tables and functions + sql/069
    $PSQL -d sakha_batch_test -v ON_ERROR_STOP=1 -f tests/sakha_batch/db_test.sql
    SAKHA_BATCH_PSQL="$PSQL -d sakha_batch_test" node tests/sakha_batch_test.mjs
