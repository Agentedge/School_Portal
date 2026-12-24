const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Change password'));
const pwd=src.slice(src.indexOf('// ─── Change password'), src.indexOf('function LoginScreen'));
const fam=src.slice(src.indexOf('// ─── Family home'), src.indexOf('// ─── Houses and events'));
const par='function FamilyRecordings(){ return null; }\n';
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const fmt=src.slice(src.indexOf('function examFmtDate'), src.indexOf('function examTotal'));
const study=src.slice(src.indexOf('const SUBJECT_STYLE'), src.indexOf('function App('));
const HOUSES=src.slice(src.indexOf('const HOUSES = {'), src.indexOf('const font '));
const code=babel.transformSync(ui.replace(HOUSES,'')+HOUSES+pwd+fam+par+err+fmt+study+'\nmodule.exports={StudentHome,ParentHome,ChangePassword,StudyScreen,weekCardSvg,weekRange,weekDayState};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function load(db){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,setTimeout,clearTimeout); return mod.exports; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
async function mount(db,name,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el);
  await act(async()=>{ root.render(React.createElement(M[name],props||{})); }); await wait(); return el; }
const click=async(el,t)=>{ const b=[...el.querySelectorAll('button')].find(x=>x.textContent.includes(t)); assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|')); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const type=async(i,v)=>{ await act(async()=>{ Object.getOwnPropertyDescriptor(dom.window.HTMLInputElement.prototype,'value').set.call(i,v); i.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
const kid=(o)=>Object.assign({student_id:'s1',name:'Asha Rao',class:'9',section:'A',house:null,roll_number:'4',admission_number:'1446',house_points:0,
  attendance:{periods:0,present:0,absent:0,late:0,leave:0,days:0,last_date:null},attendance_months:[],marks:[],homework:[]},o);
(async()=>{
  // 1. Student with records.
  let calls=[]; let db={ rpc:(n)=>{ calls.push(n); if(n==='family_exam_feedback') return Promise.resolve({data:{s1:[{subject:'Social Studies',title:'Class Test 3',exam_date:'2026-12-01',question:'1',score:3,max_marks:5,topic:'Time zones',chapter_no:1,chapter_name:'Our Earth',code:'FACT',meaning:'Factual error'}],zz:[{subject:'X',topic:'Other child',score:0,max_marks:1,question:'9',title:'t',exam_date:'2026-12-01'}]},error:null}); return Promise.resolve({data:{role:'Student',house_totals:[],children:[kid({house:'Red',house_points:10,
    attendance:{periods:40,present:36,absent:3,late:2,leave:1,days:6,last_date:'2026-12-08'},attendance_months:[{month:'2026-11',periods:20,present:15},{month:'2026-12',periods:20,present:20}],
    marks:[{subject:'Mathematics',exam_type:'Class Test',exam_date:'2026-12-01',score:18,max_marks:25},{subject:'English',exam_type:'Class Test',exam_date:'2026-12-01',score:20,max_marks:25}],
    homework:[{homework_id:'h1',title:'Worksheet 3',subject:'Mathematics',due_date:'2026-12-10',status:'Graded',score:8,max_score:10},{homework_id:'h2',title:'Essay',subject:null,due_date:null,status:'Not Submitted',score:null,max_score:null}]})]},error:null}); } };
  let el=await mount(db,'StudentHome'); let t=el.textContent;
  assert.deepEqual(calls.filter(c=>c!=='family_gaps' && c!=='student_progress' && c!=='family_links' && c!=='mistake_profile'),['family_overview','family_exam_feedback','family_week','family_homework_topics']);
  const has=(tt,xs)=>{ for (const x of xs) assert.ok(tt.includes(x),'missing: '+x+'\n'+tt); };
  // Stage 27: three numbers and four sections; Today opens first.
  has(t,['Hi, Asha','Class 9A · Roll no 4 · Adm no 1446','Red House · 10 points earned','90%present36 of 40 periods','76%Class Testlatest exam','1homework to hand in',
    'Worksheet 3','Graded','Mathematics · due 10 Dec 2026 · 8 / 10 marks','Essay','Not Submitted','General']);
  assert.ok(calls.includes('family_gaps') && !calls.includes('student_progress') && !t.includes('Where to improve') && !t.includes('present in 36 of 40 periods'),'the other sections wait for a tap');
  await click(el,'Marks'); t=el.textContent;
  has(t,['Class Test · 1 Dec 2026 · 38 / 50','Mathematics18 / 25','Where to improve','Social Studies · Time zones3 / 5','Class Test 3 · 1 Dec 2026 · Q 1 · Ch 1 Our Earth','Main mistake: Factual error']); assert.ok(calls.includes('student_progress'));
  assert.ok(!t.includes('Other child') && !t.includes('Worksheet 3'),'own record only; one section at a time');
  await click(el,'More'); t=el.textContent;
  has(t,['present in 36 of 40 periods','3 absent · 2 late · 1 on leave · 6 day(s) marked · last on 8 Dec 2026','75%','Nov 26']); assert.ok(calls.includes('family_links'));
  await click(el,'To fix'); t=el.textContent;
  has(t,['No topic to fix right now.']); assert.ok(calls.includes('mistake_profile'),'the habits card asks for the profile');
  await click(el,'present'); assert.ok(el.textContent.includes('present in 36 of 40 periods'),'a number tile opens its section');
  assert.ok(!el.textContent.includes('Thanmaya') && !el.textContent.includes('report cards'),'no sample data');
  console.log('1 ok  student sees own attendance, marks, homework');
  // 2. Parent with two children, second has nothing yet.
  db={ rpc:(n)=>n==='family_exam_feedback' ? Promise.resolve({data:null,error:{message:'feedback down'}}) : Promise.resolve({data:{role:'Parent',children:[kid({}),kid({student_id:'s2',name:'Bala Rao',class:'6',section:'B'})]},error:null}) };
  el=await mount(db,'ParentHome'); t=el.textContent;
  assert.ok(t.includes('Asha Rao') && t.includes('No homework has been given yet') && t.includes('–presentnot marked yet') && t.includes('–no exam yet'),t);
  await click(el,'Marks'); assert.ok(el.textContent.includes('No marks have been entered yet'));
  await click(el,'More'); assert.ok(el.textContent.includes('No attendance has been marked yet'));
  await click(el,'Bala · 6B'); assert.ok(el.textContent.includes('Bala Rao') && el.textContent.includes('Class 6B'));
  console.log('2 ok  parent switches between children; empty states are honest');
  // 3. Not linked, and error with retry.
  db={ rpc:()=>Promise.resolve({data:{role:'Parent',children:[]},error:null}) };
  el=await mount(db,'ParentHome'); assert.ok(el.textContent.includes('No child linked yet') && el.textContent.includes('school office'));
  let n=0; db={ rpc:()=>Promise.resolve(n++ ? {data:{children:[kid({})]},error:null} : {data:null,error:{message:'boom',code:'42501'}}) };
  el=await mount(db,'StudentHome'); assert.ok(el.textContent.includes('boom (42501)')); await click(el,'Try again'); assert.ok(el.textContent.includes('Hi, Asha'));
  console.log('3 ok  unlinked login and load error are explained');
  // 4. Change password.
  let sent=null, closed=false; db={ auth:{ updateUser:(a)=>{ sent=a; return Promise.resolve({error:null}); } } };
  el=await mount(db,'ChangePassword',{onClose:()=>{closed=true;}}); let ins=[...el.querySelectorAll('input')];
  await type(ins[0],'short'); await type(ins[1],'short'); await click(el,'Save new password'); assert.ok(el.textContent.includes('at least 8') && !sent);
  await type(ins[0],'longenough1'); await type(ins[1],'different11'); await click(el,'Save new password'); assert.ok(el.textContent.includes('do not match') && !sent);
  await type(ins[1],'longenough1'); await click(el,'Save new password'); assert.deepEqual(sent,{password:'longenough1'}); assert.ok(el.textContent.includes('Password changed'));
  await click(el,'Done'); assert.ok(closed);
  db={ auth:{ updateUser:()=>Promise.resolve({error:{message:'New password should be different'}}) } };
  el=await mount(db,'ChangePassword',{onClose:()=>{}}); ins=[...el.querySelectorAll('input')]; await type(ins[0],'longenough1'); await type(ins[1],'longenough1'); await click(el,'Save new password');
  assert.ok(el.textContent.includes('should be different'));
  console.log('4 ok  change password checks and saves');
  // 5. Tutor goes through the server function.
  let inv=null; db={ rpc:(nm)=>Promise.resolve({data: nm==='get_syllabus' ? [] : null, error:null}),
    from:()=>{ const q={select:()=>q,eq:()=>q,limit:()=>Promise.resolve({data:[],error:null}),maybeSingle:()=>Promise.resolve({data:null,error:null}),then:(f)=>Promise.resolve({data:[],error:null}).then(f)}; return q; },
    functions:{ invoke:(nm,o)=>{ inv=[nm,o.body]; return Promise.resolve({data:{reply:'Photosynthesis is how plants make food.'},error:null}); } } };
  const body=study.slice(study.indexOf('const sendAI'), study.indexOf('setAiLoading(false);'));
  assert.ok(!src.includes('api.anthropic.com'),'no direct model call from the browser'); assert.ok(body.includes('db.functions.invoke("tutor"'));
  console.log('5 ok  tutor no longer calls the model from the browser');
  // 6. Stage 14: today's message, this week's report card, the house race.
  const wkKid=(o)=>Object.assign({student_id:'s1',name:'Asha Rao',class:'9',section:'A',house:'Blue',
    today_message:"St. Stephen's School · Wed 9 Dec\nAsha · Class 9A\nAttendance: absent in period 3. Present in 6 of 7.\nHomework given today:\n• Mathematics: Exercise 3.2 (due Fri 11 Dec)",
    days:[{date:'2026-12-07',periods:7,present:7,absent:0},{date:'2026-12-08',periods:7,present:5,absent:2},{date:'2026-12-09',periods:7,present:0,absent:7},
      {date:'2026-12-10',periods:0,present:0,absent:0},{date:'2026-12-11',periods:0,present:0,absent:0},{date:'2026-12-12',periods:0,present:0,absent:0}],
    homework_given:3,homework_done:2,marks:[{subject:'Mathematics',exam_type:'Class Test',score:18,max_marks:25}],house_points:5,recordings:2},o);
  const week={today:'2026-12-09',week_start:'2026-12-07',week_end:'2026-12-12',school:"St. Stephen's School",children:[wkKid({}),wkKid({student_id:'zz',name:'Other Child'})]};
  const over=(role,totals,house)=>({role,house_totals:totals,children:[kid({house})]});
  db={ rpc:(n)=>Promise.resolve({data:n==='family_week'?week:n==='family_exam_feedback'?{}:over('Student',[{house:'Green',points:40},{house:'Blue',points:28},{house:'Red',points:28}],'Blue'),error:null}) };
  el=await mount(db,'StudentHome'); t=el.textContent;
  for (const x of ['Today','Attendance: absent in period 3. Present in 6 of 7.','• Mathematics: Exercise 3.2 (due Fri 11 Dec)','This week · 7 to 12 Dec 2026','Present in 12 of 21 periods marked','Homework: 2 of 3 handed in',
    'Mathematics · Class Test: 18 / 25','House points earned: +5','Class recordings to listen to: 2','Share this week\'s report','House race','Blue · your house','Your house is 2nd, 12 points behind Green.'])
    assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  assert.ok(!t.includes('Other Child') && !t.includes("St. Stephen's School · Wed 9 Dec") && !t.includes('It will also come on WhatsApp'),'own record only; header lines dropped; the WhatsApp note is for parents');
  assert.ok(t.indexOf('Yellow')>t.indexOf('Red'),'a house with no points is still listed, last');
  db={ rpc:(n)=>Promise.resolve({data:n==='family_week'?week:n==='family_exam_feedback'?{}:over('Parent',[{house:'Green',points:40}],'Blue'),error:null}) };
  el=await mount(db,'ParentHome'); t=el.textContent;
  assert.ok(t.includes('It will also come on WhatsApp once the school turns that on') && !t.includes('House race'),'parents get the note, the race is on the student home');
  db={ rpc:(n)=>Promise.resolve({data:n==='family_week'?null:n==='family_exam_feedback'?{}:over('Student',[],'Blue'),error:null}) };
  el=await mount(db,'StudentHome'); assert.ok(!el.textContent.includes('This week') && !el.textContent.includes('House race') && el.textContent.includes('Hi, Asha'),'nothing invented when there is no week or no points');
  db={ rpc:(n)=>Promise.resolve({data:n==='family_week'?week:n==='family_exam_feedback'?{}:over('Student',[{house:'Blue',points:30},{house:'Red',points:10}],'Blue'),error:null}) };
  el=await mount(db,'StudentHome'); assert.ok(el.textContent.includes('Your house is in the lead by 20 points.'));
  const M=load({});
  assert.deepEqual(week.children[0].days.map(M.weekDayState),['present','part','absent','none','none','none']);
  assert.equal(M.weekRange('2026-11-30','2026-12-05'),'30 Nov to 5 Dec 2026');
  const svg=M.weekCardSvg(week.school, wkKid({name:'Asha <Rao> & "Co"'}), week.week_start, week.week_end);
  const doc=new dom.window.DOMParser().parseFromString(svg,'image/svg+xml');
  assert.equal(doc.getElementsByTagName('parsererror').length,0,'the report card picture is well-formed'); assert.equal(doc.documentElement.getAttribute('width'),'720');
  const txt=[...doc.getElementsByTagName('text')].map(x=>x.textContent);
  for (const x of ["St. Stephen's School",'Weekly report · 7 to 12 Dec 2026','Asha <Rao> & "Co"','Class 9A · Blue House','Present in 12 of 21 periods marked','Homework: 2 of 3 handed in','Mathematics · Class Test: 18 / 25','House points earned: +5'])
    assert.ok(txt.includes(x),'picture is missing: '+x+'\n'+txt.join('|'));
  assert.deepEqual([...doc.getElementsByTagName('circle')].map(c=>c.getAttribute('fill')),['#0A2463','#3D5FB8','#111111','#A9B4CC','#A9B4CC','#A9B4CC']);
  console.log('6 ok  today card, week report card (and its picture), house race');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
