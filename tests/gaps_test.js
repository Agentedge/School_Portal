// Learning gaps: family card, practice quiz, the teacher's decisions.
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
const code=babel.transformSync('const HOUSES={};\n'+ui+err+fmt+fam+staff+'\nmodule.exports={FamilyGaps,GapsTab,JourneyCard,MissedCard};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function load(db){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,setTimeout,clearTimeout); return mod.exports; }
function makeDb(rpc){ const calls=[]; return { calls, rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); } }; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
async function mount(db,name,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(M[name],Object.assign({showToast:m=>toasts.push(m)},props))); }); await wait(); return {el,toasts}; }
const click=async(el,t,n)=>{ const b=[...el.querySelectorAll('button')].filter(x=>x.textContent.includes(t))[n||0]; assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|')); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const type=async(i,v)=>{ await act(async()=>{ Object.getOwnPropertyDescriptor(dom.window.HTMLInputElement.prototype,'value').set.call(i,v); i.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
const gap=(o)=>Object.assign({id:'g1',student_id:'s1',subject:'Mathematics',topic:'Division algorithm',chapter_no:1,chapter_name:'Real Numbers',codes:[{code:'CE',meaning:'Calculation slip'}],last_code:'CE',status:'open',
  opened_at:'2026-12-01T05:00:00Z',times_seen:1,reopened_count:0,na_reason:null,na_note:null,na_by:null,needs_reason:false,attempts:0,passes:0,last_percent:null,last_attempt_at:null,bank:12},o);
const reasons=['Ran out of time','Did not know the answer','Did not understand the question','Forgot to answer it','Something else'];
(async()=>{
  // 1. Student: sees own gaps, says why a question was not attempted, takes a quiz.
  let gaps=[gap({needs_reason:true}), gap({id:'g2',topic:'HCF',bank:0}), gap({id:'g3',topic:'LCM',status:'ready',passes:2,attempts:2,last_percent:80}), gap({id:'g4',topic:'Surds',status:'closed'})];
  const saved=[]; let submitted=null;
  const qs=[1,2,3].map(i=>({id:'q'+i,text:'Question '+i,hint:'Hint '+i,options:['A','B','C','D'].map(l=>({label:l,text:'Option '+l+i}))}));
  let db=makeDb({ family_gaps:()=>({passes_needed:2,pass_percent:80,reasons,children:{s1:gaps,other:[gap({id:'x',topic:'Another child'})]}}),
    gap_reason_set:(a)=>{ saved.push(a); gaps=gaps.map(g=>g.id===a.p_gap_id?Object.assign({},g,{needs_reason:false,na_reason:a.p_reason,na_note:a.p_note,na_by:'student'}):g); return null; },
    gap_quiz_start:()=>({available:true,attempt_id:'a1',pass_percent:80,questions:qs}),
    gap_quiz_submit:(a)=>{ submitted=a; gaps=gaps.map(g=>g.id==='g1'?Object.assign({},g,{status:'practising',passes:1,attempts:1,last_percent:67}):g);
      return {correct:2,total:3,percent:67,passed:false,pass_percent:80,passes:0,needed:2,status:'practising',review:[{question_id:'q1',chosen:'B',correct:'B',why:null},{question_id:'q2',chosen:'B',correct:'B',why:null},{question_id:'q3',chosen:'A',correct:'C',why:'Mixes up HCF and LCM'}]}; } });
  let v=await mount(db,'FamilyGaps',{studentId:'s1',role:'Student'}); let t=v.el.textContent;
  for (const x of ['Topics to fix','Mathematics · Division algorithm','What went wrong: Calculation slip','0 of 2 quizzes passed','This question was not attempted in the exam. What happened?','Practice questions for this topic are not ready yet','Waiting for teacher','Fixed ✓']) assert.ok(t.includes(x),'missing '+x);
  assert.ok(!t.includes('Another child'),'only this child');
  assert.equal([...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Practise now').length,1,'practice only where questions are approved and the gap is live');
  await click(v.el,'Something else'); await click(v.el,'Save'); assert.equal(saved.length,1);   // the database decides if the note is long enough
  await click(v.el,'Practise now'); t=v.el.textContent;
  assert.ok(t.includes('Question 1 of 3') && t.includes('0 of 3 answered') && !t.includes('Finish quiz'));
  await click(v.el,'B. Option B1'); await click(v.el,'Show a hint'); assert.ok(v.el.textContent.includes('Hint: Hint 1'));
  await click(v.el,'Next'); await click(v.el,'B. Option B2'); await click(v.el,'Next'); await click(v.el,'A. Option A3');
  await click(v.el,'Finish quiz');
  assert.deepEqual(submitted,{p_attempt_id:'a1',p_answers:{q1:'B',q2:'B',q3:'A'}});
  t=v.el.textContent;
  for (const x of ['2 of 3 correct · 67%','Not yet. You need 80% to pass','Right answer: Option C3','What went wrong: Mixes up HCF and LCM']) assert.ok(t.includes(x),'missing '+x);
  await click(v.el,'Done',1); assert.ok(v.el.textContent.includes('0 of 2') || v.el.textContent.includes('1 of 2'));
  console.log('1 ok  student: own gaps only, reason for not attempted, quiz with review');

  // 2. Parent: can answer the reason, cannot take the quiz. No bank: honest message.
  gaps=[gap({needs_reason:true})];
  v=await mount(db,'FamilyGaps',{studentId:'s1',role:'Parent'});
  assert.ok(![...v.el.querySelectorAll('button')].some(b=>b.textContent==='Practise now') && v.el.textContent.includes("taken from the student's own login"));
  await click(v.el,'Ran out of time'); assert.deepEqual(saved[saved.length-1],{p_gap_id:'g1',p_reason:'Ran out of time',p_note:null});
  assert.ok(v.el.textContent.includes('Not attempted in the exam: Ran out of time'));
  db=makeDb({ family_gaps:()=>({passes_needed:2,reasons,children:{}}) });
  v=await mount(db,'FamilyGaps',{studentId:'s1',role:'Student'}); assert.equal(v.el.textContent,'','no gaps, no card');
  console.log('2 ok  parent answers the reason and cannot take the quiz; no gaps shows nothing');

  // 3. Teacher: lists by state, closes a ready gap, must give a reason to close early, keeps one open.
  const done=[];
  let rows=[gap({id:'g1',name:'Asha Rao',roll_number:'4',status:'ready',passes:2,attempts:3,last_percent:80,last_attempt_at:'2026-12-09T05:00:00Z',days_ready:4,can_decide:true}),
    gap({id:'g2',name:'Bala K',roll_number:'5',status:'open',bank:0,can_decide:true,needs_reason:true}), gap({id:'g3',name:'Chitra',status:'open',can_decide:false})];
  db=makeDb({ gaps_class:()=>({passes_needed:2,pass_percent:80,gaps:rows}), gap_decide:(a)=>{ done.push(a); if(a.p_action==='close'&&a.p_gap_id==='g2'&&!a.p_reason) return {__err:{message:'The quizzes have not shown this gap is fixed yet. Write why you are closing it',code:'22023'}}; return null; } });
  v=await mount(db,'GapsTab',{assignment:{class:'9',section:'A'},role:'Teacher'}); t=v.el.textContent;
  for (const x of ['Learning gaps · Class 9A','1 to decide','Ready to close · 1','4 · Asha Rao','2 of 2 quizzes passed · ready for 4 days','To practise, by topic','Division algorithm2 students']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  assert.equal(v.el.querySelector('[data-tile="gap-open"]').textContent,'2To practise'); assert.equal(v.el.querySelector('[data-tile="gap-ready"]').textContent,'1Ready to close');
  assert.ok(!t.includes('3 taken'),'the detail of a gap is one tap away');
  await click(v.el,'4 · Asha Rao'); assert.ok(v.el.textContent.includes('2 of 2 quizzes passed · 3 taken · last 80% on 9 Dec 2026 · ready for 4 days'));
  assert.deepEqual(db.calls[0],['gaps_class',{p_class:'9',p_section:'A'}]);
  await click(v.el,'Close gap'); await click(v.el,'Close the gap now'); assert.deepEqual(done[0],{p_gap_id:'g1',p_action:'close',p_reason:null}); assert.equal(v.toasts[0],'Gap closed for Asha Rao');
  await click(v.el,'Keep open'); await type(v.el.querySelector('input'),'One more quiz first'); await click(v.el,'Keep it open');
  assert.deepEqual(done[1],{p_gap_id:'g1',p_action:'keep_open',p_reason:'One more quiz first'});
  await click(v.el,'To practise'); await click(v.el,'Division algorithm'); t=v.el.textContent;
  assert.ok(t.includes('5 · Bala K') && t.includes('Chitra') && t.includes('Main mistake: Calculation slip · 2 students') && !t.includes('Practice is not available yet'),t);
  await click(v.el,'5 · Bala K'); t=v.el.textContent;
  assert.ok(t.includes('Practice is not available yet') && t.includes('The family has not yet said why') && t.includes('No quiz taken yet'));
  assert.equal(v.el.querySelectorAll('[data-open-student="s1"]').length,1,'the open gap leads to the student page');
  assert.equal([...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Close without quiz evidence').length,1,'only where she teaches the subject');
  await click(v.el,'Close without quiz evidence'); await click(v.el,'Close the gap now');
  assert.ok(v.el.textContent.includes('Write why you are closing it'),'the refusal is shown');
  console.log('3 ok  teacher: ready first, close, keep open with a reason, early close needs a reason');

  // 4. The links: was the topic taught again, was the student there; a gap carried up from an earlier class.
  rows=[gap({id:'g1',name:'Asha Rao',status:'open',can_decide:true,carried:true,opened_class:'8',opened_year:'2025-26',reteach:{times:0,last_on:null,present:null}}),
    gap({id:'g2',name:'Bala K',status:'open',can_decide:true,carried:false,opened_class:'9',reteach:{times:1,last_on:'2026-12-12',present:'no'}}),
    gap({id:'g3',name:'Chitra',status:'open',can_decide:true,reteach:{times:2,last_on:'2026-12-14',present:'yes'}})];
  db=makeDb({ gaps_class:()=>({passes_needed:2,pass_percent:80,gaps:rows,reteach_summary:{not_retaught:1,retaught_open:2,retaught_fixed:0,absent_when_retaught:1}}),
    gaps_carried:()=>[{from_year:'2025-26',from_class:'8',from_section:'A',subject:'Mathematics',teachers:'Ms Rao',carried:3,still_open:2,students:2}], staff_class_sections:()=>[{class:'9',section:'A'}] });
  v=await mount(db,'GapsTab',{assignment:{class:'9',section:'A'},role:'Teacher'}); t=v.el.textContent;
  assert.ok(t.includes('Taught again? · 1 not taught again') && !t.includes('Counted from confirmed class recordings only'),t);
  await click(v.el,'Taught again?'); t=v.el.textContent;
  for (const x of ['1Not taught again','2Taught again, still open1 absent that day','0Fixed after teaching again','Counted from confirmed class recordings only']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  await click(v.el,'Division algorithm'); assert.ok(v.el.textContent.includes('Not taught again for 1 of 3'));
  await click(v.el,'Asha Rao'); t=v.el.textContent; for (const x of ['From Class 8 · 2025-26','Not taught again since the mistake']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  await click(v.el,'Bala K'); assert.ok(v.el.textContent.includes('Taught again on 12 Dec · the student was absent'));
  await click(v.el,'Chitra'); assert.ok(v.el.textContent.includes('Taught again on 14 Dec · the student was present'));
  await act(async()=>{ v.el.querySelector('[data-view-as="list"]').dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait();
  assert.ok(v.el.textContent.includes('To practise, by student') && v.el.querySelectorAll('[data-gap]').length===3,'the same gaps as a list');
  assert.ok(!t.includes('Gaps carried up from an earlier class') && !db.calls.some(c=>c[0]==='gaps_carried'),'the carried list is the principal\'s');
  v=await mount(db,'GapsTab',{role:'Principal'}); t=v.el.textContent;
  assert.ok(t.includes('Gaps carried up from an earlier class') && t.includes('Class 8A · Mathematics · 2025-26 · Ms Rao') && t.includes('3 gaps of 2 students moved up open · 2 still open'),t);
  v=await mount(db,'JourneyCard',{journey:[{year:'2025-26',class:'8',section:'A',current:false,gaps_opened:5,gaps_fixed:3,gaps_open:2,carried_in:0,marks:[{subject:'Mathematics',score:60,max:100,exams:2},{subject:'English',score:40,max:50,exams:1}],attendance:{periods:200,present:180}},
    {year:'2026-27',class:'9',section:'B',current:true,gaps_opened:1,gaps_fixed:0,gaps_open:1,carried_in:2,marks:[],attendance:{periods:0,present:0}}]}); t=v.el.textContent;
  for (const x of ['Journey, class by class','Class 8A · 2025-26','Topics to fix: 5 opened, 3 fixed, 2 still open','Exams: 100 of 150 (67%) · Present 180 of 200 periods (90%)','Mathematics 60% · English 80%','Class 9B · 2026-27','Now','2 came from an earlier class','No exam marks yet']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  assert.ok(!t.includes('Each class adds a line here'),'the note is only for a single line');
  v=await mount(db,'MissedCard',{missed:[{topic:'Zeros of a polynomial',subject:'Mathematics',chapter_no:2,missed_on:'2026-12-10'}],family:true}); t=v.el.textContent;
  assert.ok(t.includes('Lessons missed') && t.includes('Zeros of a polynomial') && t.includes('Mathematics · Chapter 2 · taught on 10 Dec') && t.includes('The class recording is under Class recordings.'),t);
  v=await mount(db,'MissedCard',{missed:[],family:false}); assert.equal(v.el.textContent,'','nothing missed, no card');
  console.log('4 ok  taught-again line and counts, carried-up gaps for the principal, the journey, lessons missed');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
