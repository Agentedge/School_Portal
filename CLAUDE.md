# AgentEdge — St. Stephen's School Portal (Pathshala)

## Project Context
This is the Pathshala portal repo for St. Stephen's School (`biz_001`). Single-file React 18 + Babel CDN app in `index.html` (4,108 lines as of 2026-05-29). No build step, no `npm install` — everything runs from CDN. Deployed via Vercel, auto-deploys from GitHub `main` pushes. Migrated from Netlify in early days. Repo: `github.com/Agentedge/School_Portal`.

Owner: Bhargav Avadhanula (AgentEdge founder, M&A IT Consultant at Deloitte USI, Hyderabad).
Methodology: SAP ACTIVATE adapted (phases, waves, cutover, hypercare).
**Go-live target: June 8, 2026** (revised from June 1).
Pilot customer: St. Stephen's School, Sangareddy, Telangana (KG-10, ~600 students). Owner Stephen; mother is principal. Project codename: "Project Genesis."

This repo is one of two products in the school vertical. The other is **AgentEdge Unified** — the school owner's intelligence dashboard with 8 agents, in a separate repo (`Agentedge/AgentEdge_Unified`). Both products share the same Supabase project and `biz_001` schema. RLS enforces who sees what across both.

## Strategic Anchor
AgentEdge is the autonomous business operating system for Indian SMEs, distributed via CA firms (white-label, revenue share). Not a tool company — an operating layer. Moat: Indian compliance depth (GST/TDS/Tally) + CA channel + business graph. Geography: Hyderabad first, then pan-India.

Two-product architecture for the school vertical:
- **Pathshala** (this repo) — student/parent/teacher app. Data entry + consumption.
- **AgentEdge Unified** (separate repo) — intelligence/agent layer for the school owner. Reads operational data; writes `agent_signals` and `interventions`.

Pipeline: St. Stephen's School (biz_001), Satya Caterers (biz_002, parked), Bhargavi Developers (biz_003), Sri Lakshmi Printing Press (biz_004).

GTM constraint: Telugu AI tutor content tied to SCERT syllabus. School product is limited to Telangana state board for now. CBSE/ICSE need additional content builds.

## Current State Snapshot — 2026-05-29

### Shipped (Stages 1–6 all DONE)
- **Stage 1**: Supabase client (`db`) initialised via `AGENTEDGE_CONFIG` (jsDelivr UMD; default schema = `biz_001`).
- **Stage 2**: LoginScreen wired to `db.auth.signInWithPassword`; role from `db.rpc('get_user_role')`; teacher class/section scoping via `teacher_assignments`.
- **Stage 3**: Session restore via `db.auth.getSession()` + `onAuthStateChange` subscription (with deadlock fix applied — see Technical Rules).
- **Stage 4**: AttendanceTab live-wired to `biz_001.attendance`. Period-level grid (P1–P7 weekday / P1–P4 Saturday). Teacher write; Principal read-only. Merged via PR #1.
- **Stage 5**: MarksTab live-wired to `biz_001.marks`. Three-branch UX (fresh / silent-load / make-up). Merged via PR #2 (commit `b883c74`).
- **Stage 6**: HomeworkTab live-wired to `biz_001.homework` + `biz_001.homework_submissions`. View, grade, and create. M024 auto-cascade trigger validated end-to-end via UI insert. Merged via PR #3 (commit `c2b81ad`). **Production verification still PENDING at time of writing.**

- **Stage 7 (2026-12-02)**: Syllabus is database-driven. The hardcoded Class 9 `SYLLABUS` object (which was not the SCERT Telangana syllabus) and the sample quiz questions are removed. Study tab reads `db.rpc('get_syllabus')` for the student's class. New teacher **Syllabus** tab raises change requests (`submit_syllabus_change`); the principal approves in AgentEdge Unified. Teacher sign-in no longer uses `.single()` on `teacher_assignments`: a teacher with several class-sections gets a class picker in the Admin panel. `AdminPanel` receives the real `role` instead of inferring it from `assignment`.

- **Stage 8 (2026-12-02, merged to main with Stage 9)**: Sakha inside Pathshala. Teacher **Sakha** tab records a period, uploads it and confirms the topics covered; the principal keeps the consent register and can open every recording. Recording needs the Android app in `mobile/` (Capacitor shell + native `SakhaRecorder` plugin: foreground service, 16 kHz mono AAC/ADTS in one-minute files). In a browser the tab offers a single-file test upload instead. Processing is the Supabase Edge Function `sakha-process` (source in `supabase/functions/sakha-process/`): audio + the class topic list go to Gemini, which returns a transcript and proposed topics; the teacher's yes/no is the record. Needs the Edge Function secret `GEMINI_API_KEY`. First run on a real phone on 2026-12-02: a 15-second recording was transcribed and matched to the right topic; locked-screen and long recordings are still untested. Before Start the tab shows what to teach (next topics, revise list, AI talking points from the Edge Function `sakha-brief`) and saves the ticked topics as the plan; the review shows planned versus covered. Test builds are signed with the committed test-only key `mobile/android/app/sakha-test.keystore`.

- **Stage 9 (2026-12-02, merged to main together with Stage 8)**: Answer-sheet method, steps 1 and 2 of 5. Teacher **Exams** tab: set up a paper (each question, its marks, the topic it tests), lock it, then print one **front page** per student. Decided 2026-12-02: students answer on the school's own ruled paper, in any order, writing the question number themselves; we do not print answer space. The front page has four corner marks, a QR code (`AE2:<paper_no>:<student entity id>:<page>:<pages>`) and a marks table: one row per question with a marks box and one circle per error code (six subject codes + INC, NIL, OTH from `ae_curriculum.error_codes`), then a Total row. 20 questions fit on one page. Only this page is scanned later. Sheet geometry is the constant `EXAM_SHEET` in `index.html` = layout version AE2; any change to it must bump the QR prefix. `exam_paper_questions.answer_lines` is left over from the first design (AE1) and is unused. Printing works from a desktop browser only (not inside the Android app). Tested: database access rules, simulated screens, a 25-page PDF rendered in Chrome with QR codes read back. NOT tested: a real printer, a real phone photo. NOT built: reading scanned front pages, per-question results, exam mistakes into Sakha's revise list.

- **Stage 10 (2026-12-09)**: Student and parent **home screens read real records** through `family_overview()` (own record for a student, every linked child for a parent): attendance summary by period, marks grouped by exam, homework with status. The sample student/parent (`PARENTS`, `ATT_TREND`) is removed. **AI Tutor** now goes through the Edge Function `tutor` (Gemini, same `GEMINI_API_KEY`); the old code called a model API from the browser with no key and always failed. The tutor is sent the class, open subject/chapter and chat text only, never the student's name or id. **Change password** (🔑 in the top bar) for every role via `db.auth.updateUser`. A role without a Pathshala screen (e.g. `Admin_team`) gets a page pointing to AgentEdge Unified instead of a crash. NOT tested live: the `tutor` function has not been called from a real session. As of this date there is one test student login and one test parent login, and neither is linked to a student record, so no real family can sign in yet.

- **Stage 11 (2026-12-09)**: Exam results loop, answer-sheet method steps 4 and 5. In **Exams**, a locked paper has **Enter marks**: one student at a time, marks per question plus the mistake code (the nine circles), a Full button, Absent, partial saves. Results live in `exam_results` (`source` typed or scanned; the photo reader, still NOT built, will write `scanned` rows to the same table). When every question of a student is entered the total is upserted into `biz_001.marks` (same exam_type and exam_date), so Marks and Exams are one entry. The Marks screen shows question averages, the most common mistake and topics where the class scored under 60% (5+ results). Those topics also enter Sakha's revise list (`sakha_prep`, third source). Student and parent home screens show **Where to improve** (`family_exam_feedback`, own child only). A paper can be copied to another section the teacher teaches (`exam_paper_copy`). A paper with marks cannot be discarded.

- **Stage 12 (2026-12-09)**: House points, student points and events are **saved in the database** (`house_points`, and `events` with `event_type = 'school_event'`). Admin **Points** tab awards to a house or to a student; a student's points go to the student's own house, and a student with no house must be given one first (`student_house_set`, own class only). Students and parents see the real house board and events; the invented totals and sample events are no longer shown. Families get **Class recordings** on the home screen (`sakha_family_sessions`, confirmed recordings of their own class-section, audio only). Sakha re-sends by itself a recording left at "uploaded" for over five minutes. `tests/chk.js` now also fails when a screen piece is used but not defined. Leftover: `AdminPanel` still carries unused on-screen state (`INITIAL_HOUSE_POINTS`, `INITIAL_EVENTS`, `INITIAL_STUDENTS`); nothing displays it.

- **Stage 13 (2026-12-09)**: A red **no-internet notice** at the top of every screen while the device is offline. Teacher and principal screens widen to 760px on a computer; family screens stay phone-width. Not checked by eye on a real computer screen.

- **Stage 14 (2026-12-09)**: Screens shaped around the day. **Teacher** lands on **Today** (`TeacherToday`): one card per period from her own timetable (`biz_001.timetable`, set once in "My timetable" through `timetable_set_slot`), each with Take attendance and shortcuts into Sakha / Homework / Marks on that class. Until a timetable is set, Today lists her classes with period buttons. Attendance there is `QuickAttendance`: everyone is Present, tap a student for Absent, again for Late; one call (`attendance_quick_mark`) saves the whole period and is safe to send twice. With no internet the class list comes from the phone (`pathshala.classLists.v1`, removed at sign-out) and the save waits in `pathshala.attendanceQueue.v1` until the connection is back; a save the database refuses is removed and reported. The older tabs are unchanged under **All tools** (`AdminPanel`, now takes `initialTab` and `navGuardRef`). **Principal** lands on **Needs attention** (`PrincipalToday`, `principal_today()`): classes with no attendance today, students absent 3+ marked days running, teachers away, approvals waiting, recordings that failed or are stuck, fees past due (counts only), and usage per teacher (last sign-in from `auth.users`, attendance / homework / recordings in 7 days). **Families**: a Today card (the daily message), a This week card with **Share this week's report** (an SVG drawn in the page, turned into a PNG, handed to the phone's share sheet or downloaded), and the house race on the student home (`family_week()`). **Parent messages**: `parent_messages_preview()` shows the exact daily message per child for a class; NOTHING IS SENT and nothing is stored, and phone numbers are never returned. NOT built: WhatsApp sending (needs a WhatsApp Business account), sign-in links for parents, phone notifications, the office fee counter (belongs in AgentEdge Unified; `student_fee_schedule` has 0 rows), quiz streaks, Telugu. NOT tested: any of this in a real signed-in browser or on a real phone; offline behaviour inside the Android app; the share sheet on a real phone; bell times are not known, so "Next" is simply the first period today with no attendance. Data facts found: every one of the 112 `teacher_assignments` rows has role `Subject Teacher` (no class teacher is recorded); the principal test login's auth id is also the `auth_user_id` on J Sylvia Reddy's teacher assignments.

