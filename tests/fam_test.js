const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Change password'));
const pwd=src.slice(src.indexOf('// ─── Change password'), src.indexOf('function LoginScreen'));
const fam=src.slice(src.indexOf('// ─── Family home'), src.indexOf('function StudentHouses('));
const par=src.slice(src.indexOf('function ParentHome()'), src.indexOf('function ParentEvents('));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const fmt=src.slice(src.indexOf('function examFmtDate'), src.indexOf('function examTotal'));
const study=src.slice(src.indexOf('const SUBJECT_STYLE'), src.indexOf('function App('));
const HOUSES=src.slice(src.indexOf('const HOUSES = {'), src.indexOf('const INITIAL_STUDENTS'));
const code=babel.transformSync(ui.replace(HOUSES,'')+HOUSES+pwd+fam+par+err+fmt+study+'\nmodule.exports={StudentHome,ParentHome,ChangePassword,StudyScreen};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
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
  assert.deepEqual(calls,['family_overview','family_exam_feedback']);
  for (const x of ['Hi, Asha','Class 9A · Roll no 4 · Adm no 1446','Red House · 10 points earned','90%','present in 36 of 40 periods','3 absent · 2 late · 1 on leave · 6 day(s) marked · last on 8 Dec 2026','75%','Nov 26','Class Test · 1 Dec 2026','38 / 50','Mathematics18 / 25','Worksheet 3','Graded','Mathematics · due 10 Dec 2026 · 8 / 10 marks','Essay','Not Submitted','General','Where to improve','Social Studies · Time zones3 / 5','Class Test 3 · 1 Dec 2026 · Q 1 · Ch 1 Our Earth','Main mistake: Factual error']) assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  assert.ok(!t.includes('Thanmaya') && !t.includes('report cards') && !t.includes('Other child'),'no sample data, no other child');
  console.log('1 ok  student sees own attendance, marks, homework');
  // 2. Parent with two children, second has nothing yet.
  db={ rpc:(n)=>n==='family_exam_feedback' ? Promise.resolve({data:null,error:{message:'feedback down'}}) : Promise.resolve({data:{role:'Parent',children:[kid({}),kid({student_id:'s2',name:'Bala Rao',class:'6',section:'B'})]},error:null}) };
  el=await mount(db,'ParentHome'); t=el.textContent;
  assert.ok(t.includes('Asha Rao') && t.includes('No attendance has been marked yet') && t.includes('No marks have been entered yet') && t.includes('No homework has been given yet'));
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
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
