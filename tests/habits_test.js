// Stage 24: mistake habits, the mistake profile, exam skills, the re-test of a closed gap, how to re-teach.
const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Login'));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const fmt=src.slice(src.indexOf('function examFmtDate'), src.indexOf('function examTotal'));
const fam=src.slice(src.indexOf('// ─── Learning gaps and practice'), src.indexOf('// ─── Houses and events'));
const staff=src.slice(src.indexOf('// ─── Learning gaps (staff)'), src.indexOf('function AdminPanel({ assignment'));
const btn=src.slice(src.indexOf('function BigBtn'), src.indexOf('// Notes: black outline'));
const code=babel.transformSync('const HOUSES={};\n'+ui+err+fmt+btn+fam+staff+'\nmodule.exports={FamilyGaps,FamilyHabits,MistakeProfile,GapsTab,skillFlags,habitProgress};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function load(db){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,setTimeout,clearTimeout); return mod.exports; }
function makeDb(rpc){ const calls=[]; return { calls, rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); } }; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
async function mount(db,name,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(M[name],Object.assign({showToast:m=>toasts.push(m)},props))); }); await wait(); return {el,toasts}; }
const click=async(el,t,n)=>{ const b=[...el.querySelectorAll('button')].filter(x=>x.textContent.includes(t))[n||0]; assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|')); await act(async()=>{ b.click(); }); await wait(); };
const type=async(i,v)=>{ await act(async()=>{ Object.getOwnPropertyDescriptor(dom.window.HTMLInputElement.prototype,'value').set.call(i,v); i.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
const has=(t,list)=>{ for (const x of list) assert.ok(t.includes(x),'missing "'+x+'" in: '+t.slice(0,1500)); };

const ex=(n1,n2,n3)=>[{paper_id:'p1',title:'UT1',exam:'Unit Test 1',date:'2026-08-10',class:'9',questions:8,n:n1},{paper_id:'p2',title:'UT2',exam:'Unit Test 2',date:'2026-10-12',class:'9',questions:8,n:n2}]
  .concat(n3===undefined?[]:[{paper_id:'p3',title:'HY',exam:'Half Yearly',date:'2027-01-06',class:'9',questions:10,n:n3}]);
const habit=(o)=>Object.assign({id:'h1',student_id:'s1',subject:'Mathematics',code:'SE',meaning:'Sign error',example:'17 - 5 = 22',families:['Computational'],status:'open',opened_at:'2026-10-14T05:00:00Z',
  opened_class:'9',opened_year:'2026-27',last_seen_on:'2026-10-12',reopened_count:0,exams:ex(2,1),clean:null,attempts:0,passes:0,last_percent:null,bank:6},o);
const skills=(o)=>Object.assign({papers:3,questions:26,not_attempted:{questions:3,papers:3,last_two:true,last_two_questions:2},incomplete:{questions:0,papers:0,last_two:false,last_two_questions:0},
  long:{n:6,score:9,max:24},short:{n:12,score:16,max:20},types:[{type:'mcq',n:6,score:6,max:6},{type:'written',n:17,score:17,max:40},{type:'fill',n:3,score:2,max:3}],reasons:[{reason:'Ran out of time',n:2}]},o);
const profile=(o)=>Object.assign({whole:true,pass_percent:80,passes_needed:2,student:{id:'s1',name:'Asha Rao',class:'9',section:'A'},
  exams:[{paper_id:'p0',subject:'Mathematics',exam:'Annual',date:'2026-03-20',title:'Annual',class:'8',section:'A',year:'2025-26',questions:10,lost:3,score:30,max:40},
    {paper_id:'p1',subject:'Mathematics',exam:'Unit Test 1',date:'2026-08-10',title:'UT1',class:'9',section:'A',year:'2026-27',questions:8,lost:3,score:14,max:20},
    {paper_id:'p2',subject:'Mathematics',exam:'Unit Test 2',date:'2026-10-12',title:'UT2',class:'9',section:'A',year:'2026-27',questions:8,lost:2,score:16,max:20},
    {paper_id:'s2',subject:'Physical Science',exam:'Unit Test 2',date:'2026-10-13',title:'UT2 PS',class:'9',section:'A',year:'2026-27',questions:8,lost:1,score:18,max:20}],
  types:[{subject:'Mathematics',code:'SE',meaning:'Sign error',families:['Computational'],total:4,papers:3,by_paper:{p0:1,p1:2,p2:1},habit:'open'},
    {subject:'Mathematics',code:'CON',meaning:'Wrong concept or method',families:['Conceptual'],total:1,papers:1,by_paper:{p1:1},habit:null},
    {subject:'Physical Science',code:'CALC',meaning:'Calculation error',families:['Computational'],total:1,papers:1,by_paper:{s2:1},habit:null}],
  families:[{family:'Computational',total:5,subjects:[{subject:'Mathematics',n:4},{subject:'Physical Science',n:1}]},{family:'Conceptual',total:1,subjects:[{subject:'Mathematics',n:1}]}],
  habits:[habit({})],skills:skills({})},o);
const qs=[1,2,3].map(i=>({id:'q'+i,text:'Question '+i,hint:null,options:['A','B'].map(l=>({label:l,text:'Option '+l+i}))}));

(async()=>{
  // 1. The wording of exam skills comes from the counts.
  let M=load(makeDb({}));
  let f=M.skillFlags(skills({}));
  assert.deepEqual(f.map(x=>x.key),['nil','long','type']);
  has(f[0].text,['Left 2 questions unanswered across the last two exams']);
  has(f[1].text,['Scores 38% on long questions (4 marks or more) and 80% on short ones']);
  has(f[2].text,['Scores 43% on written questions and 100% on multiple choice questions']);
  assert.deepEqual(M.skillFlags(skills({not_attempted:{last_two:false},long:{n:3,score:0,max:12},types:[{type:'written',n:20,score:10,max:20}]})),[],'too little evidence, no flag');
  assert.deepEqual(M.skillFlags(null),[]);
  has(M.habitProgress(habit({status:'confirm',clean:{exam:'Half Yearly',date:'2027-01-06'}}),2),['No such mistake in Half Yearly (6 Jan). Waiting for the teacher to confirm.']);
  has(M.habitProgress(habit({status:'ready',passes:2}),2),['Practice done: 2 of 2 quizzes passed. The next exam will show whether the habit is gone.']);
  console.log('1 ok  exam-skill lines carry their counts; thin evidence raises nothing');

  // 2. Student home: the habit, its exams, practice, and the way into the profile.
  let submitted=null, opened=0;
  let db=makeDb({ mistake_profile:()=>profile({}), habit_quiz_start:()=>({available:true,attempt_id:'a9',pass_percent:80,questions:qs}),
    habit_quiz_submit:(a)=>{ submitted=a; return {correct:3,total:3,percent:100,passed:true,pass_percent:80,passes:2,needed:2,status:'ready',review:[]}; } });
  let v=await mount(db,'FamilyHabits',{studentId:'s1',role:'Student',onOpenProfile:()=>{ opened++; }}); let t=v.el.textContent;
  has(t,['Mistake habits','1 to fix','Mathematics · Sign error','For example: 17 - 5 = 22','Unit Test 1','Unit Test 2','No practice quiz taken yet','Most marks lost to','Sign error4 questions','3 exam skills to work on']);
  assert.deepEqual(db.calls[0],['mistake_profile',{p_student:'s1'}]);
  assert.equal(v.el.querySelectorAll('[data-habit-exams] > div').length,2,'one square per exam of the subject');
  await click(v.el,'Practise this mistake'); has(v.el.textContent,['Practice quiz','Mathematics · Sign error','Question 1 of 3']);
  assert.deepEqual(db.calls.find(c=>c[0]==='habit_quiz_start'),['habit_quiz_start',{p_habit_id:'h1'}]);
  await click(v.el,'A. Option A1'); await click(v.el,'Next'); await click(v.el,'A. Option A2'); await click(v.el,'Next'); await click(v.el,'A. Option A3'); await click(v.el,'Finish quiz');
  assert.deepEqual(submitted,{p_attempt_id:'a9',p_answers:{q1:'A',q2:'A',q3:'A'}});
  has(v.el.textContent,['3 of 3 correct · 100%','The practice is done. The next exam will show whether the habit is gone.']);
  v=await mount(db,'FamilyHabits',{studentId:'s1',role:'Student',onOpenProfile:()=>{ opened++; }});
  await click(v.el,'Open the full mistake profile'); assert.equal(opened,1);
  // parent: no quiz; no questions in the bank: said plainly; no exams yet: no card
  v=await mount(db,'FamilyHabits',{studentId:'s1',role:'Parent',onOpenProfile:()=>{}});
  assert.ok(![...v.el.querySelectorAll('button')].some(b=>b.textContent.includes('Practise')) && v.el.textContent.includes("taken from the student's own login"));
  db=makeDb({ mistake_profile:()=>profile({habits:[habit({bank:0})]}) });
  v=await mount(db,'FamilyHabits',{studentId:'s1',role:'Student',onOpenProfile:()=>{}});
  has(v.el.textContent,['Practice questions for this mistake are not ready yet. The habit is still tracked in every exam.']);
  db=makeDb({ mistake_profile:()=>profile({habits:[]}) });
  v=await mount(db,'FamilyHabits',{studentId:'s1',role:'Student',onOpenProfile:()=>{}}); has(v.el.textContent,['No mistake has repeated in two exams in a row.']);
  db=makeDb({ mistake_profile:()=>profile({exams:[],types:[],habits:[],families:[]}) });
  v=await mount(db,'FamilyHabits',{studentId:'s1',role:'Student',onOpenProfile:()=>{}}); assert.equal(v.el.textContent,'','no marked exam, no card');
  console.log('2 ok  student: habit with one square per exam, practice quiz, open the profile; parent cannot practise; honest when empty');

  // 3. The profile screen: exam by exam, class after class, across subjects, exam skills; the teacher decides.
  const done=[]; let backs=0;
  db=makeDb({ mistake_profile:()=>profile({habits:[habit({status:'confirm',exams:ex(2,1,0),clean:{title:'HY',exam:'Half Yearly',date:'2027-01-06'},can_decide:true,days_waiting:1}),
      habit({id:'h2',code:'CON',meaning:'Wrong concept or method',status:'open',can_decide:true})]}),
    habit_decide:(a)=>{ done.push(a); if(a.p_habit_id==='h2'&&!a.p_reason) return {__err:{message:'No exam has come back clean of this mistake yet. Write why you are closing it',code:'22023'}}; return null; } });
  v=await mount(db,'MistakeProfile',{studentId:'s1',role:'Teacher',onBack:()=>{ backs++; }}); t=v.el.textContent;
  // Stage 27: three numbers, then one part at a time. Habits opens first.
  has(t,['Mistake profile','Asha Rao · Class 9A','4 exams so far, from 20 Mar','2habits to fix','4Sign errorquestions, the most','3exam skills to work on',
    'Habits','Clean in the last exam','No such mistake in Half Yearly (6 Jan). Waiting for the teacher to confirm.']);
  assert.ok(!t.includes('mistakes, exam by exam') && !t.includes('Across subjects') && !t.includes('Not attempted: 3 questions'),'the other parts wait for a tap');
  await click(v.el,'By exam');
  has(v.el.textContent,['Mathematics: mistakes, exam by exam','Class 8 · 2025-26','Class 9 · 2026-27','Annual','Questions that lost marks','3 of 10','Physical Science: mistakes, exam by exam']);
  const grid=v.el.querySelector('[data-mistake-grid="Mathematics"]');
  assert.equal(grid.querySelectorAll('thead th').length,5,'mistake + three exams + all');
  assert.deepEqual([...grid.querySelectorAll('tbody tr')[0].querySelectorAll('td')].map(c=>c.textContent),['Sign errorHabit','1','2','1','4']);
  assert.deepEqual([...grid.querySelectorAll('tbody tr')[1].querySelectorAll('td')].map(c=>c.textContent),['Wrong concept or method','·','1','·','1']);
  await click(v.el,'Across'); has(v.el.textContent,['Across subjects','Calculation · in 2 subjects','5 questions','Mathematics 4 · Physical Science 1','Concept']);
  await click(v.el,'Exam skills'); has(v.el.textContent,['Exam skills','Left 2 questions unanswered across the last two exams',
    'Not attempted: 3 questions in 3 of 3 exams','Long questions (4 marks or more): 9 of 24 marks (38%)','Reasons given for not attempting: Ran out of time (2)']);
  await click(v.el,'Habits');
  await click(v.el,'Confirm it is fixed'); await click(v.el,'Close the habit now');
  assert.deepEqual(done[0],{p_habit_id:'h1',p_action:'close',p_reason:null}); assert.equal(v.toasts[0],'Habit closed');
  await click(v.el,'Keep open'); await type(v.el.querySelector('input'),'One clean test is not enough'); await click(v.el,'Keep it open');
  assert.deepEqual(done[1],{p_habit_id:'h1',p_action:'keep_open',p_reason:'One clean test is not enough'});
  await click(v.el,'Close without a clean exam'); await click(v.el,'Close the habit now');
  has(v.el.textContent,['Write why you are closing it']);
  await click(v.el,'Back'); assert.equal(backs,1);
  // a family sees the same profile and no decision buttons; a subject teacher is told the profile is partial
  db=makeDb({ mistake_profile:()=>profile({}) });
  v=await mount(db,'MistakeProfile',{studentId:'s1',role:'Parent',onBack:()=>{}});
  assert.ok(![...v.el.querySelectorAll('button')].some(b=>/Confirm|Close without|Keep open/.test(b.textContent)),'no decisions for a parent');
  db=makeDb({ mistake_profile:()=>profile({whole:false}) });
  v=await mount(db,'MistakeProfile',{studentId:'s1',role:'Teacher',onBack:()=>{}}); has(v.el.textContent,['Shown for the subjects you teach this class.']);
  db=makeDb({ mistake_profile:()=>({__err:{message:'You cannot open this student\'s mistake profile',code:'42501'}}) });
  v=await mount(db,'MistakeProfile',{studentId:'zz',role:'Teacher',onBack:()=>{}}); has(v.el.textContent,['You cannot open this student']);
  console.log('3 ok  profile: grid by exam and class, families across subjects, exam skills; teacher confirms, keeps open, early close needs a reason');

  // 4. Re-test of a closed gap on the family card.
  const gap=(o)=>Object.assign({id:'g1',student_id:'s1',subject:'Mathematics',topic:'Division algorithm',chapter_no:1,chapter_name:'Real Numbers',codes:[{code:'CE',meaning:'Calculation slip'}],status:'closed',
    opened_at:'2026-12-01T05:00:00Z',closed_at:'2026-12-10T05:00:00Z',needs_reason:false,attempts:2,passes:2,last_percent:100,bank:8,retest_due_on:'2026-12-31',retest_at:null,retest_result:null,retest_due:true,homework:[]},o);
  let gaps=[gap({}), gap({id:'g2',topic:'HCF',retest_due:false,retest_due_on:'2027-01-20'}), gap({id:'g3',topic:'LCM',retest_due:false,retest_at:'2026-12-20T05:00:00Z',retest_result:'passed',retest_percent:100}),
    gap({id:'g4',topic:'Surds',status:'open',retest_due:false,retest_at:'2026-12-21T05:00:00Z',retest_result:'failed',retest_percent:40,attempts:0,passes:0,homework:[{title:'Surds worksheet',status:'Not Submitted'}]})];
  db=makeDb({ family_gaps:()=>({passes_needed:2,pass_percent:80,retest_weeks:3,reasons:[],children:{s1:gaps}}),
    gap_quiz_start:()=>({available:true,retest:true,attempt_id:'r1',pass_percent:80,questions:qs}),
    gap_quiz_submit:()=>({correct:1,total:3,percent:33,passed:false,pass_percent:80,passes:0,needed:2,status:'open',retest:true,review:[]}) });
  v=await mount(db,'FamilyGaps',{studentId:'s1',role:'Student'}); t=v.el.textContent;
  has(t,['3 weeks after it is closed there is one re-test.','Re-test due','One short quiz to check this has stayed fixed. If it is not passed, the topic opens again.','Re-test from 20 Jan 2027, to check it has stayed fixed.',
    'Fixed ✓ · re-test passed','The re-test on 21 Dec 2026 was not passed (40%), so this topic is open again.','Homework on this topic: Surds worksheet (Not Submitted)']);
  assert.equal([...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Start the re-test').length,1);
  await click(v.el,'Start the re-test'); has(v.el.textContent,['Re-test','Question 1 of 3']);
  await click(v.el,'A. Option A1'); await click(v.el,'Next'); await click(v.el,'A. Option A2'); await click(v.el,'Next'); await click(v.el,'A. Option A3'); await click(v.el,'Finish quiz');
  has(v.el.textContent,['1 of 3 correct · 33%','Not passed. You need 80%. This topic is open again and practice starts over.']);
  v=await mount(db,'FamilyGaps',{studentId:'s1',role:'Parent'});
  assert.ok(![...v.el.querySelectorAll('button')].some(b=>b.textContent==='Start the re-test') && v.el.textContent.includes("A re-test is due. It is taken from the student's own login."));
  console.log('4 ok  re-test: due, waiting, passed and failed are each said plainly; only the student takes it');

  // 5. Teacher: the three views of the gaps screen.
  const hdone=[];
  const rows=[gap({id:'g1',name:'Asha Rao',roll_number:'4',can_decide:true}), gap({id:'g4',name:'Bala K',roll_number:'5',status:'open',retest_due:false,retest_at:'2026-12-21T05:00:00Z',retest_result:'failed',retest_percent:40,attempts:0,passes:0,can_decide:true})];
  db=makeDb({ gaps_class:()=>({passes_needed:2,pass_percent:80,retest_weeks:3,gaps:rows,retest_summary:{due:1,waiting:0,passed:0,failed:1}}),
    habits_class:()=>({passes_needed:2,whole:false,habits:[habit({name:'Asha Rao',roll_number:'4',status:'confirm',exams:ex(2,1,0),clean:{exam:'Half Yearly',date:'2027-01-06'},can_decide:true}),
        habit({id:'h3',name:'Chitra',status:'open',bank:0,can_decide:false,carried:true,opened_class:'8',opened_year:'2025-26'})],
      skills:[{student_id:'s9',name:'Dev',roll_number:'7',skills:skills({})}]}),
    reteach_plan:()=>({students:30,topics:[{sub_concept_id:'t1',subject:'Mathematics',topic:'Zeros of a polynomial',chapter_no:2,students:12,taught_again_on:null,
      mistakes:[{code:'SE',meaning:'Sign error',example:'17 - 5 = 22',students:9,moves:['Say each sign aloud as it moves across the equals sign.','Box the sign before calculating.']},{code:'CON',meaning:'Wrong concept or method',students:3,moves:['Start again from one worked example.']}]},
      {sub_concept_id:'t2',subject:'Mathematics',topic:'Degree of a polynomial',chapter_no:2,students:2,taught_again_on:'2026-12-18',mistakes:[]}]}),
    habit_decide:(a)=>{ hdone.push(a); return null; } });
  v=await mount(db,'GapsTab',{assignment:{class:'9',section:'A'},role:'Teacher'}); t=v.el.textContent;
  assert.deepEqual(db.calls.map(c=>c[0]),['gaps_class','habits_class','reteach_plan']);
  has(t,['Topics · 1','Habits · 2','Re-teach · 2','Re-tests · 1 due and not taken']);
  assert.ok(!t.includes('Sign error'),'habits are on their own view');
  await click(v.el,'Re-tests'); has(v.el.textContent,['1Due, not taken','1Not passed','A closed gap is tested once more 3 weeks later.']);
  await click(v.el,'Closed'); await click(v.el,'Division algorithm'); await click(v.el,'4 · Asha Rao'); has(v.el.textContent,['Re-test due since 31 Dec 2026. The student has not taken it.']);
  await click(v.el,'To practise'); await click(v.el,'Division algorithm'); await click(v.el,'5 · Bala K'); has(v.el.textContent,['Open again: the re-test on 21 Dec 2026 was not passed (40%).']);
  await click(v.el,'Habits'); t=v.el.textContent;
  has(t,['1To confirm','1To practise','4 · Asha Rao','Mathematics · Sign error','Clean in the last exam','Exam skills to work on','7 · Dev','Left 2 questions unanswered across the last two exams · and 2 more']);
  assert.ok(!t.includes('Learning gaps here yet') && !t.includes('Bala K') && !t.includes('Chitra'),'the gap list is hidden on this view; the habit waiting for her comes first');
  assert.equal([...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Confirm it is fixed').length,1,'only where she can decide and an exam came back clean');
  await click(v.el,'Confirm it is fixed'); await click(v.el,'Close the habit now');
  assert.deepEqual(hdone[0],{p_habit_id:'h1',p_action:'close',p_reason:null}); assert.equal(v.toasts[0],'Habit closed for Asha Rao');
  await click(v.el,'To practise'); await click(v.el,'Chitra');
  has(v.el.textContent,['From Class 8 · 2025-26','Practice is not available yet for this mistake. AgentEdge has been told.']);
  await click(v.el,'Re-teach'); t=v.el.textContent;
  has(t,['Zeros of a polynomial12 of 30 students','Mathematics · Ch 2 · not taught again since the mistakes','Degree of a polynomial','taught again on 18 Dec','The steps are suggestions from AgentEdge']);
  assert.ok(!t.includes('Say each sign aloud'),'the steps open with the topic');
  await click(v.el,'Zeros of a polynomial');
  has(v.el.textContent,['Sign error · 9 students','1. Say each sign aloud as it moves across the equals sign.','2. Box the sign before calculating.','Wrong concept or method · 3 students']);
  console.log('5 ok  teacher: gaps with re-test lines, habits with confirm, exam skills, how to re-teach with the class counts');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
