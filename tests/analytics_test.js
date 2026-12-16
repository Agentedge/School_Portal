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
  let v=await mount(db,{role:'Principal',assignments:[]}); let t=v.el.textContent;
  assert.deepEqual(db.calls.find(c=>c[0]==='analytics_teachers'),['analytics_teachers',{p_days:7}]);
  for (const x of ['Teacher analytics · last 7 days','Teachers who opened the app1 of 2 (50%) with a login','Attendance periods marked15 of 20 (75%)','Answer sheets marked30 of 45 (67%)','Learning gaps waiting for teachers2',
    'Who to talk to','Manjula has no login yet','Sujatha did not open the app in these 7 days (last sign-in never)','Akash Babu 2 learning gaps ready to close, waiting for her','Sujatha 15 answer sheet(s) not marked yet','Akash Babu 1 recording(s) waiting for her review','Sujatha has not set her timetable',
    'tasks 43 of 50 (86%)','Teachers who opened the app, by day']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  assert.equal(v.el.querySelectorAll('svg rect').length,6,'two day charts, three days each');
  await click(v.el,'Akash Babu'); t=v.el.textContent;
  for (const x of ['Attendance periods marked15 of 20 (75%)','Classes recorded3 · 2 confirmed','AI usedTalking points 3','Days the app was opened5 of 7 (71%)','Learning gaps decided3',
    'Progress of her classes','9A · Mathematics','class average 50% → 75% over 2 exams · 3 of 10 gaps fixed, about 6 day(s) each · last 30 days: 4 opened, 2 fixed','9B · Mathematicsno exam marks yet · no learning gaps opened']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  assert.ok(!t.includes('10A · Mathematics'),'another teacher\'s line is not shown under Akash');
  await click(v.el,'Last 30 days'); assert.deepEqual(db.calls[db.calls.length-1],['analytics_teachers',{p_days:30}]);
  console.log('1 ok  teacher analytics: counts beside percentages, who to talk to, day charts, detail per teacher');

  // 2. Student analytics: by roll number, no rank, class numbers, topics and mistakes.
  await click(v.el,'Student analytics'); t=v.el.textContent;
  for (const x of ['Student analytics · Class 9A','Class average in exams38 of 50 (76%) marks','Attendance, last 30 days36 of 40 (90%) periods','Mathematics · Division algorithm7 open · 2 closed','Calculation slip12 times',
    '1 · Asha Rao','Learning gaps1 to practise · 1 practising · 0 ready · 2 closed · 1 reopened','Practice quizzes3 taken · 2 passed · last today','opened on 4 days · AI tutor 2','2 · Bala K','Never signed in','No marks yet']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  assert.ok(!/rank/i.test(t) && t.indexOf('Asha Rao')<t.indexOf('Bala K') && !t.includes('Mathematics · Old'),'no ranks; roll order; only topics with open gaps');
  await click(v.el,'School'); t=v.el.textContent;
  for (const x of ['School view · last 30 days','Learning gaps opened12','Topics short of practice questions9','AI tutor · Students14 uses by 6','Class 9A · 25 students','Students who signed in10 of 25 (40%)','Class average in exams300 of 500 (60%) marks']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  console.log('2 ok  student analytics and school view');

  // 3. A teacher sees only her own numbers and her own classes.
  db=makeDb({ analytics_teachers:()=>({days:7,own_only:true,rows:[T({})],series:null}), analytics_students:(a)=>({class:a.p_class,section:a.p_section,all_subjects:false,students:[],topics:[],mistakes:[]}) });
  v=await mount(db,{role:'Teacher',assignments:[{class:'9',section:'A'},{class:'10',section:'A'}]}); t=v.el.textContent;
  assert.ok(t.includes('My numbers · last 7 days') && t.includes('same numbers the principal sees') && !t.includes('Who to talk to') && !t.includes('School'));
  await click(v.el,'Student analytics');
  assert.deepEqual(db.calls[db.calls.length-1],['analytics_students',{p_class:'9',p_section:'A'}]);
  assert.ok(v.el.textContent.includes('for the subjects you teach') && !db.calls.some(c=>c[0]==='staff_class_sections'));
  assert.equal(v.M.anOf(0,0),'0 of 0'); assert.deepEqual(v.M.anTeacherTasks(T({att_done:99})),{exp:50,done:48});
  console.log('3 ok  a teacher sees her own numbers and her own classes only');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
