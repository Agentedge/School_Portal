// Stage 28: mistake fixes. Student: their own first, then the ones opened to the class, picture, two questions. Teacher: suggested students, three ticks unless the owner approved it, give, take back.
// The six fixes are read from sql/065, so the page is tested with exactly what the migration loads.
// usage: node fixes_test.js [folder]   with a folder, each screen is also saved as HTML for a layout picture
const fs=require('fs'), path=require('path'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:false});
global.window=dom.window; global.document=dom.window.document; global.getComputedStyle=dom.window.getComputedStyle.bind(dom.window); global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const html=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8'), src=html.match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
{ const st=document.createElement('style'); st.textContent=html.match(/<style>([\s\S]*?)<\/style>/)[1]; document.head.appendChild(st); }   // the pictures read their colours from the page
const cut=(a,b)=>src.slice(src.indexOf(a),src.indexOf(b));
const code=babel.transformSync('const HOUSES={};\n'+cut('const font ','// ─── Login')+cut('function dbErrText','const REQ_STATUS')+cut('function examFmtDate','function examTotal')+cut('function BigBtn','// Notes: black outline')
  +cut('// ─── Learning gaps and practice','// ─── Houses and events')+cut('// ─── Learning gaps (staff)','function AdminPanel({ assignment')
  +'\nmodule.exports={StudentFixes,TeacherFixes,GapsTab,FIX_PICTURES,FIX_SEATS};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function load(db){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,setTimeout,clearTimeout); return mod.exports; }
function makeDb(rpc){ const calls=[]; return { calls, rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); } }; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,12)); });
async function mount(db,name,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(M[name],Object.assign({showToast:m=>toasts.push(m)},props))); }); await wait(); return {el,toasts}; }
const press=async(b,what)=>{ assert.ok(b,'missing '+what); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true,cancelable:true})); }); await wait(); };
const click=(el,t)=>press([...el.querySelectorAll('button')].find(x=>x.textContent.includes(t)),'button '+t);
const has=(t,list)=>{ for (const x of list) assert.ok(t.includes(x),'missing "'+x+'" in: '+t.slice(0,900)); };
const out=process.argv[2]; if(out) fs.mkdirSync(out,{recursive:true});
const save=(n,el,wide)=>{ if(!out) return; const c=el.cloneNode(true); c.querySelectorAll('input[type=checkbox]').forEach((x,i)=>x.toggleAttribute('checked',el.querySelectorAll('input[type=checkbox]')[i].checked));
  fs.writeFileSync(path.join(out,n+'.html'),'<!DOCTYPE html><html><head><style>'+html.match(/<style>([\s\S]*?)<\/style>/)[1]+'</style></head><body><main class="ps-main"><div class="ps-content" style="padding:16px">'+c.innerHTML+'</div></main></body></html>'); };

const sql=fs.readFileSync(path.join(__dirname,'..','sql','065_mistake_fixes.sql'),'utf8');
const FIXES=[...sql.matchAll(/fix_seed\('(\w+)', '(\w+)', '(\w+)', (NULL|\d+), (NULL|ARRAY\[.*?\]), '([^\n]*?)', '(\w+)', (\d),\n  '([\s\S]*?)'::jsonb\);/g)]
  .map(m=>({id:m[1],subject:m[2],code:m[3],by_topic:m[5]!=='NULL',name:m[6].replace(/''/g,"'"),picture:m[7],content:JSON.parse(m[9].replace(/''/g,"'"))}));