- **Stage 15 (2026-12-11)**: Who teaches what, for every class. **Data loaded** (migration 049): 83 subjects across 13 classes (was 7, Class 9 only), 145 teacher-subject lines for 24 teachers (was 14 lines), 21 class-teacher links, 2 new teacher records with no login (Ms Manjula, Mr Ramesh). Sources, decided by the owner: the two handwritten pages from the school (Aug 2026) win; the typed sheet `Subject_wise_Teacher_list` (Jul 2026) fills what the pages do not cover; unclear lines are loaded as read and listed in `biz_001.staff_flags` (31 rows: unclear readings, two-answer conflicts, gaps, notes) for the principal to settle. Subject names follow the database; "Science" in Classes 6 and 7 is stored as "General Science" to match the syllabus. The 14 old Class 9 lines were replaced, so Class 9 changed: Maths is Akash for 9A and 9B, Biology is Manjula, 9A Hindi is Arshiya, 9A Telugu is Aruna. Class links were only added, never removed. **Principal's Staff tab** (`StaffScreen`, third tab for the principal): teachers with their lines, a class-at-a-glance view that shows subjects with no teacher, the to-confirm list, change subjects by tapping (`staff_subject_set`), class teacher (`staff_class_teacher_set`), add a subject to a class (`staff_subject_add`), add a teacher with a login, give a login, new password, remove (switch off, records kept) and bring back. Sign-in work goes through the Edge Function `staff-admin` (principal only; passwords are shown once and not stored; the shared test logins are never blocked or changed). Sakha consents: 24 rows labelled "TEST - no signed form" were added on 2026-12-11 so recording can be tested; they are NOT real consents and must be replaced by signed ones before any teacher records a class. NOT tested: the Staff tab and `staff-admin` in a real signed-in browser (database rules were tested and rolled back; the screen was tested by simulation). Known gaps in the school's own data are in the to-confirm list (no English or Science teacher for Class 5, no Hindi for Classes 3 to 5, no Maths for Class 1, Shrawani and Radha have no lines).

- **Stage 16 (2026-12-11)**: **Student logins.** Every student with a login ID has a sign-in (493 of 495; two have no admission number and no login ID). Sign-in name is the login ID, for example `GA1726`. Each login started with a random password nobody knows; the principal gives out working passwords from **Staff > Student logins**: pick a class, "Make login slips", and every student of that class gets a new password, shown once to print (`staff-admin` actions `student_slips` and `student_password`). No password was written to a file or a chat. Parents have no logins and no login IDs yet (359 parent records). NOT tested: making slips in a real signed-in browser; a real student signing in.

- **Stage 17 (2026-12-11)**: **Activity log, school settings, marking rules, paper approval.** `logEvent(kind, name, class, section)` in `index.html` queues screen opens (`Teacher:home`, `Tools:exams`, `Staff:settings`) and AI use (`tutor`, `sakha-brief`, `sakha-process`) and sends them in batches to `activity_log_add`; names only, never content; nobody can read `activity_log` directly. **Staff > Settings** (principal): quiz pass mark 80%, quizzes needed 2, alert days 3 and 5, approval of class tests off (`school_settings`). **Exams**: a question can sit in a **choice group** ("answer any 2 of 3"; group letter A to E, same marks, set when building the paper); a student's sheet is saved only when every question is marked: full marks, or marks with a mistake circle, or "Not chosen" in a choice group (stored in `exam_choice_skips`, never as a mistake). Partial saves are gone. **Approval**: after Lock, main exams (everything except Class Test and Assignment) wait for the principal (`approval_status` waiting / approved / returned); front pages and marks stay closed for the teacher until approved; "Send back" needs a reason and makes the paper a draft again. NOT tested in a real signed-in browser. The printed front page does not show choice groups.

- **Stage 18 (2026-12-11)**: **Learning gaps and practice quizzes.** A gap = one record per student per topic (`learning_gaps`, history in `learning_gap_events`). Only an exam opens it: a trigger on `exam_results` opens or updates a gap for every question that lost marks with a mistake circle (INC and NIL included; "Not chosen" never). Correcting the marks withdraws a gap nobody has practised on; a new mistake on a closed gap reopens it. States: open, practising, ready, closed. **Student** home: "Topics to fix" with a **Practise now** quiz (`gap_quiz_start` / `gap_quiz_submit`: up to 5 questions on the topic, questions that test the exact mistake code first, never the questions of an earlier passed quiz, at most 2 quizzes per gap per day). Passes on different days (settings: 80%, 2 quizzes) make the gap "ready". **Student or parent** says why a question was not attempted (`gap_reason_set`). **Teacher**: All tools > **Gaps** (`GapsTab`, `gaps_class`): Ready first; Close, Keep open (reason needed), or Close without quiz evidence (reason needed) via `gap_decide`; only a teacher of that subject for that class-section decides. **Principal**: same screen for any class, and Needs attention shows papers waiting for approval, Ready gaps untouched for 3+ days and classes with no practice for 5+ days (`principal_alerts`). **Only APPROVED questions are served.** Today every question is a draft, so every gap shows "Practice questions for this topic are not ready yet"; topics short of questions are listed in `ae_curriculum.bank_requests`. **Loader**: `ae_curriculum.qbank_load(batch)` loads a batch file as drafts (makes the topics, the named mistakes with their front-page code, questions and options; safe to repeat); `tools/core/qgen/load_sql.py` turns batch files into SQL to run with psql. The bank is NOT loaded: this session cannot send 2.4 MB of files to the database. NOT tested in a real signed-in browser. Known limit: a gap keeps the subject of the class where it opened, so after promotion nobody can decide on last year's gaps.

- **Stage 19 (2026-12-11)**: **Analytics tab** (`AnalyticsScreen`; fourth tab for the principal, third for a teacher). Every percentage is shown with its two counts ("15 of 20 (75%)"). **Teacher analytics** (principal, `analytics_teachers(days)`, 7 / 14 / 30 days): school totals, two day charts (teachers who opened the app, attendance periods marked), a **Who to talk to** list (no login, did not open the app, Ready gaps waiting, answer sheets not marked, recordings to review, timetable not set), then one card per teacher: tasks done against her own expected tasks (attendance periods from her timetable, answer sheets of her exams, gap decisions), homework, recordings, papers, AI used by helper, days the app was opened, screens opened. A **teacher** calling the same function gets only her own row ("My numbers", with the line that the principal sees the same). **Student analytics** (`analytics_students(class, section)`; principal any class, a teacher her own classes and only her own subjects): class totals, class average, a gap bar, topics where most students have a gap, most common exam mistakes, then one card per student in roll order with attendance, exams, gaps by state, quizzes, app days and AI tutor use. No ranks anywhere. **School** (principal, `analytics_school`): gaps opened / ready / closed, topics short of practice questions, app and AI use by role, one card per class. Attendance has a target only for a teacher who has set her timetable (nobody has yet). NOT tested in a real signed-in browser; all numbers are zero today because the school is not using the app yet.

