// Stage 19: Analytics. Counts beside every percentage, actions for the principal, students never ranked.
const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Change password'));
const HOUSES=src.slice(src.indexOf('const HOUSES = {'), src.indexOf('const font '));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const gap=src.slice(src.indexOf('const GAP_STATUS'), src.indexOf('function gapCodesText'));
const day=src.slice(src.indexOf('// ─── Day screens'), src.indexOf('// ─── Study / Learn Screen'));
const code=babel.transformSync(ui.replace(HOUSES,'')+HOUSES+err+gap+day+'\nmodule.exports={AnalyticsScreen,anOf,anTeacherTasks};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function load(db){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','navigator','localStorage','setTimeout','clearTimeout',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,dom.window.navigator,dom.window.localStorage,setTimeout,clearTimeout); return mod.exports; }
function makeDb(rpc){ const calls=[]; return { calls, rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); } }; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
async function mount(db,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el);
  await act(async()=>{ root.render(React.createElement(M.AnalyticsScreen,props)); }); await wait(); return {el,M}; }
const click=async(el,t)=>{ const b=[...el.querySelectorAll('button')].find(x=>x.textContent.includes(t)); assert.ok(b,'no button '+t); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const T=(o)=>Object.assign({teacher_id:'t1',name:'Akash Babu',has_login:true,last_sign_in:new Date().toISOString(),days_active:5,screen_opens:40,ai:{'sakha-brief':3},subject_lines:4,timetable_slots:20,
  att_expected:20,att_done:15,homework:2,rec_total:3,rec_confirmed:2,rec_to_review:1,papers_set:1,sheets_expected:25,sheets_done:25,gaps_ready:2,gaps_decided:3},o);
(async()=>{
  // 1. Principal: totals with counts, who to talk to, a row per teacher that opens.
  const rows=[T({}), T({teacher_id:'t2',name:'Manjula',has_login:false,last_sign_in:null,days_active:0,screen_opens:0,ai:{},timetable_slots:0,att_expected:0,att_done:0,homework:0,rec_total:0,rec_confirmed:0,rec_to_review:0,papers_set:0,sheets_expected:0,sheets_done:0,gaps_ready:0,gaps_decided:0}),
    T({teacher_id:'t3',name:'Sujatha',days_active:0,last_sign_in:null,timetable_slots:0,att_expected:0,att_done:4,sheets_expected:20,sheets_done:5,gaps_ready:0,gaps_decided:0,rec_to_review:0,ai:{}})];
  const series=[{day:'2026-12-09',active_teachers:1,attendance_periods:6,ai_uses:1},{day:'2026-12-10',active_teachers:0,attendance_periods:0,ai_uses:0},{day:'2026-12-11',active_teachers:2,attendance_periods:9,ai_uses:2}];
  let db=makeDb({ analytics_teachers:(a)=>({from:'2026-12-05',to:'2026-12-11',days:a.p_days,own_only:false,rows,series}),
    staff_class_sections:()=>[{class:'9',section:'A'},{class:'9',section:'B'}],
    analytics_teacher_progress:()=>[{teacher_id:'t1',class:'9',section:'A',subject:'Mathematics',papers:2,exams:[{date:'2026-11-01',exam:'Class Test',score:50,max:100},{date:'2026-12-01',exam:'Unit Test 2',score:75,max:100}],live:7,closed:3,opened_30:4,closed_30:2,days_to_close:6},
      {teacher_id:'t1',class:'9',section:'B',subject:'Mathematics',papers:0,exams:null,live:0,closed:0,opened_30:0,closed_30:0,days_to_close:null},{teacher_id:'t3',class:'10',section:'A',subject:'Mathematics',papers:0,exams:null,live:0,closed:0,opened_30:0,closed_30:0,days_to_close:null}],
    analytics_students:()=>({class:'9',section:'A',all_subjects:true,students:[
        {student_id:'s1',name:'Asha Rao',roll_number:'1',attendance:{periods:40,present:36},exams:{n:2,score:38,max:50},gaps:{open:1,practising:1,ready:0,closed:2,reopened:1},quizzes:{taken:3,passed:2,last:new Date().toISOString()},app:{days:4,tutor:2},last_sign_in:'2026-12-10T05:00:00Z'},
        {student_id:'s2',name:'Bala K',roll_number:'2',attendance:{periods:0,present:0},exams:{n:0,score:0,max:0},gaps:{open:0,practising:0,ready:0,closed:0,reopened:0},quizzes:{taken:0,passed:0,last:null},app:{days:0,tutor:0},last_sign_in:null}],
      topics:[{topic:'Division algorithm',subject:'Mathematics',live:7,closed:2},{topic:'Old',subject:'Mathematics',live:0,closed:3}],mistakes:[{code:'CE',meaning:'Calculation slip',n:12}]}),
    analytics_school:()=>({days:30,classes:[{class:'9',section:'A',students:25,signed_in:10,attendance:{periods:100,present:90},exams:{n:50,score:300,max:500},gaps:{open:5,practising:2,ready:1,closed:4},quizzes:{taken:12,passed:7,students:6}}],
      ai:[{role:'Student',name:'tutor',uses:14,people:6}],app:[{role:'Teacher',people:12,screen_opens:300}],gap_flow:{opened:10,reopened:2,ready:3,closed:4},bank_short:9}) });
  const tap=async(el,sel,n)=>{ const b=el.querySelectorAll(sel)[n||0]; assert.ok(b,'nothing matches '+sel); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
  const tile=(el,name)=>{ const x=el.querySelector('[data-tile="'+name+'"]'); assert.ok(x,'no tile '+name); return x.textContent; };
  const has=(t,xs)=>{ for (const x of xs) assert.ok(t.includes(x),'missing '+x+'\n'+t); };
  let v=await mount(db,{role:'Principal',assignments:[]}); let t=v.el.textContent;
  assert.deepEqual(db.calls.find(c=>c[0]==='analytics_teachers'),['analytics_teachers',{p_days:7}]);
  // Stage 27: four numbers first, each with its counts; tapping one charts it teacher by teacher.
  assert.equal(tile(v.el,'an-open'),'1 of 2opened the appteachers with a login');
  assert.equal(tile(v.el,'an-att'),'75%attendance marked15 of 20 periods');
  assert.equal(tile(v.el,'an-sheets'),'67%answer sheets marked30 of 45 sheets');
  assert.equal(tile(v.el,'an-wait'),'2gaps waiting for teachersready to close');
  has(t,['Attendance periods marked','By teacher, in name order. This is not a ranking.','Attendance periods marked, by day','Akash Babu15 of 20','Manjula0 · no timetable','Sujatha4 · no timetable',
    'Who to talk to · 6','Akash Babu2 learning gaps ready to close, waiting for her','Akash Babu1 recording(s) waiting for her review','Manjulahas no login yet','Sujathadid not open the app in these 7 days (last sign-in never)','Show all 6']);
  assert.ok(!t.includes('15 answer sheet(s) not marked yet'),'a long list shows its first four');
  await click(v.el,'Show all 6'); has(v.el.textContent,['Sujatha15 answer sheet(s) not marked yet','Sujathahas not set her timetable']);
  assert.equal(v.el.querySelectorAll('svg rect').length,3,'one day chart, three days');
  await tap(v.el,'[data-tile="an-open"]'); t=v.el.textContent;
  has(t,['Days the app was opened','Teachers who opened the app, by day','Akash Babu5 of 7 days','Manjulano login yet','Sujatha0 of 7 days']);
  await tap(v.el,'[data-tile="an-wait"]'); assert.equal(v.el.querySelectorAll('svg rect').length,0,'no day chart for a number that has none'); has(v.el.textContent,['Akash Babu2 waiting']);
  await tap(v.el,'[data-view-as="list"]'); has(v.el.textContent,['Last sign-in today · tasks 43 of 50 (86%) · AI 3','No login yet · nothing due · AI 0']);
  // a teacher opens from any row: first whether the teaching works, then the work done in the app
  await tap(v.el,'[data-row="t1"]'); t=v.el.textContent;
  assert.deepEqual(db.calls[db.calls.length-1],['teacher_profile',{p_teacher:'t1'}]);
  has(t,['Akash Babu','Last sign-in today','Is the teaching working?','Nothing to show yet.']); assert.ok(!t.includes('Who to talk to'),'the teacher page replaces the list');
  await click(v.el,'Work in the app'); t=v.el.textContent;
  assert.equal(tile(v.el,'td-tasks'),'86%tasks done43 of 50 due'); assert.equal(tile(v.el,'td-days'),'5 of 7days the app was opened40 screens opened'); assert.equal(tile(v.el,'td-wait'),'2gaps waiting for her3 decided');
  has(t,['Progress of her classes','9A · Mathematics','class average 50% → 75% over 2 exams · 3 of 10 gaps fixed, about 6 day(s) each · last 30 days: 4 opened, 2 fixed','9B · Mathematicsno exam marks yet · no learning gaps opened']);
  assert.ok(!t.includes('10A · Mathematics'),'another teacher\'s line is not shown under Akash'); assert.ok(!t.includes('Classes recorded3'),'every count is one tap away');
  await click(v.el,'All numbers');
  has(v.el.textContent,['Attendance periods marked15 of 20 (75%)','Classes recorded3 · 2 confirmed','AI usedTalking points 3','Days the app was opened5 of 7 (71%)','Learning gaps decided3']);
  await click(v.el,'All teachers'); assert.ok(v.el.textContent.includes('Who to talk to'));
  await click(v.el,'30 days'); assert.deepEqual(db.calls[db.calls.length-1],['analytics_teachers',{p_days:30}]);
  console.log('1 ok  teacher analytics: four numbers with counts, a chart per number, list view, who to talk to, a page per teacher');

  // 2. Student analytics: by roll number, no rank, class numbers, topics and mistakes.
  await click(v.el,'Students'); t=v.el.textContent;
  assert.equal(tile(v.el,'st-att'),'90%present, last 30 days36 of 40 periods'); assert.equal(tile(v.el,'st-exam'),'76%class average in exams38 of 50 marks'); assert.equal(tile(v.el,'st-gaps'),'2topics to fix0 ready to close');
  has(t,['Student analytics · Class 9A · 2 students','Exam marks','1 · Asha Rao38 of 50 (76%)','2 · Bala KNo marks yet','Division algorithm7 open · 2 closedMathematics','Calculation slip12 times','To practise 1','Closed 2']);
  assert.ok(!/rank/i.test(t) && t.indexOf('Asha Rao')<t.indexOf('Bala K') && !t.includes('Old'),'no ranks; roll order; only topics with open gaps');
  await tap(v.el,'[data-tile="st-gaps"]'); has(v.el.textContent,['Topics to fix','1 · Asha Rao2 to fix','2 · Bala K0 to fix']);
  await tap(v.el,'[data-view-as="list"]'); t=v.el.textContent;
  has(t,['Present 36 of 40 (90%) · exams 38 of 50 (76%) in 2 exams','1 to practise · 1 practising · 0 ready · 2 closed · 1 reopened','Quizzes 3 taken, 2 passed, last today · app on 4 days · AI tutor 2','Attendance not marked · No marks yet','No learning gaps','Never signed in']);
  assert.equal(v.el.querySelectorAll('[data-an-students="list"] [data-row]').length,2,'every student is a row that opens');
  await click(v.el,'School'); t=v.el.textContent;
  assert.equal(tile(v.el,'sc-opened'),'12learning gaps opened2 of them reopened'); assert.equal(tile(v.el,'sc-bank'),'9topics short of practice questions'); assert.equal(tile(v.el,'sc-app-Teacher'),'12Teachers opened the app300 screens');
  has(t,['School view · last 30 days','Class 9A8 to fix','AI use · 14 uses']);
  await click(v.el,'Marks'); has(v.el.textContent,['Class 9A60% class average']);
  await tap(v.el,'[data-view-as="list"]'); has(v.el.textContent,['Class 9A · 25 students','Signed in 10 of 25 (40%) · present 90 of 100 (90%)','Class average 300 of 500 (60%) marks · quizzes 12 taken by 6 students']);
  await click(v.el,'AI use'); has(v.el.textContent,['AI tutor · Students14 uses by 6']);
  console.log('2 ok  student analytics and school view');

  // 3. A teacher sees only her own numbers and her own classes.
  db=makeDb({ analytics_teachers:()=>({days:7,own_only:true,rows:[T({})],series:null}), analytics_students:(a)=>({class:a.p_class,section:a.p_section,all_subjects:false,students:[],topics:[],mistakes:[]}) });
  v=await mount(db,{role:'Teacher',assignments:[{class:'9',section:'A'},{class:'10',section:'A'}]}); t=v.el.textContent;
  assert.ok(t.includes('My numbers · last 7 days') && t.includes('same numbers the principal sees') && !t.includes('Who to talk to') && !t.includes('School'));
  assert.equal(tile(v.el,'td-wait'),'2gaps waiting for you3 decided');
  await click(v.el,'Students');
  assert.deepEqual(db.calls[db.calls.length-1],['analytics_students',{p_class:'9',p_section:'A'}]);
  assert.ok(v.el.textContent.includes('for the subjects you teach') && !db.calls.some(c=>c[0]==='staff_class_sections'));
  assert.equal(v.M.anOf(0,0),'0 of 0'); assert.deepEqual(v.M.anTeacherTasks(T({att_done:99})),{exp:50,done:48});
  console.log('3 ok  a teacher sees her own numbers and her own classes only');

  // 4. Stage 25: the teacher profile on four outcomes. The principal opens any teacher from a list in name order; a teacher opens her own.
  const line=(o)=>Object.assign({class:'9',section:'A',subject:'Mathematics',students:30,papers:2,latest:{title:'HY',exam:'Half Yearly',date:'2027-01-06',sat:30},previous:{title:'UT2',exam:'Unit Test 2',date:'2026-10-12',sat:29},
    mistakes:[{code:'SE',meaning:'Sign error',latest:9,previous:11,both:7},{code:'CON',meaning:'Wrong concept or method',latest:4,previous:0,both:0}],habits:{live:6,confirm:2,closed:1},
    reteach:{retaught:9,retaught_closed:6,not_retaught:12,not_retaught_closed:3}},o);
  const P=(o)=>Object.assign({teacher:{id:'t1',name:'Akash Babu',has_login:true},own:false,
    lines:[line({}), line({class:'9',section:'B',papers:1,latest:{title:'UT2',exam:'Unit Test 2',date:'2026-10-12',sat:28},previous:null,mistakes:[],habits:{live:0,confirm:0,closed:0},reteach:{retaught:0,retaught_closed:0,not_retaught:0,not_retaught_closed:0}}),
      line({class:'10',section:'A',latest:{title:'HY',exam:'Half Yearly',date:'2027-01-07',sat:4},mistakes:[],habits:{live:0,confirm:0,closed:0},reteach:{retaught:1,retaught_closed:1,not_retaught:2,not_retaught_closed:0}})],
    retest:{evidence:{n:8,passed:5,failed:1,came_back:0,due:1,waiting:1},early:{n:4,passed:1,failed:2,came_back:1,due:0,waiting:0}},
    habit_decisions:{confirmed:3,kept_open:1,closed_early:0,timed:4,avg_days:2.5,max_days:6,waiting:2,oldest_days:5},
    summary:{lines:3,lines_two_exams:2,repeating:1,habits_live:8,retaught:10,retaught_closed:7,not_retaught:14,not_retaught_closed:3,closed_by_her:12,retests_passed:6,retests_failed:3,habits_waiting:2,habits_oldest_days:5,habit_avg_days:2.5,habits_timed:4}},o);
  const empty={lines:2,lines_two_exams:0,repeating:0,habits_live:0,retaught:0,retaught_closed:0,not_retaught:0,not_retaught_closed:0,closed_by_her:0,retests_passed:0,retests_failed:0,habits_waiting:0,habits_oldest_days:null,habit_avg_days:null,habits_timed:0};
  db=makeDb({ analytics_teachers:()=>({days:7,own_only:false,rows:[T({}),T({teacher_id:'t2',name:'Aruna',gaps_ready:0})],series:[]}),
    teacher_profile:(a)=>a.p_teacher==='t2'?P({teacher:{id:'t2',name:'Aruna',has_login:true},lines:[],summary:empty,retest:{evidence:{n:0},early:{n:0}},habit_decisions:{waiting:0,timed:0}}):P({}) });
  v=await mount(db,{role:'Principal'});
  assert.ok(![...v.el.querySelectorAll('button')].some(b=>b.textContent==='Teacher profiles'),'no separate list of profiles: a teacher opens from her row');
  assert.ok(v.el.textContent.indexOf('Akash Babu') < v.el.textContent.indexOf('Aruna') && v.el.textContent.includes('This is not a ranking'),'name order as the database gave it');
  await tap(v.el,'[data-bar="t1"]'); t=v.el.textContent;
  assert.deepEqual(db.calls[db.calls.length-1],['teacher_profile',{p_teacher:'t1'}]);
  assert.equal(tile(v.el,'tp-1'),'1mistake type repeating2 of 3 classes with two exams'); assert.equal(tile(v.el,'tp-2'),'70%fixed after teaching again7 of 10 gaps');
  assert.equal(tile(v.el,'tp-3'),'67%re-tests passed6 of 9 taken'); assert.equal(tile(v.el,'tp-4'),'2habits waiting for heroldest 5 days');
  has(t,['Akash Babu','small numbers say little','1. Mistakes her classes keep repeating','Class 9A · Mathematics','Unit Test 2 (12 Oct) and Half Yearly (6 Jan) · 30 of 30 students marked in the latest',
    'Sign error7 students in both exams11 before, 9 now','Habits: 6 open · 2 waiting for confirmation · 1 fixed','Class 9B · Mathematics','Needs two marked exams of this subject. 1 exam so far.',
    'The latest exam is still being marked, so these counts will change.','No kind of mistake repeated for the same students.']);
  assert.ok(!t.includes('Wrong concept or method'),'a mistake that did not repeat in the same students is not listed');
  assert.ok(!t.includes('The principal sees this same page') && !t.includes('2. After teaching a topic again'),'one measure at a time');
  await tap(v.el,'[data-tile="tp-2"]');
  has(v.el.textContent,['2. After teaching a topic again','Taught again, gap closed7 of 10 (70%)','Not taught again, gap closed3 of 14 (21%)','9A · Mathematics: taught again 6 of 9 (67%) · not taught again 3 of 12 (25%)','Counted from confirmed class recordings only.']);
  await tap(v.el,'[data-tile="tp-3"]');
  has(v.el.textContent,['3. Re-tests of the gaps she closed','Closed after the quizzes were passed: 8','re-test passed 5 · re-test not passed 1 · re-test due and not taken 1 · re-test not due yet 1','Closed early, without the quizzes: 4','re-test passed 1 · re-test not passed 2 · came back in an exam 1']);
  await tap(v.el,'[data-tile="tp-4"]');
  has(v.el.textContent,['4. Confirming habits','Waiting now2 habits, oldest 5 days','Confirmed as fixed3','Kept open1','average 2.5 days, longest 6 days, over 4 decisions']);
  await click(v.el,'All teachers'); await tap(v.el,'[data-bar="t2"]'); t=v.el.textContent;
  has(t,['Nothing to show yet. The profile fills in after two exams of a subject are marked.','No class and subject is given to this teacher yet.']); assert.equal(tile(v.el,'tp-1'),'–mistake types repeating0 of 2 classes with two exams');
  await tap(v.el,'[data-tile="tp-3"]'); has(v.el.textContent,['She has not closed a gap yet.']);
  await tap(v.el,'[data-tile="tp-4"]'); has(v.el.textContent,['Waiting nowNone','No decision yet']);
  // a teacher: her own page, her own wording, no list
  db=makeDb({ analytics_teachers:()=>({days:7,own_only:true,rows:[T({})],series:null}), teacher_profile:()=>P({own:true}), teacher_profiles:()=>({__err:{message:'Only the principal can open the list of teacher profiles',code:'42501'}}) });
  v=await mount(db,{role:'Teacher',assignments:[{class:'9',section:'A'}]});
  await click(v.el,'My profile'); t=v.el.textContent;
  assert.deepEqual(db.calls[db.calls.length-1],['teacher_profile',{p_teacher:null}]);
  has(t,['My profile','The principal sees this same page.','1. Mistakes your classes keep repeating']); assert.equal(tile(v.el,'tp-4'),'2habits waiting for youoldest 5 days');
  await tap(v.el,'[data-tile="tp-3"]'); has(v.el.textContent,['3. Re-tests of the gaps you closed']);
  assert.ok(!db.calls.some(c=>c[0]==='teacher_profiles') && !v.el.textContent.includes('All teachers'));
  await click(v.el,'My numbers'); await click(v.el,'Open my profile'); assert.ok(v.el.textContent.includes('1. Mistakes your classes keep repeating'));
  db=makeDb({ analytics_teachers:()=>({days:7,own_only:true,rows:[T({})],series:null}), teacher_profile:()=>({__err:{message:'A teacher can open only her own profile',code:'42501'}}) });
  v=await mount(db,{role:'Teacher',assignments:[]}); await click(v.el,'My profile'); assert.ok(v.el.textContent.includes('A teacher can open only her own profile'),'a refusal is shown');
  console.log('4 ok  teacher profile: opened from the teacher\'s row, four numbers and one measure at a time with counts, empty profile said plainly, a teacher sees only her own');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