const students=Array.from({length:32},(_,i)=>({id:'s'+(i+1),roll:String(i+1),name:'Student '+(i+1)}));
const right=f=>f.content.checks.map(c=>c.options.findIndex(o=>o.ok));
const P=(el,s)=>el.querySelector('.fx-pic '+s);
const slide=async(el,s,v)=>{ const r=P(el,s); r.value=v; await act(async()=>{ r.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
const tap=(el,s)=>press(P(el,s),s);
const moves={
  balance:[e=>tap(e,'[data-do=slip]'),async e=>{ await tap(e,'[data-do=reset]'); for(let i=0;i<4;i++){ await tap(e,'[data-do=left]'); await tap(e,'[data-do=right]'); } },e=>tap(e,'[data-do=half]')],
  square:[e=>tap(e,'[data-p=own]'),async e=>{ await tap(e,'[data-p=up]'); await tap(e,'[data-p=side]'); },e=>slide(e,'input','4')],
  grid:[async e=>{ await slide(e,'[data-a="0"]','5'); await slide(e,'[data-a="1"]','2'); },async e=>{ await slide(e,'[data-a="0"]','2'); await slide(e,'[data-a="1"]','5'); },e=>slide(e,'[data-a="0"]','-2')],
  verb:[e=>tap(e,'[data-who="मीरा"]'),e=>tap(e,'[data-what="आम"]'),e=>tap(e,'[data-ne=no]')],
  owner:[e=>tap(e,'[data-who="मीरा"]'),e=>tap(e,'[data-what="भाई"]'),e=>tap(e,'[data-what="जूते"]')],
  matra:[e=>tap(e,'[data-s="0"]'),e=>tap(e,'[data-w=din]'),e=>tap(e,'[data-w=mil]')] };

(async()=>{
  // 1. What the migration loads fits the page.
  const M=load(makeDb({})); assert.equal(FIXES.length,6,'six fixes in sql/065'); assert.equal(M.FIX_SEATS.length,30);
  for(const f of FIXES){ const c=f.content; assert.ok(M.FIX_PICTURES[f.picture],f.id+' picture'); assert.ok(c.hints.length===3&&c.finds.length===3&&c.answer.some(p=>p.bad)&&c.why&&c.board&&/^[\w-]{11}$/.test(c.video.id),f.id);
    assert.equal(c.checks.length,2); c.checks.forEach(k=>assert.ok(k.options.filter(o=>o.ok).length===1&&k.options.every(o=>o.ok||o.say),f.id+' options')); }
  assert.ok(/CREATE TABLE/.test(sql)&&!/DROP TABLE(?! biz_001.mistake_fix_students)/.test(sql)&&!/ALTER TABLE biz_001\.(?!mistake_fix)/.test(sql),'065 only adds');
  { const box=document.createElement('div'); document.body.appendChild(box); M.FIX_PICTURES.square(box,()=>{}); box.querySelector('[data-p=own]').click(); assert.ok(box.innerHTML.includes('#1f6aa5')&&!box.innerHTML.includes('#000'),'the pictures find their colours'); box.remove(); }
  console.log('1 ok  six fixes: a picture, three finds, two questions with one right answer each, a video');

  // 2. Student: nothing without a gift; every given fix works to the end; the database gets the answers.
  let db=makeDb({my_mistake_fixes:()=>[]}); let v=await mount(db,'StudentFixes',{}); assert.equal(v.el.textContent,'');
  db=makeDb({my_mistake_fixes:()=>({__err:{code:'PGRST202',message:'not found'}})}); v=await mount(db,'StudentFixes',{}); assert.equal(v.el.textContent,'','a missing function leaves the home screen as it was');
  const done=[]; db=makeDb({my_mistake_fixes:()=>FIXES.map((f,i)=>({...f,passed:false,others:i,from:'marks',meaning:'Grammar'})),mistake_fix_done:a=>{ done.push(a); return {passed:true}; }});
  v=await mount(db,'StudentFixes',{}); has(v.el.textContent,['Fix your mistakes6 to fix','Sign flipped across =','1 classmate got this too','5 classmates got this too']); save('student-list',v.el);
  for(const f of FIXES){ await click(v.el,f.name); has(v.el.textContent,[f.content.why,'A common wrong answer','What to find','1 of 2']);
    for(const m of moves[f.picture]) await m(v.el); assert.equal(v.el.querySelectorAll('.fx-finds .on').length,3,f.id+' finds'); save('student-'+f.id,v.el);
    for(let n=0;n<2;n++){ const o=f.content.checks[n].options, bad=o.findIndex(x=>!x.ok), r=right(f)[n], btn=()=>[...v.el.querySelectorAll('.fx-opt')];
      await press(btn()[bad],'option'); has(v.el.querySelector('.fx-say').textContent,[o[bad].say]); assert.ok(!v.el.querySelector('.fx-card .fx-btn.main'),'no way on after a wrong answer');
      await press(btn()[r],'option'); await click(v.el,n?'Finish':'Next question'); }
    assert.deepEqual(done.pop(),{p_fix_id:f.id,p_answers:right(f)}); has(v.el.textContent,['Check passed','pass two practice quizzes on different days']); await click(v.el,'All mistakes'); }
  has(v.el.textContent,['Check passed']); assert.ok(!v.el.textContent.includes('to fix'));
  db=makeDb({my_mistake_fixes:()=>[{...FIXES[0],passed:false,others:0,from:'teacher'}],mistake_fix_done:()=>({__err:{message:'This fix has not been given to you',code:'42501'}})}); v=await mount(db,'StudentFixes',{});
  await click(v.el,'Sign flipped'); for(let n=0;n<2;n++){ await press([...v.el.querySelectorAll('.fx-opt')][right(FIXES[0])[n]],'o'); await click(v.el,n?'Finish':'Next question'); } has(v.el.textContent,['This fix has not been given to you']); assert.ok(!v.el.textContent.includes('Check passed'));
  db=makeDb({my_mistake_fixes:()=>FIXES.map((f,i)=>({...f,passed:false,others:i?0:2,meaning:'Grammar',from:['marks','common','teacher','marks','common','common'][i]}))}); v=await mount(db,'StudentFixes',{}); save('student-open',v.el);
  has(v.el.textContent,['Fix your mistakes3 to fix','2 classmates got this too','From your teacher','Your marks show a grammar mistake. This is a common one.','Common mistakes in your class','Try it']);
  assert.deepEqual([...v.el.querySelectorAll('.fx-row')].map(b=>b.dataset.from),['marks','teacher','marks','common','common','common'],'own mistakes first');
  db=makeDb({my_mistake_fixes:()=>FIXES.map(f=>({...f,passed:false,others:0,from:'common'}))}); v=await mount(db,'StudentFixes',{}); assert.ok(!v.el.textContent.includes('Fix your mistakes')&&!v.el.textContent.includes('got this'),'a common mistake is never called the student\'s own'); save('student-common',v.el);
  console.log('2 ok  student: only given fixes, six pictures, wrong answers explained, answers saved, a refused save is said');

  // 3. Teacher: suggested by topic is chosen, by type only outlined; three ticks; give; take back; a big class; the principal only looks.
  const gave=[]; let store={}; const cls=(o)=>({students,fixes:FIXES.map(f=>({...f,meaning:f.id==='matra'?'Spelling':f.subject==='Hindi'?'Grammar':'Sign error',can_give:true,suggested:['s2','s5','s31'],checked_at:store[f.id]?'2026-12-27':null,given:(store[f.id]||[]).map(id=>({id,passed:id==='s5'})),...o}))});
  db=makeDb({mistake_fixes_class:()=>cls(),mistake_fix_give:a=>{ gave.push(a); store[a.p_fix_id]=a.p_students; return {given:a.p_students.length}; }});
  v=await mount(db,'TeacherFixes',{cs:'9|X'}); assert.deepEqual(db.calls[0],['mistake_fixes_class',{p_class:'9',p_section:'X'}]); assert.equal(v.el.querySelectorAll('[data-fix-row]').length,6); has(v.el.textContent,['Waiting for your check','3 students']); save('teacher-list',v.el);
  await click(v.el,'Sign flipped'); const n=c=>v.el.querySelectorAll('.fx-seat.'+c).length, seat=i=>v.el.querySelector('[data-seat=s'+i+']'), last=()=>[...v.el.querySelectorAll('.fx-btn.main')].pop();
  assert.equal(v.el.querySelectorAll('.fx-seat').length,32,'every student has a place'); assert.equal(v.el.querySelectorAll('.fx-rolls .fx-seat').length,32,'plain screens: the class is a block of roll numbers'); assert.ok(!v.el.querySelector('.fx-room img'),'no classroom picture'); assert.equal(n('hot'),3,'the topic chooses for the teacher');
  assert.ok(last().disabled&&last().textContent==='Tick all three first'); save('teacher-open',v.el);
  await press(seat(2),'desk'); assert.equal(n('may'),1); has(v.el.textContent,['Student 2: suggested by the marks.']); await press(seat(9),'desk'); has(v.el.textContent,['Student 9: chosen.']);
  for(const b of v.el.querySelectorAll('.fx-tick input')) await press(b,'tick'); assert.equal(last().textContent,'Give it to 3 students'); save('teacher-ticked',v.el);
  await press(last(),'give'); assert.deepEqual(gave[0],{p_fix_id:'sign',p_class:'9',p_section:'X',p_students:['s5','s31','s9'],p_ticks:[true,true,true]}); assert.equal(v.toasts[0],'Given to 3 students');
  assert.equal(n('done'),1); has(v.el.textContent,['1 of 3 passed the check']); assert.ok(last().disabled); save('teacher-given',v.el);
  await press(seat(5),'desk'); assert.equal(n('done'),1,'a student who passed keeps it'); await press(seat(9),'desk'); await press(last(),'give'); assert.equal(gave[1].p_ticks,null); assert.deepEqual(gave[1].p_students,['s5','s31']);
  await click(v.el,'Show it in class'); const big=()=>document.body.querySelector('.fx-big'); assert.ok(big().querySelector('svg')&&!v.el.querySelector('.fx-big'),'over the whole page'); for(const m of moves.balance) await m(big()); assert.equal(big().querySelectorAll('.on').length,3); { const w=document.createElement('div'); w.appendChild(big().cloneNode(true)); save('teacher-big',w); }
  await act(async()=>{ document.dispatchEvent(new dom.window.KeyboardEvent('keydown',{key:'Escape'})); }); await wait(); assert.ok(!big());
  await click(v.el,'All mistakes'); await click(v.el,'Verb after'); assert.equal(n('hot'),0); assert.equal(n('may'),3); has(v.el.textContent,['The marks say grammar, not which rule went wrong','I have read the Hindi wording']); save('teacher-hindi',v.el);
  store={}; gave.length=0; db=makeDb({mistake_fixes_class:()=>cls({open:true,given:[{id:'s7',passed:true,self:true}]}),mistake_fix_give:a=>{ gave.push(a); return {given:a.p_students.length}; }}); v=await mount(db,'TeacherFixes',{cs:'9|X'});
  has(v.el.textContent,['Open to the class, 1 of 32 passed the check']); assert.ok(!v.el.textContent.includes('Waiting')); await click(v.el,'Sign flipped'); assert.equal(v.el.querySelectorAll('.fx-tick').length,0,'no ticks for one the owner approved'); assert.equal(n('hot'),3); assert.equal(n('done'),1);
  has(v.el.textContent,['Checked by Pathshala, not by a teacher of this school','Every student in the class can open it']); save('teacher-shared',v.el); await press(last(),'give'); assert.deepEqual(gave[0],{p_fix_id:'sign',p_class:'9',p_section:'X',p_students:['s2','s5','s31'],p_ticks:null},'a teacher gives it without a tick, so no teacher check is recorded');
  store={}; db=makeDb({mistake_fixes_class:()=>cls({can_give:false})}); v=await mount(db,'TeacherFixes',{cs:'9|X'}); await click(v.el,'Middle term'); assert.ok(!v.el.querySelector('.fx-tick')&&!v.el.textContent.includes('Give it')); await press(seat(1),'desk'); assert.equal(n('hot'),3,'the principal cannot change the choice');
  db=makeDb({mistake_fixes_class:()=>({students,fixes:[]})}); v=await mount(db,'TeacherFixes',{cs:'8|X'}); has(v.el.textContent,['No fix has been written for this class']);
  db=makeDb({mistake_fixes_class:()=>({__err:{code:'PGRST202',message:'x'}})}); v=await mount(db,'TeacherFixes',{cs:'9|X'}); has(v.el.textContent,['not switched on yet']);
  console.log('3 ok  teacher: suggested students, three ticks before anyone sees it, give and take back, 32 students, principal only looks');

  // 4. Learning gaps has the fourth view and the others are unchanged.
  db=makeDb({gaps_class:()=>({gaps:[]}),habits_class:()=>null,reteach_plan:()=>null,mistake_fixes_class:()=>cls()}); v=await mount(db,'GapsTab',{assignment:{class:'9',section:'X'},role:'Teacher'});
  assert.deepEqual([...v.el.querySelectorAll('[data-seg-group=gap-view] button')].map(b=>b.dataset.seg),['gaps','habits','reteach','fixes']); await press(v.el.querySelector('[data-seg=fixes]'),'fixes'); has(v.el.textContent,['Fixes for shared mistakes']);
  console.log('4 ok  Learning gaps opens the fixes of the class');
  process.exit(0);
})().catch(e=>{ console.error(e); process.exit(1); });