- **Stage 20 (2026-12-11)**: **AI paper assistant, old question papers, front page photo reader.** One Edge Function `exam-ai` (source in `supabase/functions/exam-ai/`, Gemini, secret `GEMINI_API_KEY`, optional `EXAM_AI_MODEL`, default `gemini-2.5-flash`) with three actions; refusals come back as `{ error }` with status 200. (1) `suggest`: in the paper form, **AI paper assistant** asks for N written / multiple choice / fill-in-the-blank questions (all chapters or one). The function reads `paper_assist_context` as the teacher (topics of the subject, how many students of that class-section have a live gap on each topic and the mistakes behind them, the school's last 3 read old papers; no student is named) and returns suggestions with answer and a one-line reason. Nothing is added by itself: the teacher taps **Add to the paper** per question. A paper question can now carry text, kind and source (`question_text`, `question_type`, `source` teacher / ai / old_paper; saved through `exam_paper_texts_set` right after `exam_paper_save`). (2) `read_old_paper`: Exams > **Old question papers**: a teacher (subjects she teaches in that class) or the principal (any) uploads a PDF or photo up to 8 MB to the private bucket `old-papers`; it is read once into `old_papers.questions` and `pattern`; the assistant may reuse those questions word for word and follow the pattern. (3) `read_sheet`: on the marks screen, **📷 photo of the front page**: the phone shrinks the photo and reads the QR code with jsQR (wrong paper or wrong student is refused), the function reads the marks boxes and filled circles, the rows are filled in with unclear rows flagged, the written total is compared with the rows, and the teacher checks and saves through the normal rules; saved rows get `source = 'scanned'`. The photo is not stored. Use is logged in `paper_assist_log` and shown to the principal in Analytics > School (requests, suggested, how many AI and old-paper questions ended up in papers). NOT tested live: `exam-ai` has never been called with a real sign-in, a real paper or a real photo, so the quality of suggestions and the accuracy of photo reading are unknown. The assistant writes from the model's knowledge of the syllabus, not from the textbook text. NOT built: printing the question paper itself; deleting an old paper.

- **Stage 21 (2026-12-17)**: **Class pages, student pages, question bank loaded, whole-paper planner, parent logins, test class.**
  **Website fix first:** until this date the site (Vercel, and an old Netlify copy `glittery-tanuki-24ef60`) published every file in the repo, including this file with the shared test password, `sql/` and the question bank with answers. `.vercelignore` now publishes `index.html` only on Vercel (checked on 2026-12-17: `/sql/...` and the batch files return the app page). `netlify.toml` does the same for new Netlify builds, but **the live Netlify copy is an old frozen build that still serves the old files, including the old copy of this file; it does not rebuild from `main`, so the owner must delete that Netlify site**. The password line is gone from this file; **the shared test passwords were public and must be changed by the owner** (older deployment links still show the old file).
  **Navigation:** `NavCtx` (`openClass`, `openStudent`, `goTab`) lets any screen open a class or a student. The principal's **School** tab and a new teacher **Classes** tab are `SchoolScreen`: class cards (`school_classes`) → `ClassPage` (`class_page`: students with attendance and gaps, today's periods, exam averages and papers, who teaches what, homework) → `StudentPage` (`student_page` + `student_progress`: logins, attendance strip, exams against the class average, strength map, gaps, homework). All read-only. A teacher sees her linked classes, with exams and gaps limited to her subjects. The principal no longer gets the Marks / Attendance / Homework entry tabs; the other tools open from School > School tools. Needs attention chips and rows, analytics student and class cards, and teacher progress lines all open the page behind them. The sample students, house totals and events (`INITIAL_*`) are deleted from the code.
  **Strength map** (`StrengthMap`, `ProgressCard`, `FamilyProgress`): every topic an exam tested, by state (strong / to practise / practising / ready / fixed), exam scores over time and month-by-month gap counts; on the student page and on the family home. **Teacher progress** (`analytics_teacher_progress`): per class-subject line, class average first exam → latest, gaps fixed, days to fix; in Analytics teacher detail and My numbers.
  **Question bank:** loaded on 2026-12-17 by the database itself (`ae_curriculum.qbank_pull` / `qbank_pull_finish`, pg_net): 188 files, 7,896 Class 10 questions (Mathematics 3,348, Physical Science 2,604, Biological Science 1,944), 0 failed. `ae_curriculum.approved_chapters` lists chapters whose questions go live on load: Class 10 Mathematics Chapter 1 only (276 questions, approved by the owner for testing, **not read by a teacher**). Everything else is a draft and is not served. The loader now refreshes a draft when its batch file changed and never touches approved or rejected questions. Because the site no longer publishes the batch files, **new batch files are NOT loaded automatically**; the next load needs a source (decision open).
  **Whole-paper planner:** Edge Function `paper-plan` (source in `supabase/functions/paper-plan/`). In the paper form, "Or plan the whole paper": Easy / Medium / Tough. The plan is arithmetic in the function (`buildPlan`, tested by `tests/plan_test.js`): share of questions on topics where the class has open gaps (15% / 35% / 60%; tough puts them on the biggest questions) and the mix of easy / medium / hard questions (hard goes to the questions with the most marks). The AI only writes the wording. The screen shows the reasons with their numbers ("22 of 27 marks are on weak topics…") and "Add all". With no marked exam the function says the level comes from question hardness only. **Print question paper:** Exams > "Question paper" on any paper (header, choice-group instruction, texts, marks; missing texts flagged). **NOT tested live:** `paper-plan` has never been called with a real sign-in.
  **Parent logins:** 358 parents have a sign-in (login ID = `P` + eldest enrolled child's login ID, e.g. `PGA1726`), each with a random unknown password; one parent has none (the child has no login ID). Staff > **Logins** > "Make parent login slips" (`staff-admin` action `parent_slips`). Nothing was sent to any parent.
  **Test class 9-T (NOT REAL):** five students named "TEST Student", a "TEST Parent" (two children), `student1.test` and `parent1.test` linked to them, the shared test teacher (Sujatha's record) given Mathematics for 9-T, one locked class test with marks and 13 learning gaps. Class 9 has no approved practice questions, so quizzes there say "not ready". Remove everything with Staff > Settings > "Remove the test class" (`test_data_remove`, principal only) **before real use of Class 9**. Login slips skip test records.
  NOT tested: any of this in a real signed-in browser or on a phone. Found and not changed: real student records already hold gender, date of birth, caste and religion (loaded July 2026) although the DPA is unsigned.

- **Stage 22 (2026-12-17, merged to main the same day on the owner's instruction, before any check on a real phone)**: **Redesign of the whole app.** The Android app carries its own copy of the page, so a phone with the test app shows the old look until the new build (made by itself on this merge) is installed. Decided by the owner on 2026-12-17: navy on white with black borders, no gold; black (with a warning sign) marks what needs attention; red is kept only for failures (no internet, a refused save, a wrong password, a failed recording); staff screens professional, family screens warmer (rounder cards); the word "Take" is not used ("Mark attendance"). Fonts: Fraunces for headings and big numbers, Inter for text (Google Fonts; the old code named Nunito but never loaded it).
  **Where the design lives:** the values are in `:root` in the page styles and in `UI` in the script (`UI.navy`, `UI.pale`, `UI.ink`, ...). `Ic` draws icons (names in `ICONS`); `Ring` draws a done-of-total ring; `SoftBtn` is the outline button; `HouseDot` shows a house by its colour. **No emoji anywhere in the screens** (the four house colours and the event icon stored in the database are data and were left alone; the stored icon is no longer shown).
  **Layout:** `.ps-app` in the page styles. Phone (under 768px): navy top bar and bottom tabs. Tablet (768 to 1023px): a navy rail on the left. Computer (1024px and up): a navy sidebar with the menu, Change password and Logout. One set of buttons; only the styles move them. Menu buttons carry `data-nav` and `aria-current`. Sign-in is `.ps-login` (two halves side by side from 900px). Today is `.ps-today` (Next period beside the rest of the day from 1200px). The page styles also make every button, box to type in and drop-down inside `.ps-main` at least 44px tall and typing text 16px, so a phone never zooms in.
  **Teacher:** Today: the first period without attendance is the large "Next" block (warning pill, 0 of N bar, Mark attendance, Sakha / Homework / Marks); the other periods follow as cards with a tick, a clock or a warning, a present and absent bar, and the same three shortcuts as small buttons; a ring shows periods marked. Attendance: absent is black, late is navy. All tools: a heading, the class picker and a **grid of tools that wraps** (`.ps-tools`, buttons carry `data-tool`); the old strip scrolled sideways. "Attend." is now "Attendance".
  **Family:** the home screen opens with the child's name, class and house; then Today and This week; then **Topics to fix** (black "N need practice" pill) and the Strength map; then attendance, marks, where to improve, homework, recordings. "Not Submitted" is a black pill. Study has one navy look for every subject; the AI tutor button is a navy "Ask AI" button.
  **Colours in every screen:** two passes over the script. Greys, blues and purples became the navy values (761 places). Green became navy on pale blue; amber became black; red became black where it marked a state (absent, not submitted, sent back) and stayed red on lines that report a failure (the pass decided by words on the line such as err, msg, fail, Could not: 41 red, 105 black). House colours and the exam print styles were left alone. Small text went up one step (11 to 12, 12 to 13, 13 to 14; 515 places); headings of 17px and more use Fraunces.
  **Checked:** `npm test` passes (five test files updated for the new words, menu and colours). Every role was opened in Chrome with pretend data at 320, 375, 430, 768, 1024, 1366, 1440 and 1920 wide (sign-in; teacher Today, attendance, All tools, Gaps, Exams, Classes; principal Needs attention, School, class page, student page, Staff; parent and student home, Houses, Study, Events; 17 screens, 136 loads): no sideways scrolling, no button under 44px, no script errors. **NOT checked:** a real sign-in, a real phone, the Android app, fonts on a slow connection; Analytics with data (the pretend data for it was incomplete); the forms inside Marks, Attendance (grid), Homework, Syllabus, Sakha and Exams with real records, where the larger text may wrap in places. **NOT done:** screen-by-screen layout work inside those tools and inside Analytics and Staff (they have the new colours, fonts, icons and sizes, not new layouts); the weekly report picture still uses the old layout with the new colours.

- **Stage 23 (2026-12-18)**: **The permanent record, the links between records, and Ask.** Decided by the owner on 2026-12-18: a student's gaps, strengths and marks carry forward class after class (Class 1 to +2; Telangana moves Classes 11 and 12 into schools from 2027-28); a gap open at year end stays open, follows the student, is reported to the principal against the teacher who had it, and the next class's teacher of that subject can close it.
  **Permanent record:** every gap stores the class, section and year it opened in (`learning_gaps.opened_class` / `opened_section` / `opened_year`, stamped by a trigger). `student_class_history` holds one line per student per class and year; a trigger on `student_profiles` closes the old line and opens a new one whenever class, section or year changes, so **promotion is just changing the class on the student record** and nothing is overwritten. On a class or year change every gap still open is written to `learning_gap_carries` with the teacher(s) of that subject on that day. `gap_can_decide`: the teacher of the same subject (matched by name through `gap_live_subject`) in the student's present class-section decides; where the present class has no subject of that name, the class teacher decides. `gaps_carried()` is the principal's list. `student_journey_json` gives one line per class and year (gaps opened / fixed / open / carried in, marks by subject, attendance).
  **Links:** `gap_reteach(gap)`: confirmed recordings of the student's class-section that covered the gap's topic after the last exam mistake, and whether the student was present (`student_present_on`: the timetable period of that subject when it was marked, otherwise the whole day; "unknown" when nothing was marked). `missed_lessons_json(student)`: topics taught on a day the student was absent and not attended since. `sakha_prep` revise list has two more reasons: 40% or more of the class still has a gap on a topic not taught again; a fifth or more of the class missed the lesson. **A period that was not recorded is not known; a recording shows a topic was taught, not that it was learned.**
  **Screens:** Gaps shows "Taught again?" counts (not taught again / taught again and still open / fixed after being taught again), a line per gap, a "From Class N" badge on carried gaps, and for the principal the carried-up list. Student page and family home show **Lessons missed** and **Journey, class by class** (`student_links`, `family_links`).
  **Ask** (`AskScreen`, a fifth tab for teachers only; Edge Function `teacher-ai`): the teacher taps the microphone, speaks in Telugu, Hindi or English, taps again; the phone sends 16 kHz mono WAV (built in the page, at most 45 seconds); Gemini hears it, answers in her language, and a Gemini speech model reads the answer (the page plays the WAV; if no sound comes back it uses the phone's own voice, else shows the text). She can type instead. The facts come from `teacher_ai_context()` **read as the teacher**: named students only from class-sections she is linked to (marks and gaps for her subjects, every subject where she is class teacher), totals only for other classes, no fees, no other teacher's numbers. **Student names and marks of her classes go to the model** (the student tutor sends none). Subject questions are answered from the model's own knowledge until textbook text is loaded. Uses the secret `GEMINI_API_KEY`; optional `TEACHER_AI_MODEL`, `TEACHER_AI_TTS_MODEL`, `TEACHER_AI_VOICE`. The owner's August decision named Sarvam for speech; Sarvam is NOT wired (no key in this project), Gemini does both ends for now. The Android app's manifest gains `MODIFY_AUDIO_SETTINGS` for recording inside the page.
  **Checked:** the database rules as teacher, principal and parent in a transaction that was rolled back (promotion of a test student, carried gap closed by the Class 10 teacher, refusals); `npm test` (new `ask_test.js`, new cases in `gaps_test.js` and `app_test.js`); the Ask screen in Chrome at 320 and 1366 wide with pretend data. **NOT checked:** `teacher-ai` has never been called with a real sign-in, a real voice or a real phone, so hearing accuracy for Telugu-English speech, the speech model names and the answer quality are unknown; the microphone inside the Android app; any of the new cards with real records (no real recordings or gaps exist yet).
  **NOT built (decided, waiting):** the concept map across classes and subjects (root topics, practice on the root from day one); the Class 9 lab assessment (multiple choice, AI-written, wrong options carrying mistake codes, one question per topic then two more after a wrong answer; whether it opens gaps and who approves it is still open); the mistake-type profile screen; homework links; re-testing closed gaps; exam-skill patterns; a cap on active gaps per student; a way to cancel a wrong gap; a daily ranked list per teacher.

- **Stage 24 (2026-12-23)**: **Mistake habits, the mistake profile, exam skills, the re-test, homework topics, how to re-teach.** Decided by the owner on 2026-12-23: the mistake-type profile is seen by parents, teachers, students and the principal; mistakes are tracked across every exam of a year and across classes; a mistake type that repeats is a problem to fix, not a trend; a closed gap is re-tested three weeks later and a failed re-test opens it again.
  **Mistake families:** the three types that had none are filled in `ae_curriculum.error_codes.meta_categories` (Mathematics SE = Computational, English CONT = Conceptual, Regional Language REG = Language gap). The six families (Conceptual, Computational, Procedural, Precision, Visual, Language gap; shown as Concept, Calculation, Steps, Precision, Diagrams, Language) are never tagged by a teacher; they only show what repeats across subjects.
  **Habits** (`mistake_habits`, `mistake_habit_events`, `habit_quiz_attempts`): one record per student per subject name per mistake code. `habit_sync(student, subject)` runs after every save, change or removal of exam marks (three statement triggers on `exam_results`; a fault in it is caught and logged so it can never stop a teacher saving marks). A habit **opens** when the same code is marked in two exams in a row of that subject, in the student's own sequence of marked papers (every paper type counts, class tests too; a paper the student was absent for is skipped; Telugu and Hindi are separate sequences). Only the six subject codes open habits; INC and NIL are exam skills. States: open, practising, ready (practice done), confirm (a later exam came back clean), closed. Practice (`habit_quiz_start` / `habit_quiz_submit`, same pass mark and number of quizzes as gaps) draws up to 5 approved questions of the student's present class in that subject, on topics the class has been taught (tested in an exam, in a chapter marked finished, or covered in a confirmed recording), that have a wrong option carrying the mistake; fewer than 3 means "not ready" and a row in `ae_curriculum.habit_bank_requests`. The mistake showing again in a newer exam sends the habit back to open and restarts practice. `habit_decide`: the teacher of that subject in the student's present class-section (class teacher if the class has no such subject) confirms a clean exam, keeps it open with a reason (that exam is set aside; the next clean one asks again), or closes early with a reason. A closed habit reopens only on two exams in a row after it was closed. Marks corrected so that "two in a row" no longer holds: a habit nobody practised on is withdrawn.
  **Mistake profile** (`mistake_profile(student)`, one function for every viewer): every marked exam in order with its class and year, each mistake type by exam, the families across subjects, the habits, and exam skills. A family sees its own child whole; the principal sees anyone whole; a class teacher sees her section whole; a subject teacher sees her subjects (same subject name in earlier classes too). Screens: `MistakeProfile` (own screen, opened from the student page and from the family home), `FamilyHabits` on the family home, a summary card on `StudentPage`.
  **Exam skills** (`exam_skills_json`; worded on the screen by `skillFlags`): questions left unanswered or answers left unfinished in both of the last two exams, long questions (4 marks or more) at least 20 points below short ones (2 or less), one kind of question at least 20 points below another (4 questions of each needed). Students answer in any order on their own paper, so question position is not used as a sign of time. Flags are advice, not a record with a state.
  **Re-test:** `learning_gaps.retest_due_on` / `retest_at` / `retest_result` / `retest_percent`, `gap_quiz_attempts.kind`. A trigger sets the due date when a gap is closed (setting `retest_weeks`, default 3, Staff > Settings). From that date the student sees "Start the re-test": one quiz; passed, the gap stays closed; not passed, it opens again and practice starts over. Shown on the family card, the Gaps screen and the student page; overdue re-tests go to the principal's Needs attention.
  **Homework topics** (`homework_topics`): in the New Homework form the teacher can link up to 8 topics (topics where the class has gaps are offered first; `homework_topic_options`, `homework_topics_set`). The link is the topic: the homework screen shows gaps, the last recorded lesson and the last exam on each topic (`homework_links`), a gap shows the homework on its topic (`gap_json.homework`), and the family homework list names the topics and says when one is a topic to fix (`family_homework_topics`). Homework created before this stage has no topics.
  **How to re-teach:** `ae_curriculum.error_codes.reteach_moves`: two or three classroom steps for each of the 39 mistake types, **written by AgentEdge and not yet read by a teacher**. `reteach_plan(class, section)`: topics with open gaps, how many students, whether taught again, and the mistakes behind them with their steps. Shown in Gaps > How to re-teach and as one line under each topic in Sakha's "What to teach".
  **Gaps screen:** three views (Topic gaps, Mistake habits, How to re-teach). **Principal:** Needs attention adds habits clean in an exam and not confirmed, and re-tests not taken.
  **Checked:** every database rule as student, parent, teacher and principal on the test class in transactions that were rolled back (habit opens, clean exam, confirm, keep open, reopen, withdraw; profile access and refusals; re-test pass and fail; homework topics; re-teach plan; alerts); `npm test` (new `habits_test.js`); the profile, family home and the three Gaps views in Chrome with pretend data at 320, 375, 768, 1024, 1366 and 1920 wide. **NOT checked:** any of it with a real sign-in or on a real phone; practice quizzes for habits with real questions (no question in the approved bank carries Sign error, and Class 9 has no approved questions at all, so every habit there says "not ready"). All numbers are empty until the first two exams of a subject are marked; the profile starts from the first exam marked in Pathshala.
  **NOT built:** the concept map across classes and subjects and the Class 9 lab assessment (both wait for the syllabus); AI marking of answer sheets; layout work inside the tools, Analytics and Staff (the owner picks designs from samples first); a teacher profile built on outcomes; habits and exam skills in Ask and in Analytics; a cap on active gaps; cancelling a wrong gap; a daily ranked list per teacher. Subjects named General Science, Science and EVS have no mistake codes of their own, so they can never open a habit.

- **Stage 25 (2026-12-23)**: **Teacher profile on four outcomes.** Decided by the owner on 2026-12-23: build it on (1) the mistake types her classes keep repeating, (2) whether gaps closed after she taught the topic again, (3) whether the gaps she closed pass the re-test, (4) how quickly she confirms habits; a teacher does not need to see her own profile before the principal does. Built so that the principal opens any teacher and a teacher opens only her own (the same page, with "your" wording); nobody else can open one.
  **Where:** Analytics > **Teacher profiles** (principal: a list in name order, never ranked, then one profile; also "Open her profile" inside a teacher's analytics card) and Analytics > **My profile** (teacher). Screens `TeacherProfileList`, `TeacherProfile`. Functions `teacher_profiles()` (principal only), `teacher_profile(teacher)` (principal any, teacher own), `teacher_profile_json` (internal). Read-only, no tables.
  **What belongs to a teacher:** the class-subject lines she teaches now (`teacher_subjects`); the gaps she closed herself and the habits she decided herself, taken from the event history by her sign-in. A teacher with no login therefore shows nothing under measures 3 and 4.
  **Measure 1:** for each line, the last two marked exams of that class-section and subject; for each mistake type, the students who had it in both (with the count before and now). Fewer than two marked exams: said plainly. When under half the class is marked in the latest exam the screen says the counts will change. **Measure 2:** gaps of her class in her subject (by subject name, so gaps carried up from an earlier class count), split by whether a confirmed recording of that class-section covered the topic after the exam mistake and before the gap closed; closed counts for each side. **Measure 3:** every gap she closed, split into closed after the quizzes and closed early, and what came next: re-test passed, not passed, the gap came back in an exam before the re-test, re-test due and not taken, not due yet. **Measure 4:** habits waiting for her now with the oldest wait; habits confirmed, kept open, closed early; average and longest days from the clean exam to her decision.
  **Limits to keep in mind:** small numbers say little, so every percentage carries its counts; the lines are the ones she teaches today, so a teacher who took over a class inherits its exams under measure 1 and its gaps under measure 2; measure 2 knows only recorded periods; all of it is empty until two exams of a subject are marked.
  **Checked:** the three functions as principal, teacher and parent on the test class in a transaction that was rolled back (two test papers, three closed gaps with a passed re-test, a gap that came back and a re-test due, one recorded lesson, one habit confirmed; refusals for another teacher's profile, for the list as a teacher, for a parent, for an id that is not a teacher); `npm test` (a fourth group in `analytics_test.js`); the list and the profile in Chrome with pretend data at 320, 375, 768, 1024, 1366 and 1920 wide. **NOT checked:** a real sign-in or a real phone.
  **Left in the database on 2026-12-23, to tidy:** a scratch schema `ae_scratch` (one table holding the text of migrations 062 and 063, closed to the app; dropping it needs the owner's confirmation in the Supabase connection: `DROP SCHEMA ae_scratch CASCADE;`). **Added to the test class 9-T on 2026-12-23:** a second paper, "TEST paper 2: Polynomials (not real)", dated 19 Dec, so habits, the mistake profile and the teacher profile show something with the test logins (three habits on test students; "Remove the test class" removes it).

- **Stage 26 (2026-12-23)**: **Mock classes, so that every screen has something to show before the school starts.** Decided by the owner on 2026-12-23: mock data for everything that has no live data; two mock classes inside St. Stephen's now (a separate demo school with no real name on any screen comes later, before outreach to other schools); mock teachers of their own, so real teachers' numbers stay clean; invented Indian names; the shared test logins must reach everything.
  **What is there (none of it real):** classes **9 T and 10 T**, 30 students each (login IDs `DM901`..`DM930`, `DM1001`..`DM1030`), 59 parents, **seven mock teachers** named "... (demo)" (one per subject, login IDs `DMT1`..`DMT7`; the Mathematics one is class teacher of both classes). Every mock person has `metadata->>'test' = 'true'`. Mock people other than the four test logins have sign-ins nobody can use (random passwords, mail domain `demo.agentedge.in`), so analytics can show app use per person.
  **Test logins now:** `teacher1.test` sits on the mock Mathematics teacher (**no longer on Sujatha**, who has no login until the mock classes are removed or the principal gives her one); `student1.test` is roll 1 of 10 T; `parent1.test` has one child in 9 T and one in 10 T; `principal.test` is unchanged.
  **Records:** last year (10 T students sat Pre-Final and Annual in "9 S", 2025-26; the promotion ran through the real trigger, so open gaps were carried up; 9 T students have last year's marks and attendance only, because Class 8 has no topics loaded); this year Unit Tests 1 to 3 and a class test (all seven subjects in 9 T; Mathematics, Physical Science and Biological Science in 10 T, the only Class 10 subjects with topics); the gaps and habits those marks opened through the normal triggers; practice quizzes, teachers closing and keeping open, re-tests passed, failed and overdue; papers waiting for approval, sent back, in draft and half marked; a timetable for both classes; five weeks of attendance by period; 16 homework per class with topics; recordings of the last month (no audio is stored: Play says so); house points; three events marked "(mock)"; a month of app use. Each mock teacher behaves differently on purpose (Mathematics does everything, Biological Science is slow to decide, Hindi has not opened the app for a week).
  **10 T Mathematics is examined on Chapter 1**, the only chapter with approved practice questions, so "Practise now" and "Start the re-test" really run for `student1.test`. Class 9 practice still says "not ready".
  **How it is built:** `biz_001.mock_load_step(1..13)` (database only, not callable from the app), from `mock_people`, `mock_last_year`, `mock_round`, `mock_paper`, `mock_practice`, `mock_days`, `mock_sakha`, `mock_extras`. Marks come from a fixed recipe per student (`mock_r` = a number from a hash), so loading again gives the same class. **All dates are counted back from the day of loading**: the "today" and "this week" cards go stale within days; load again with `DO $l$ DECLARE i int; BEGIN FOR i IN 1..13 LOOP PERFORM biz_001.mock_load_step(i); END LOOP; END $l$;` (step 1 removes the old mock records first; about one minute).
  **Removing:** Staff > Settings > "Remove the mock classes" (`test_data_remove`, now removes ten students' marks per call and the screen calls until done, about half a minute; `mock_clear()` does it in one go from the database). It removes every mock record and sign-in and puts `teacher1.test` back on Sujatha. **Remove before the school uses Class 9 or 10 for real**: mock house points count on the real house board, mock events show to everyone, and mock teachers show in the staff lists.
  **Checked:** the loader and the removal in transactions that were rolled back (real records counted before and after: unchanged except Sujatha's login link); 52 screen functions called as the four test logins on the loaded data, none failed; `npm test`; the main screens opened in Chrome with the database's real answers for the test logins (student and parent home, mistake profile, houses, teacher Today, Gaps and its three views, Exams, Classes, student page, Analytics and My profile, principal Needs attention, School, Analytics, Teacher profiles) at 375 and 1366 wide: no script error. **NOT checked:** a real sign-in or a real phone; Homework and Sakha tabs with the mock data in a browser (they read tables directly, which the check could not imitate); Staff, Marks, Attendance tabs.
  **Found while loading (not fixed):** at a class average of 80%, one gap per lost question gives about 45 gaps per student by December and about 20 open at a time; the family home is then about 20 phone screens long and the Habits view about 40; `teacher_ai_context()` for a class teacher of two classes is about 400,000 characters; `teacher_profiles()` takes about 4 seconds; the home greeting uses `first_name`, which holds the surname. The audit log keeps a line for every mock attendance, marks, person and recording row (about 11,000 lines per load and again per removal, roughly 12 MB each; the database was 121 MB after loading, the free plan allows 500 MB).

- **Question bank, Class 10 (started 2026-12-09)**: the factory lives in `tools/core/qgen/` (`CONTRACT.md` = the rules, `validate_batch.py`, `build_review.py`, `briefs/`, `batches/`). Rebuilt because the June factory files were never committed. Rules decided 2026-12-09: Class 10, all subjects, all chapters; chapters split as finely as Class 9 Polynomials; at least 5 Easy / 4 Medium / 3 Hard per topic; full tagging on every question; languages get passages and non-MCQ types; written only from the SCERT Telangana textbook. Drafted so far: Mathematics Chapter 1 Block A (3 topics, 36 questions, 19 named mistakes) and Block B (5 topics, 60 questions, 27 named mistakes) in `batches/`, checker PASS, NOT loaded into the database, NOT reviewed by a teacher. Blocks C, D and E (15 topics) are still to write. Source is the 2024-25 impression on the SCERT site; no 2026-27 dated copy was found; Stephen confirmed on 2026-12-09 that the syllabus is unchanged for 2026-27 (his word, not a page comparison). Chapter 1 has 23 topics (about 276 questions); the estimate for all of Class 10 is 11,000 to 15,000. Still to build: the database loader (a checked function), a `subject_code` on `ae_curriculum.misconceptions`, the quiz-serving function and the student quiz screen. **Generator (added 2026-12-09, same day):** questions are now written by the Edge Function `qgen` (Gemini 3.7 Flash) from briefs Claude writes; job rows in `ae_curriculum.qgen_runs`; sent out by `ae_curriculum.qgen_dispatch(url, limit)` through the `pg_net` extension (switched on in production on 2026-12-09 and now needed). Every set is rule-checked in the function (3 tries), then blind-solved without the key. Measured test first: Gemini 2.5 Flash broke rules in 16 of 36 questions, 3.7 Flash in 0 of 36. First real run: Chapter 1 Block C, 5 topics, 60 questions, 4 topics passed first try, 1 on the third try, blind solve agreed 60 of 60, Python checker PASS, about 1,330 billed output tokens per question including the solve and retries. Blocks A, B, C are in `batches/` (156 questions), NOT loaded, Block C NOT read by a teacher. Known weak spots in generated sets: some Hard questions are only bigger numbers, some thinking-level tags are inflated. NOT built: anything that calls `qgen_dispatch` on a timer (it is run by hand), the loader, the quiz screen. `qgen-test` is a switched-off leftover function from the test (no delete tool). **Decided 2026-12-09 (evening):** Class 10 is written by Claude by hand, Mathematics then Physical Science then Biological Science; the generator is kept for Classes 6 to 9; the four other Class 10 subjects wait for textbooks from the school. Block D (4 topics, 48 questions, hand-written, checker PASS, no independent blind solve) is in `batches/`: 204 questions so far. `tools/core/qgen/PROGRESS.md` is the list of what is left and `RUNBOOK.md` is the procedure for one run. Block E (6 topics, 72 questions, hand-written, checker PASS, solved again by a separate agent: 72 of 72 agree) was added later on 2026-12-09, so Chapter 1 is fully drafted: 276 questions, none loaded, none read by a teacher. Chapter 2 (Sets) was drafted the same day in Blocks A to D (240 questions, each block solved again by a separate agent), except Venn diagrams, which wait for pictures: 516 questions in all, none loaded, none read by a teacher. Chapter 3 (Polynomials) was started the same day; `tools/core/qgen/PROGRESS.md` has the live count of blocks and questions.

### Still on mock data
- ClassOverview / Performance / Insights tabs (teacher view)
- Study tab quizzes: empty ("coming soon")
- The teacher's homework UI is wired; parent/student READ-only homework views are filed as **B-43 (MEDIUM)** — Phase 2 work.

### Active blockers
- **Auth credentials:** only PRIN001 (Principal) and TCH001 (Ramesh) work. TCH002–TCH009 not provisioned. Blocks UAT round 1.
- **Wave 1 real student data:** template returned with sample rows only. Stephen has not delivered actual Class 9 student data.
- **DPA + Privacy Notice:** not drafted. Lawyer email unsent (>16 days deferred). Hard gate for Wave 1 real data ingestion under DPDP Act 2023.
- **Domain:** not purchased. Still on default Vercel subdomain.
- **Supabase free-tier auto-pause (S-1):** project auto-pauses after ~7 days idle. Caused a "Failed to fetch" outage during Stage 6 smoke testing on May 28. Must upgrade to paid tier (~$25/mo) before St. Stephen's hits live traffic.

### Next decision — three candidate paths (no commitment yet)
Ordered by go-live impact:
1. **Non-technical blockers** (lawyer email → Stephen data call → domain). Single highest-leverage move.
2. **AgentEdge Unified polish** (in AgentEdge Unified repo) — Wave A is COMPLETE (all 8 agents wired to live Supabase as of 2026-05-13: RouteWatch, AdmissionRadar, StaffPulse, FeeAlert, AttritionGuard, AttendanceFlag, ResultPredictor, ParentBridge). Remaining polish: real login form (Stage 2 form vs current auto-signin), credentials out of source into Vercel env vars (B-24, B-37), Vercel deployment protection off (B-27) before any external demo.
3. **Parent + Student views (B-43)** — required for full Phase 1, but not strictly gating June 8 teacher-facing functionality.

## Database — Supabase (Mumbai, ap-south-1)

**Project:** `Agentedge's-Dev` (single Supabase project. Main branch serves as production today — no separate dev/prod yet.)
**Region:** Mumbai (ap-south-1) — non-negotiable, set before project creation.
**Schema-per-business architecture (LOCKED):** each pilot business gets its own schema. Never row-per-business.

| Schema | Purpose |
|---|---|
| `ae_platform` | System tables: businesses, user_roles, helper functions |
| `biz_001` | St. Stephen's School (24+ tables) |
| `biz_002` | Satya Caterers (parked) |
| `biz_003` | Bhargavi Developers |
| `biz_004` | Sri Lakshmi Printing Press |
| `ae_intelligence` | Anonymised aggregates, cross-SME patterns, benchmarks, health scores. **The moat. Never exposed to clients.** Currently 4 scaffolded tables (`signal_aggregates`, `cross_signal_patterns`, `benchmarks`, `health_score_inputs`); no pipeline yet. Activates when second school enters pipeline. |

**biz_001 business UUID:** `cc460eea-9945-4e60-a17d-2a93754d5659`

### Three-layer data model (LOCKED)
- **Layer 1 — Universal Core (7 tables):** `businesses`, `entities`, `transactions`, `events`, `documents`, `agent_signals`, `interventions`. Each business owns their data.
- **Layer 2 — Vertical Extensions:** `student_profiles` (school), `catering_profiles`, `properties`, `print_job_profiles`. Each business owns their data.
- **Layer 3 — `ae_intelligence`:** as above. AgentEdge proprietary.

### Two-layer agent naming (LOCKED ARCHITECTURAL RULE)
- DB always stores **universal Pulse names**: `CashPulse`, `RetentionPulse`, `TeamPulse`, `EngagePulse`, `OutcomePulse`, `OutreachPulse`, `PipelinePulse`, `AssetPulse`.
- UI shows **industry-specific names**: FeeAlert, AdmissionRadar, AttritionGuard, RouteWatch, StaffPulse, AttendanceFlag, ResultPredictor, ParentBridge.
- `agent_signals.agent_name = 'CashPulse'` always, NEVER `'FeeAlert'`. Translation lives only in frontend.

### Deployed state (as of 2026-05-29)
- 24+ tables in `biz_001`
- 80+ RLS policies live across `biz_001` (original 59 from M004, expanded by M016–M021)
- 8 demo students seeded in Class 9 Section A (STU001–STU008 via M022)
- DPDP right-to-erasure simplicity: drop schema = full erasure

### Test auth users
Passwords are NOT written in this repo (this file was readable on the public website until 2026-12-17). Ask the owner.
- `principal.test@agentedge.in` → role `principal` (its auth id is also on J Sylvia Reddy's teacher assignments)
- `teacher1.test@agentedge.in` → role `teacher` → since 2026-12-23 the mock Mathematics teacher "Kandukuri Sravani (demo)", class teacher of the mock classes 9 T and 10 T (before that: Sujatha's record)
- `parent1.test@agentedge.in` → role `parent` → mock parent with one child in 9 T and one in 10 T
- `student1.test@agentedge.in` → role `student` → "Akula Abhiram", roll 1 of the mock class 10 T

Removing the mock classes (Staff > Settings) unlinks the parent and student test logins and puts the teacher test login back on Sujatha's record.

## Critical Technical Rules — NEVER violate
- **No `export default`** in CDN React files
- **No JSX in pure HTML** — `React.createElement` only (applies to `agentedge_unified.html` in the other repo; Babel CDN in this repo allows JSX in `index.html`)
- **Always `node --check`** on any standalone `.js` files before declaring work complete
- **Always `catch(e)`** — never `catch {}`
- **No nested backtick template literals**
- **No escaped apostrophes in `encodeURIComponent`** — rephrase instead
- **jsDelivr (not cdnjs)** for Babel
- **Use actual deployed column names** — NEVER design-doc names. Always verify via `information_schema` before writing schema-touching code.
- **Serve via `python3 -m http.server 8000`**, never `file://` — Supabase JS blocks file protocol
- **One feature branch per stage.** Branch naming: `stage-N-short-description`. PRs merged to `main`, branches deleted after merge.
- **Sensitive medical/health data** (`disability_status`, `gender`, `date_of_birth`, `blood_group`) is DPA-gated. Columns exist; do NOT populate values until DPA is signed and school opts in per DPDP Act 2023.
- **Supabase `onAuthStateChange` deadlock rule:** NEVER `await` a Supabase call (`rpc`, `from`, `auth.signOut`, etc.) directly inside the `onAuthStateChange` callback. Supabase holds an internal auth lock while the callback runs — awaiting any Supabase method deadlocks the next `getSession()`. Wrap async work in `setTimeout(async () => { ... }, 0)` so it runs after the callback returns. The callback itself must be synchronous (no `async` keyword). Learned the hard way on 2026-04-26.
- **WSL2 cannot route IPv6.** For `pg_dump` and direct Postgres connections from WSL, use the Supabase Session Pooler endpoint (`aws-1`, not `aws-0`). The default direct connection times out silently on IPv6 lookup.
- **Supabase free-tier auto-pauses after ~7 days idle (S-1).** During development this is annoying (~5-min restore). For go-live this is unacceptable. Paid tier upgrade required before St. Stephen's hits live traffic.

## Schema Reality Notes
*Corrections that apply across all remaining work — recorded once, never debug twice.*

### `entities.auth_user_id` does NOT exist as a top-level column
The auth link lives inside `entities.metadata` JSONB at key `auth_user_id`. To resolve a teacher/student/parent's `entity_id` from their session:

```js
.from("entities").select("id").eq("metadata->>auth_user_id", session.user.id).single()
```

Applies to ALL entity types, not just teachers. Caught during Stage 4 testing (2026-05-01).

### `student_profiles` has TWO FKs to `entities`
`entity_id` (the student) and `parent_id` (the parent). There is NO `student_id` column on `student_profiles`. When embedding entities, disambiguate with the explicit FK hint:

```js
.select("entity_id, entities!student_profiles_entity_id_fkey(first_name, last_name)")
```

Plain `entities!inner(...)` throws `PGRST201`. Also: `class` and `section` are top-level columns on `student_profiles`.

### `student_profiles.class` is normalised to `'9'` (no prefix)
Original seed data used `'Class 9'`. Normalised across all 4 tables (`student_profiles`, `subjects`, `teacher_assignments`, `teacher_subjects`) via M007. Class normalisation is a cross-cutting discipline — every table with a `class` column needs auditing during onboarding.

### `marks` table — denormalised, 14 columns
Key constraints:
- `exam_type CHECK`: exact casing for `('Unit Test 1', 'Unit Test 2', 'Unit Test 3', 'Half Yearly', 'Pre-Final', 'Annual', 'Class Test', 'Assignment')`. No 'Mid Term'.
- `score CHECK: score >= 0`. **DB does NOT enforce `score <= max_marks`** — UI must validate.
- Unique constraint `marks_unique_per_student_per_exam`: 5-column `(business_id, student_id, subject_id, exam_type, exam_date)` — upsert key.

### `entities` table is generic flat-shape with `metadata` JSONB
14 columns. Roll number, class, section, parent_id are NOT stored on entities — they live on `student_profiles`.

### `subjects` now covers every class that has a teacher line (since 2026-12-11)
83 rows, 13 classes (UKG, 1 to 10; Nursery and LKG have Games only). Class 9 keeps its 7 original rows. Classes 6 and 7 use `General Science`; Classes 3 and 4 use `Science`. A subject exists for a class only if a source named a teacher for it, or the principal added it. Until 2026-12-11 only Class 9 had subjects, which is why Marks, Exams and Sakha worked for Class 9 only.

### Column name conventions (deployed Supabase schema)
- `class` (NOT `class_name`)
- `student_id` (NOT `student_entity_id`)
- `teacher_id` (NOT `teacher_entity_id`)
- `business_id` (NOT `school_id`)
- `first_name` + `last_name` (NOT `name`)
- `score` (NOT `marks_obtained`)
- `awarded_to_student_id` on `house_points` (NOT `entity_id`)

## Schema Architectural Rules

1. **`business_id` type asymmetry.** `business_id` is `text` in `biz_XXX` schemas (e.g., `biz_001.attendance.business_id` is text). `business_id` is `uuid` in `ae_platform.businesses(id)`. When writing cross-schema joins or RLS policies, do not assume same type. **Exception:** `ae_platform.user_roles.business_id` is `text` — `get_user_role()` casts it to uuid in its JOIN. See rule #5.

2. **Role case convention.** `ae_platform.user_roles.role` stores LOWERCASE (`'teacher'`, `'principal'`, `'admin_team'`). `get_user_role()` applies `INITCAP()` and returns title-case (`'Teacher'`, `'Principal'`, `'Admin_team'`). All RLS policies compare against title-case values. **INITCAP is the SINGLE translation layer** — never `toLowerCase()` anywhere else.

3. **`auth_user_id` resolution path.** Four hops; any one breaks and `marked_by` inserts fail silently:
   ```
   auth.users
     → ae_platform.user_roles.auth_user_id
     → biz_001.teacher_assignments.auth_user_id (where wired)
     → biz_001.entities.metadata.auth_user_id
   ```

4. **`agent_signals_all` is the moat-feed read surface.** Each `biz_XXX` schema has `agent_signals_all` as a view UNIONing `agent_signals` (live) and `agent_signals_archive`. The future Layer 3 aggregation pipeline reads from this view, not the underlying tables directly. `ae_intelligence` currently has 4 scaffolded tables but no pipeline functions/triggers — moat aggregation activates when a second school enters the pipeline.

5. **`ae_platform.user_roles.business_id` is TEXT, not UUID.** Rule #1 says "business_id is UUID in ae_platform tables" — that's true for `ae_platform.businesses(id)` but NOT for `ae_platform.user_roles(business_id)`, which is `text`. `get_user_role()` casts `ur.business_id::uuid` in its JOIN. Required because columns are different types.

### INITCAP + underscore role names (LANDMINE — learned via B-30, 2026-05-12)
`INITCAP('admin_team')` returns `'Admin_team'` (lowercase t), NOT `'Admin_Team'`. M017 originally hardcoded `'Admin_Team'` (capital T) in policy bodies — silently filtered all rows for admin_team users. M019 fixed it. **Any role string with underscores must be hardcoded with the correct case in RLS policies — never rely on INITCAP for these in your head.**

### SQL Editor bypasses RLS (LANDMINE — recurring)
Seeing data in the Supabase SQL Editor (postgres role) does NOT prove the app can read it. RLS audit must happen before wiring agents, not after discovering silent failures. Run the full coverage audit upfront, don't discover gaps reactively. Reference query:

```sql
SELECT tablename, policyname FROM pg_policies
WHERE schemaname='biz_001' AND policyname LIKE '%admin_team%';
```

This caught B-33 (entities table had no admin_team policy → silent 0-row return for StaffPulse).

## Migration Log

All migrations live in `sql/` in this repo. **Several migrations (M016, M017, M018, M019, M020, M021) actually serve AgentEdge Unified agents but live here because both products share `biz_001`. Backlog item B-42 (LOW) tracks a possible repo split — not urgent.**

| # | File | Date | Purpose | Closes |
|---|---|---|---|---|
| 000 | `000_baseline.sql` | 2026-04 | Full schema baseline pg_dump (~187KB, 6 schemas, 65 tables). Stands in for individual M001–M006 which were never repo'd as standalone files. | Pre-Wave-1 #19 (partial — accepted baseline approach over backfilling 6 separate files) |
| 007 | `007_pre_wave_1_cleanup_part_1.sql` | 2026-05-07 | Class normalisation (39 rows across 3 tables); drop empty `biz_002.user_roles`; fix `log_audit()` UPDATE branch losing OLD data | Pre-Wave-1 #1, #9, #13 |
| 008 | `008_pre_wave_1_cleanup_part_2.sql` | 2026-05-08 | Add 10 columns to `student_profiles` (incl. DPDP-gated `gender`, `disability_status`). Table grew 13 → 23 columns. | Pre-Wave-1 #10 |
| 009 | `009_pre_wave_1_cleanup_part_3.sql` | 2026-05-08 | Create `biz_001.teacher_profiles` (15 columns, mirrors `student_profiles` shape) | Pre-Wave-1 #16 |
| 010 | `010_communication_preferences.sql` | 2026-05 | New table — parent communication channel preferences | — |
| 011 | `011_communication_logs.sql` | 2026-05 | New table — outbound communication audit trail | — |
| 012 | `012_fee_summary.sql` | 2026-05 | New table — derived fee summary per student | — |
| 013 | `013_staff_attendance.sql` | 2026-05 | New table — staff daily attendance | — |
| 014 | `014_staff_period_attendance.sql` | 2026-05 | New table — staff period-level attendance | — |
| 015 | `015_admissions.sql` | 2026-05 | New table — admissions pipeline (drives AdmissionRadar agent) | — |
| 016 | `016_admin_team_role.sql` | 2026-05-11 | Add `admin_team` to `ae_platform.user_roles` CHECK; legacy `admin` preserved | B-10 |
| 017 | `017_rls_policies_new_tables.sql` | 2026-05-11 | 18 RLS policies across M010–M015 tables. **Had INITCAP bug — hardcoded `'Admin_Team'` (wrong case).** | (introduced B-30) |
| 018 | `018_admin_team_transport_rls.sql` | 2026-05-12 | admin_team SELECT policies on `transport_routes`, `transport_stops`, `student_transport` (required for RouteWatch). **Serves AgentEdge Unified.** | — |
| 019 | `019_fix_initcap_admin_team_policies.sql` | 2026-05-12 | Fix M017 INITCAP bug — replace `'Admin_Team'` with `'Admin_team'` | B-30 |
| 020 | `020_admin_team_rls_entities.sql` | 2026-05-12 | admin_team SELECT policy on `entities` (silent 0-row landmine discovered during StaffPulse smoke test). **Serves AgentEdge Unified.** | B-33 |
| 021 | `021_admin_team_rls_broad_sweep.sql` | 2026-05-12 | Broad admin_team RLS sweep for `biz_001` (21 policies added). Catch-all to prevent further silent landmines. **Serves AgentEdge Unified.** | — |
| 022 | `022_seed_student_data.sql` | 2026-05-16 | Seed 8 Class 9A students (STU001–STU008) | — |
| 023 | `023_backfill_not_submitted.sql` | 2026-05-16 | Backfill `homework_submissions` with 'Not Submitted' rows for existing homework | — |
| 024 | `024_homework_submission_autocreate_trigger.sql` | 2026-05-16 | Trigger on `homework` INSERT that auto-cascades a `homework_submissions` row per enrolled student in the target class. Validated end-to-end via Stage 6 UI insert. | — |
| 025–026 | `025_service_role_grant_biz_001.sql`, `026_add_login_id.sql` | 2026-06/07 | In `sql/` but never logged here. | — |
| 027–032 | *(not in repo)* | 2026-07 | Run from chat sessions (student/teacher master load); the scripts were never committed. | — |
| 033 | `033_curriculum_syllabus_columns.sql` | 2026-12-01 | `ae_curriculum.chapters` gains `unit_title`, `chapter_name_translit`, `textbook_title`, `parts`, `verification_status`. Adds `biz_001.get_syllabus()` (superseded by 036). | — |
| 034 | `034_seed_syllabus_classes_6_10.sql` | 2026-12-01 | Loads the SCERT Telangana chapter lists for Classes 6–10: 470 chapters, 38 textbooks, all `unverified` until teachers confirm against the printed books. | — |
| 035 | `035_student_change_requests.sql` | 2026-12-01 | Admin raises add / edit / remove student requests; principal approves. `admin_team` loses direct write on `student_profiles` (SELECT only). Functions superseded by 037. | — |
| 036 | `036_syllabus_change_requests.sql` | 2026-12-02 | Teacher raises syllabus change requests for own classes; principal approves. Changes land in `biz_001.syllabus_local` (this school only); the shared library is never modified. `get_syllabus()` now returns the school's effective syllabus. | — |
| 037 | `037_student_request_new_parent_and_login_id.sql` | 2026-12-02 | Add-student request can carry a new parent; approved new students get a login ID in the existing format (initials + admission number). | — |
| 038 | `038_seed_class9_sub_concepts.sql` | 2026-12-02 | 672 Class 9 topics (sub-concepts) drafted from general syllabus knowledge, all `unverified`; adds `verification_status` to `ae_curriculum.sub_concepts`. Telugu/Hindi are a lesson-structure template only. | — |
| 039 | `039_sakha_sessions.sql` | 2026-12-02 | Sakha tables (`sakha_consents`, `sakha_sessions`, `sakha_transcripts`, `sakha_coverage`, `sakha_questions`), consent gate, start/finish/discard/confirm functions, private `sakha-audio` bucket. | — |
| 040 | `040_sakha_family_playback.sql` | 2026-12-02 | Parents and students can play confirmed recordings of their own class-section (audio only). | — |
| 041 | `041_sakha_processing_and_screens.sql` | 2026-12-02 | Screen RPCs (`sakha_my_subjects`, `sakha_my_sessions`, `sakha_session_review`, `sakha_consent_register`) and service-role-only processing RPCs (`sakha_begin_processing`, `sakha_store_result`, `sakha_fail_processing`). | — |
| 042 | `042_sakha_period_planning.sql` | 2026-12-02 | Finished chapters per class-subject (`sakha_chapter_done`), plan per recording (`sakha_session_plan`), `sakha_prep` (next topics + revise list from carried-over plans and quiz mistakes), AI talking points cache (`ae_curriculum.sub_concept_briefs`). Exams are not in the revise list: `marks` has no topic. | — |
| 043 | `043_exam_papers_and_answer_sheets.sql` | 2026-12-02 | `exam_papers`, `exam_paper_questions`, shared `ae_curriculum.error_codes` (39 rows: 6 subject groups x 6 + 3 universal). Functions `exam_setup`, `exam_paper_save`, `exam_paper_lock`, `exam_paper_discard`, `exam_my_papers`, `exam_all_papers`, `exam_paper_data`. Only a teacher who teaches the subject to that class-section can set a paper; the principal can read and print. | — |
| 044 | `044_family_overview.sql` | 2026-12-09 | `family_overview()`: one read-only function for the student and parent home screens. Student gets own record, parent gets linked children, everyone else an empty list. | — |
| 045 | `045_exam_results.sql` | 2026-12-09 | `exam_results`, `exam_absentees`; `exam_results_save` (rolls totals into `marks`), `exam_results_sheet`, `family_exam_feedback`, `exam_copy_targets`, `exam_paper_copy`; `exam_paper_discard` refuses a paper with marks; `sakha_prep` revise list gains exam topics. | — |
| 046 | `046_houses_events_family_recordings.sql` | 2026-12-09 | Functions only: `house_points_award`, `house_board`, `student_house_set`, `staff_class_sections`, `staff_class_students`, `school_events_list` / `_add` / `_cancel`, `sakha_family_sessions`. No direct table writes from the app. | — |
| 047 | `047_day_screens.sql` | 2026-12-09 | New table `timetable` (read-only to the apps; own rows for a teacher, all for the principal). Functions `timetable_my_week`, `timetable_set_slot`, `teacher_today`, `attendance_period_sheet`, `attendance_quick_mark`, `principal_today`, `parent_messages_preview`, `family_week`; helpers `ist_today`, `school_max_period`, `class_rank`; `daily_message_text` is internal (not callable by signed-in users). Additive only. Database clock is UTC, so "today" is taken in Asia/Kolkata. | — |
| 048 | `048_qgen_runs.sql` | 2026-12-09 | Question generator: table `ae_curriculum.qgen_runs` (no app access), `ae_curriculum.qgen_queue`, `ae_curriculum.qgen_dispatch` (calls the `qgen` Edge Function through `pg_net`), and `biz_001.qgen_take` / `biz_001.qgen_store` (service role only). Additive only. | — |
| 049 | `049_staff_subjects.sql` | 2026-12-11 | New table `staff_flags` (no app access) and a unique index on `teacher_subjects`. Loads subjects for every class, 145 teacher-subject lines, class teachers and 31 flags from the school's handwritten pages and typed sheet. Functions for the principal: `staff_overview`, `staff_subject_set`, `staff_class_teacher_set`, `staff_subject_add`, `staff_flag_resolve`; service-role only: `staff_login_id_suggest`, `staff_teacher_auth`, `staff_teacher_save`, `staff_teacher_set_active`. Replaces the 14 old Class 9 `teacher_subjects` rows. | Pre-Wave-1 #3 |
| 050 | `050_student_logins.sql` | 2026-12-11 | 493 student sign-ins (auth user, identity, `student` role, link on the student record), each with a random unknown password. Functions `staff_student_login_summary` (principal) and `staff_class_logins` (service role only). | — |
| 051 | `051_log_settings_marking.sql` | 2026-12-11 | Tables `activity_log`, `school_settings`, `exam_choice_skips` (no direct app access). Columns `exam_paper_questions.choice_group` / `choice_pick`, `exam_papers.approval_status` / `approval_by` / `approval_at` / `approval_note`. Functions `activity_log_add`, `school_settings_get`, `school_setting_set`, `exam_paper_decide`, `exam_paper_extras`; replaced `exam_paper_save`, `exam_paper_lock`, `exam_results_save` (whole sheet, mistake code when marks are lost), `exam_results_sheet`, `exam_paper_copy`. | — |
| 052 | `052_learning_gaps.sql` | 2026-12-11 | Tables `learning_gaps`, `learning_gap_events`, `gap_quiz_attempts` (no direct app access); trigger `exam_results_gap_sync`; functions `gaps_class`, `gap_decide`, `family_gaps`, `gap_reason_set`, `principal_alerts`, helpers `gap_json`, `family_ids`. Applied in two steps (`052_learning_gaps`, `052b_gap_json_counts`). | — |
| 053 | `053_quiz_engine.sql` | 2026-12-11 | `ae_curriculum.questions.source_key`, `ae_curriculum.misconceptions.subject_code`, table `ae_curriculum.bank_requests`, loader `ae_curriculum.qbank_load`, trigger `learning_gaps_bank_request`, functions `gap_quiz_start`, `gap_quiz_submit`. | — |
| 054 | `054_analytics.sql` | 2026-12-11 | Read-only functions `analytics_teachers(int)`, `analytics_students(text, text)`, `analytics_school(int)`. No tables. | — |
| 055 | `055_paper_assistant_old_papers_scans.sql` | 2026-12-11 | Columns `exam_paper_questions.question_text` / `question_type` / `source`; tables `old_papers`, `paper_assist_log` (no direct app access); private bucket `old-papers` with one insert policy; functions `exam_paper_texts`, `exam_paper_texts_set`, `old_papers_list`, `old_paper_add`, `old_paper_for_read`, `paper_assist_context`, `analytics_paper_assistant`, `exam_results_mark_scanned`; service role only: `old_paper_store`, `paper_assist_log_add`. | — |
| 056 | `056_full_loop.sql` | 2026-12-17 | Table `ae_curriculum.approved_chapters`; loader `ae_curriculum.qbank_load` v2 (refreshes drafts, approves listed chapters) and service-role wrapper `biz_001.qbank_load`; `paper_plan_context`, `student_progress`, `analytics_teacher_progress`; service role only: `staff_class_parent_logins`. | — |
| 057 | `057_qbank_pull.sql` | 2026-12-17 | Table `ae_curriculum.qbank_files`; `ae_curriculum.qbank_pull` (fetches batch files with pg_net) and `qbank_pull_finish` (loads them, one file at a time). | — |
| 058 | `058_class_pages_student_page_test_data.sql` | 2026-12-17 | Read-only `class_can_open`, `school_classes`, `class_page`, `student_page`; principal only `test_data_status`, `test_data_remove`. No tables. | — |
| 059 | `059_parent_logins_and_test_class_9t.sql` | 2026-12-17 | Data: 358 parent sign-ins (login ID on the parent record, `parent` role); the labelled test class 9 T with one marked test paper. | — |
| 060 | `060_slips_skip_test_logins.sql` | 2026-12-17 | `staff_class_logins` and `staff_class_parent_logins` skip test records, so slips never change the shared test logins. | — |
| 061 | `061_permanent_record_gap_links_teacher_ai.sql` | 2026-12-18 | Columns `learning_gaps.opened_class` / `opened_section` / `opened_year`; tables `student_class_history`, `learning_gap_carries` (no direct app access); triggers `learning_gaps_stamp`, `student_class_history_sync`; functions `gap_live_subject`, `gap_can_decide`, `student_present_on`, `gap_reteach`, `missed_lessons_json`, `student_journey_json`, `student_links`, `family_links`, `gaps_carried`, `teacher_ai_context`; replaced `gap_decide`, `gaps_class`, `sakha_prep`. Run from a scratch table after a rolled-back test, so the migration history holds a wrapper and this file holds the statements. | — |
| 062 | `062_mistake_profile_habits_retest_homework_reteach.sql` | 2026-12-23 | Tables `mistake_habits`, `mistake_habit_events`, `habit_quiz_attempts`, `homework_topics`, `ae_curriculum.habit_bank_requests` (no direct app access). Columns `learning_gaps.retest_*`, `gap_quiz_attempts.kind`, `ae_curriculum.error_codes.reteach_moves`; three mistake families filled; setting `retest_weeks`. Triggers `exam_results_habit_ins` / `_upd` / `_del`, `mistake_habits_stamp`, `learning_gaps_retest`. New functions `habit_sync`, `habit_pool`, `habit_can_decide`, `habit_json`, `habit_quiz_start`, `habit_quiz_submit`, `habit_decide`, `habits_class`, `student_papers`, `viewer_subjects`, `exam_skills_json`, `mistake_profile_json`, `mistake_profile`, `homework_topic_options`, `homework_topics_set`, `homework_links`, `family_homework_topics`, `reteach_plan`; replaced `gap_json`, `gap_quiz_start`, `gap_quiz_submit`, `family_gaps`, `gaps_class`, `school_setting_set`, `principal_alerts`. Applied in three parts (062a, 062b, 062c), each run from a scratch table after a rolled-back test, so the migration history holds wrappers and this file holds the statements. | — |
| 063 | `063_teacher_profile.sql` | 2026-12-23 | Read-only functions `teacher_profile_json(uuid)` (internal), `teacher_profile(uuid)` (principal any teacher, a teacher her own), `teacher_profiles()` (principal). No tables. Run from a scratch table after a rolled-back test, so the migration history holds a wrapper and this file holds the statements. | — |
| 064 | `064_mock_school.sql` | 2026-12-23 | Mock classes 9 T and 10 T. Functions only (no tables): `mock_r`, `mock_day`, `mock_ts`, `mock_auth`, `mock_clear`, `mock_people`, `mock_topics`, `mock_round_topics`, `mock_stamp`, `mock_paper`, `mock_practice`, `mock_round`, `mock_last_year`, `mock_days`, `mock_sakha`, `mock_extras`, `mock_load_step` (none callable from the app); replaced `test_data_status` and `test_data_remove` (principal only). The data itself is loaded by `mock_load_step(1..13)`, not by the migration. Applied as 064a, 064b, 064c, and 064d (part C again after a one-line fix), each run from a scratch table after a rolled-back test, so the migration history holds wrappers and this file holds the statements. | — |

## Open Backlog

### Pre-Wave-1 hardening (5 open of 19 total)
- **#3** `teacher_subjects` full rebuild with real teacher-subject assignments. ✅ Loaded 2026-12-11 (migration 049) from the school's pages; 31 items wait for the principal in `staff_flags`.
- **#4** Auth credentials for TCH002–TCH009 (8 teachers). Only PRIN001 + TCH001 have working auth. **UAT-gated.**
- **#15** Audit `biz_003` and `biz_004` for `user_roles` drift. Deferred until those businesses activate.
- **#17** Email convention reconciliation — `auth.users` uses test pattern; `entities` use real school emails. **Domain-gated.**
- **#19** Backfill missing migrations 001–006 from live Supabase to repo as standalone files. **Partially closed via M000 baseline approach.** Outstanding question: individual files or baseline sufficient? Decision deferred.

### Recent items (B-XX series)
- **B-10** Legacy `admin` role in user_roles CHECK preserved alongside `admin_team`. ✅ Captured in M016.
- **B-24** Hardcoded Supabase credentials in `AgentEdge_Unified/index.html` source. Move to Vercel env vars before any external demo. **OPEN.** *AgentEdge_Unified repo.*
- **B-27** Vercel deployment protection enabled on `AgentEdge_Unified` project (Hobby plan default for private repos — blocks external viewing). Disable before external demo. **OPEN.** *AgentEdge_Unified repo.*
- **B-30** M017 INITCAP `'Admin_Team'` (wrong case). ✅ Closed by M019.
- **B-33** `entities` table missing admin_team policy → silent 0-row return for StaffPulse. ✅ Closed by M020.
- **B-37** admin password committed in `AgentEdge_Unified` repo (separate private repo). Not active exposure but bad hygiene. **OPEN.**
- **B-40** Add `homework_id` to relevant `agent_signals` payload for Wave A homework-signal consumption. ~10 min. **OPEN.**
- **B-41** Backfill `roll_number` on 8 seed students (currently NULL). Cosmetic. **OPEN.**
- **B-42** Consider a separate `Agentedge/Supabase_Migrations` repo (SQL currently mixed with Pathshala UI in this repo). **LOW.**
- **B-43** Parent + Student READ-only homework views (Phase 2 add). **MEDIUM, OPEN.**
- **B-44** Add success/error styling distinction to `showToast` (currently identical). Cosmetic. **OPEN.**

### Deferred UX (post-Stage 4, low-priority)
- Principal read-only view: hide edit controls more cleanly post-Stage 4
- Class Teacher vs Subject Teacher granular permissions (overlaps with `teacher_subjects` table; reconcile during AgentEdge Unified wiring)
- Tabular student layout with inline edit grid for Teacher and Principal dashboards
- Future-date attendance: currently allowed (no UI restriction). Flag for Stephen if blocking is desired.

## Strategic Flags

- **S-1: Supabase free-tier auto-pause = go-live blocker.** Free projects auto-pause after ~7 days idle. Caused "Failed to fetch" during Stage 6 smoke test (May 28). For live school usage, need paid tier (~$25/mo). Must upgrade before go-live.
- **S-2: `showToast` hardcoded "8 students assigned"** in the Stage 6 homework-create flow. Works for Class 9A's 8 students; will mislead when real class sizes vary. Make dynamic post-Wave-1.

## Open Non-Technical Items
- **Lawyer email (PARKED but URGENT):** DPA + Privacy Notice drafting under DPDP Act 2023 (children's data). Hard gate before Wave 1 migration. Deferred >16 days.
- **Stephen call:** lock data delivery date. Confirm Saturday period count practical usage. Confirm Half Day vs Leave usage. Resend data template with hard deadline.
- **Domain purchase:** school-relevant TLD (e.g. `ststephens.school` or `pathshala.school`). Blocks marketing site + production URL.
- **Marketing site:** one page, screenshots, "Book a Demo" `wa.me` link. Long-deferred.
- **CA firm coffee:** first conversation. No closing in May; relationship start only.
- **Pilot agreement with Stephen:** sign once pricing locked.
- **Real Class 9 student data collection from Stephen:** Excel template returned with sample rows only as of Apr 28; resend with hard deadline.

## Path to June 8 Go-Live (10 days from 2026-05-29)

| Window | Work |
|---|---|
| Today–May 31 | Verify Stage 6 production deploy. Send lawyer email (DPA + Privacy Notice). Stephen call to lock data delivery + Saturday/Half-Day usage. Domain purchase. Supabase Pro upgrade (S-1). |
| June 1–3 | Wave 1 migration if Stephen data is in. Provision auth credentials for TCH002–TCH009. |
| June 4–5 | UAT round 1: 2 teachers + 3 parents on real data. Fix bug list. |
| June 6–7 | Teacher training. Parent WhatsApp onboarding. Dress rehearsal. |
| June 8 | GO-LIVE — Pathshala Portal for St. Stephen's School. |

**Critical path:** lawyer email → DPA signed → Wave 1 migration → UAT → go-live. Stephen data delivery is the gating dependency.

## Working Style (LOCKED)
- **Hand-holding mode (locked 2026-04-29, reinforced 2026-05-28):** One sub-step at a time. Plain English explanation BEFORE showing code. Line-by-line breakdown of code/SQL longer than 5 lines. Query deployed state before writing code that touches it. Call out trade-offs explicitly, invite pushback. Pause for confirmation on destructive actions (TRUNCATE, DROP) before running.
- **CTO cross-questioning:** Before approving major architectural moves (new stages, schema changes, security decisions, scope expansions), ask comprehension-check questions. Pair with active assumption-surfacing — name assumptions explicitly before they become mistakes.
- **Communication tone:** Simple, plain language. No jargon density. Everyday analogies (hotel keys, conference rooms, walking between buildings). Short responses, short sentences. Define technical terms in one line before using. Default to simple mode; deep-dive only when explicitly requested.
- **Database concepts:** Bhargav is learning database fundamentals hands-on. All Supabase and SQL concepts are relatively new. Anchor every teaching moment to AgentEdge-specific examples.

## Process Discipline

### Verify before write (2026-04-16)
Before writing SQL or code that references a table, ALWAYS query the actual deployed schema first (`information_schema.columns`, `pg_constraint`). Design documents have been wrong often enough that trusting them leads to long debug loops.

### Full audit before structural change (2026-05-03)
Before any DROP, ALTER, RENAME, or other structural change to an existing table, run the **full 8-query audit**:

1. **Columns** — `information_schema.columns`
2. **Constraints** — `pg_constraint` (check, unique, FK, PK)
3. **Foreign keys pointing INTO the table** — `information_schema.constraint_column_usage`
4. **RLS policies referencing the table** — `pg_policies` (qual + with_check)
5. **Indexes** — `pg_indexes`
6. **Triggers** — `information_schema.triggers`
7. **Views depending on the table** — `pg_views` (definition LIKE)
8. **Functions/procedures referencing the table** — `pg_proc` (prosrc LIKE)

Empty results are still verified results. Do not skip a query because "it's probably empty."

### View CLAUDE.md fresh from main before editing (2026-05-03)
Always `git checkout main && git pull && cat CLAUDE.md` before proposing edits. Do NOT trust pasted content from a chat as authoritative — older sessions on feature branches may have stale copies. Lessons accumulate across sessions; editing from a stale base overwrites recent additions.

### Class normalisation is cross-cutting (2026-05-06)
Every table with a `class` column requires auditing. Discovered across 4 separate tables during Pre-Wave-1; assume the next vertical (caterers, developers, printing) will have its own analog.

### DELETE-on-parent discipline (2026-05-06 / expanded 2026-05-08)
Before any DELETE on a parent table (any table whose `id` is referenced by columns in other tables):

1. Query for dependents in each candidate child table.
2. Decide explicit handling per dependent set: CASCADE / SET NULL / RESTRICT / manual cleanup.
3. **Many of our tables LACK FK constraints** — Postgres will not prevent or cascade automatically. Silent orphans are the default. Plan accordingly.
4. Document the decision in the migration script before executing.
5. If unsure, RESTRICT first. Safer to fail than silently orphan.

Original incident: `subjects` re-seed left orphaned `subject_id`s in `teacher_subjects`, which broke the RLS chain at `marks` INSERT — ~2 hours of misdirected debugging.

### Save-side error messages must surface real DB error code (2026-05-06)
Generic JS guesses obscure root cause. Log structured `{code, message, details, hint}` to console; surface diagnostic code suffix in user message. The day this rule was added, "no longer assigned to this class" hid an RLS 42501 rejection and cost ~2 hours.

### Schema-sensitive facts get verified by query, not by build-log re-read (2026-05-07)
Build log claims about schema state (table location, column type, row counts, FK relationships) cannot be trusted at face value. Always run an `information_schema` query against the live database before writing code that depends on schema facts. Two corrections were made on 2026-05-07 because of this — both cost 30+ minutes each.

### Re-verify backlog items against live state before working them (2026-05-08)
When picking up a backlog item, do NOT trust the description as written in CLAUDE.md or build logs. Re-verify against the live system first. Methods in priority order:
1. Direct query against live DB or live file (`sed`/`grep` on the actual code).
2. Fresh read of the relevant code section, not a paraphrase from a build log.
3. Most recent commit message for that area.

**Forbidden:** verifying by re-reading the build log entry that originally captured the item — that's circular verification and doesn't catch drift between capture-time and now.

Five Pre-Wave-1 items had partially-misleading descriptions caught only via re-verification (#2, #6, #9, #12, #16). Without this rule, all five would have been worked from incorrect designs.

### RLS audit before wiring agents (2026-05-12)
Run the full admin_team coverage audit before wiring any agent in AgentEdge Unified. Do not discover gaps one at a time. Two silent landmines hit on the same sweep (B-30, B-33) — both would have been caught upfront by the coverage query.

### Credential hygiene
Never echo real credential values in diffs. Store in named config objects (`AGENTEDGE_CONFIG`), never loose constants. Never commit real credentials to repo (see B-37 — still open in `AgentEdge_Unified` repo).

## Architectural Decisions (LOCKED — do not re-litigate)

- **Schema-per-business, not row-per-business.** Each pilot business gets its own schema. Bug isolation, DPDP right-to-erasure simplicity.
- **Universal field naming:** `business_id`, not `school_id`, for cross-vertical universality.
- **Two-layer agent naming:** DB stores Pulse names; UI shows industry names.
- **Single `parent_id` per student.** Mother and father share one parent ID per child. Many-to-many promotion deferred to post-launch.
- **Dedicated tables for high-frequency operational data** (attendance, marks, homework, etc.). Universal `events` table still exists for generic activity.
- **Mumbai region (ap-south-1) Supabase.** Set before project creation. Non-negotiable.
- **Layer 3 (`ae_intelligence`) is the moat.** Anonymised aggregates only. Never exposed to clients.
- **Agents must work with incomplete data.** Indian SME owners give 60–70% of truth initially. If agents break with partial data, they never reach Trust Stage 2.
- **Sales motion:** Demo on phone → pilot agreement → Excel data template → portal live within one week → conversion at day 30.
- **Emotional hook vs. business case:** 3-minute demo leads with Telugu AI tutor (emotional hook for parents/students). AgentEdge intelligence agents are the business case for the school owner.
- **One feature branch per stage.** `stage-N-short-description` naming.
- **Plan-then-diff-then-write discipline.** Web Claude plans + drafts; Claude Code applies + tests. Never compress this loop.
- **Stage 4 patterns to carry forward:** 7-field minimal upsert (send only what we control, let DB defaults handle the rest); leave-guard dialog via `useRef` (not lifted state); resolve teacher `entities.id` once on tab mount; class+section filter on every query.
- **`tools/core/` is a pending Python initiative, NOT a SQL migration.** Intended as a shared library (`schema.py`, `emitters.py`, `validators.py`, `output.py`) for mock data generation + future client data importers. Will live in a `tools/` folder when built, not `sql/`. Status: scoped, not implemented.

## Tools & Environment

- **Repo:** `github.com/Agentedge/School_Portal` (private)
- **Working directory:** `~/agentedge/School_Portal/` on Windows + WSL2 + Ubuntu 24
- **Node.js:** v24.15.0
- **Claude Code:** v2.1.138 in WSL Ubuntu
- **Supabase:** Mumbai (ap-south-1). Project `Agentedge's-Dev`. Free tier (S-1 upgrade pending).
- **Vercel:** Canonical deployment. Auto-deploys from GitHub `main`. Project: `school-portal`.
- **`gh` CLI:** Installed and authenticated. `gh pr create --base main --fill` for PRs.
- **Local dev:** `python3 -m http.server 8000` from repo root. Never `file://`.
- **WSL Supabase quirk:** WSL2 cannot route IPv6. Use Session Pooler endpoint (`aws-1`, not `aws-0`) for `pg_dump` and direct Postgres connections.
- **VS Code in WSL:** the `code` command is not available — use `nano` for in-terminal edits.
- **Backup:** OneDrive `agentedge backup/`. **Backup is NOT the repo.** Never edit code in OneDrive — only in `~/agentedge/School_Portal/`. Backup is downstream of repo.
- **DPDP Act 2023:** key legal constraint, especially for children's data in the school vertical.
- **SCERT Telangana syllabus:** content constraint defining the serviceable school market.

## Next Task

**Immediate (today):** Verify Stage 6 production deploy. Visit production URL, log in as `teacher1.test`, navigate Admin → Homework, confirm "+ New Homework" button is visible. No console errors. Smoking-gun proof Stage 6 is live.

**Highest-leverage single move (this week):** Lawyer email — DPA + Privacy Notice drafting. Gates Wave 1 migration. Has been parked >16 days; cost of further delay is direct cost on the June 8 timeline.

**Next build move (after non-technical unblockers):** TBD between Parent/Student homework views (B-43) for Pathshala, AgentEdge Unified polish (login form, credentials hygiene, deployment protection — see backlog B-24, B-27, B-37), or other Pre-Wave-1 cleanup. Pick after lawyer email is sent and Stephen has committed a data date.
