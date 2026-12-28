// The whole page, as it is served: sign-in restore, the home screen each role lands on, the bottom bar,
// and the shortcuts from Today into the tools.
const fs=require('fs'), path=require('path'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const src=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const code=babel.transformSync(src,{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
const say=console.error.bind(console);
const React=require('react'), RDC=require('react-dom/client'), {act}=require('react-dom/test-utils');
const MAP=fs.readFileSync(path.join(__dirname,'..','img','concept-map-1.json'),'utf8');
function chain(result){ const p=new Proxy(function(){},{ get:(t,k)=> k==='then' ? (res,rej)=>Promise.resolve(result).then(res,rej)
  : (k==='single'||k==='maybeSingle') ? ()=>Promise.resolve({data:Array.isArray(result.data)?(result.data[0]||null):result.data,error:null}) : ()=>p }); return p; }
// biz_001.mistake_links as the page asks for it: .select(cols).or('a.eq.x,b.eq.x') or .in(col, ids)
function linkRows(rows,calls){ let f=()=>true, cols=[]; const q={ select:(c)=>{ cols=c.split(','); return q; }, or:(s)=>{ const p=s.split(',').map(x=>x.split('.eq.')); f=r=>p.some(([k,v])=>r[k]===v); return q; }, in:(k,l)=>{ f=r=>l.includes(r[k]); return q; },
  then:(res,rej)=>{ calls.push(['mistake_links read',cols]); return (boot.offline?Promise.reject(new Error('offline')):Promise.resolve({data:rows.filter(f).map(r=>Object.fromEntries(cols.map(c=>[c,r[c]]))),error:null})).then(res,rej); } }; return q; }
async function boot(role, rpc){
  const dom=new JSDOM('<!doctype html><html><body><div id="loading"></div><div id="root"></div></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
  global.window=dom.window; global.document=dom.window.document; global.IS_REACT_ACT_ENVIRONMENT=true;
  Object.defineProperty(global,'navigator',{value:dom.window.navigator,configurable:true});
  const calls=[]; let signedOut=false;
  const db={ calls,
    auth:{ getSession:()=>Promise.resolve({data:{session:signedOut?null:{user:{id:'u1'}}},error:null}),
      onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}}), signOut:()=>{ signedOut=true; return Promise.resolve({error:null}); },
      signInWithPassword:()=>Promise.resolve({data:{session:{user:{id:'u1'}}},error:null}) },
    rpc:(n,a)=>{ calls.push([n,a]); const all=Object.assign({get_user_role:()=>role},rpc); return Promise.resolve({data:all[n]?all[n](a):null,error:null}); },
    from:(tbl)=>tbl==='mistake_links'?linkRows(rpc.mistake_links||[],calls):chain({data:tbl==='teacher_assignments'?[{class:'9',section:'A',role:'Subject Teacher'},{class:'9',section:'B',role:'Subject Teacher'}]:tbl==='student_profiles'?[{class:'9'}]:[],error:null}),
    storage:{ from:()=>chain({data:[],error:null}) }, functions:{ invoke:()=>Promise.resolve({data:null,error:null}) } };
  dom.window.supabase={ createClient:()=>db };
  dom.window.fetch=(u)=>{ calls.push(['fetch',u]); return boot.offline ? Promise.reject(new Error('offline')) : Promise.resolve({ok:true,json:()=>Promise.resolve(JSON.parse(MAP))}); };
  const errors=[]; const orig=console.error; console.error=(...a)=>{ errors.push(a.map(String).join(' ')); };
  await act(async()=>{ new Function('React','ReactDOM','window','document','navigator','localStorage',code)(React,RDC,dom.window,dom.window.document,dom.window.navigator,dom.window.localStorage); });
  const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,60)); });
  await wait(); await wait(); console.error=orig;
  const el=dom.window.document.getElementById('root');
  const click=async(t,exact)=>{ const b=[...el.querySelectorAll('button')].find(x=>exact?x.textContent===t:x.textContent.includes(t)); assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|'));
    await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
  const nav=()=>[...el.querySelectorAll('button[data-nav]')].map(b=>b.textContent);
  return {dom,el,db,click,nav,errors,crashed:()=>errors.filter(e=>/Error: Uncaught|The above error occurred|is not defined|Cannot read prop/.test(e))};
}
const period=(o)=>Object.assign({period:2,class:'9',section:'B',subject_id:'soc',subject_name:'Social Studies',students:20,marked:0,absent:0,late:0,homework_today:0,recording:null},o);
(async()=>{
  // 1. A teacher lands on Today, not on the tools.
  let a=await boot('Teacher',{teacher_today:()=>({date:'2026-12-09',weekday:3,max_period:7,timetable_slots:3,to_review:0,periods:[period({})],classes:[{class:'9',section:'A',students:25,periods_marked:[]},{class:'9',section:'B',students:20,periods_marked:[]}]})});
  assert.deepEqual(a.crashed(),[]); let t=a.el.textContent;
  assert.ok(t.includes('Today') && t.includes('Period 2') && t.includes('Class 9-B') && t.includes('Mark attendance') && !a.el.querySelector('[role=tablist][aria-label=Tools]'),t.slice(0,400));
  assert.deepEqual(a.nav(),['Today','Classes','Ask','All tools','Analytics']);
  // Ask: a teacher types a question, the service is called once with her question and the last turns, the answer is shown.
  const asked=[], invoke0=a.db.functions.invoke; a.db.functions.invoke=(fn,o)=>{ asked.push([fn,o.body]); return Promise.resolve({data:asked.length===1?{heard:'How many are absent in 9 B today',language:'en',answer:'Two students are absent in 9 B today.'}:{error:'Ask is busy. Try again in a minute.'},error:null}); };
  await a.click('Ask',true); let at=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(at.includes('Telugu, Hindi or English') && at.includes('Ask where students cannot hear') && at.includes('Tap, ask, then tap again'),at.slice(0,300));
  // this file loads the page tools before a browser window exists, so a typed key cannot be faked; the box's own change handler is called instead
  const askType=async(v)=>{ const i=a.el.querySelector('#ask-typed'); const k=Object.keys(i).find(x=>x.startsWith('__reactProps')); await act(async()=>{ i[k].onChange({ target:{ value:v } }); }); };
  const askSend=async()=>{ await act(async()=>{ a.el.querySelector('[data-ask="send"]').dispatchEvent(new a.dom.window.MouseEvent('click',{bubbles:true})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,60)); }); };
  assert.ok(a.el.querySelector('[data-ask="send"]').disabled,'nothing to send yet');
  await askType('How many are absent in 9B today?'); await askSend(); at=a.el.textContent;
  assert.equal(asked.length,1); assert.equal(asked[0][0],'teacher-ai'); assert.deepEqual(asked[0][1],{history:[],text:'How many are absent in 9B today?'});
  assert.ok(at.includes('Two students are absent in 9 B today.') && at.includes('How many are absent in 9 B today') && at.includes('Hear again'),at.slice(0,500));
  await askType('And in 9A?'); await askSend(); at=a.el.textContent;
  assert.deepEqual(asked[1][1].history,[{role:'user',content:'How many are absent in 9 B today'},{role:'assistant',content:'Two students are absent in 9 B today.'}]);
  assert.ok(at.includes('Ask is busy. Try again in a minute.'),'a refusal from the service is shown as it is'); assert.deepEqual(a.crashed(),[]);
  a.db.functions.invoke=invoke0; await a.click('Today',true); assert.ok(a.el.textContent.includes('Mark attendance'));
  console.log('2b ok  teacher: Ask sends the typed question once, shows what was heard and the answer, and shows a refusal');
  // Stage 36: Today carries every tool, under one name each, with no row to swipe
  assert.equal(a.el.querySelectorAll('[role=tablist][aria-label="All tools"] [data-tool]').length,13,'thirteen tools on Today'); assert.ok(!a.el.querySelector('.os-tabs'));
  const press=async(q)=>{ const b=a.el.querySelector(q); assert.ok(b,'no '+q); await act(async()=>{ b.dispatchEvent(new a.dom.window.MouseEvent('click',{bubbles:true})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,60)); }); };
  // the homework line of the Class 9-B card opens the tools on Class 9-B with Homework chosen
  await press('.td-class[data-class="9-B"] [data-tool=homework]'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('Homework') && t.includes('All tools') && !t.includes('Mark attendance'));
  const sel=[...a.el.querySelectorAll('select')].find(s=>[...s.options].some(o=>o.textContent.includes('Class 9-B'))); assert.equal(sel.value,'1','working on Class 9-B');
  const tab=(label)=>[...a.el.querySelectorAll('button')].find(b=>b.textContent.trim()===label);
  const open=(n)=>a.el.querySelector('[data-tool='+n+'][aria-selected=true]'); assert.ok(open('homework') && !open('marks'),'Homework is the open tool');
  await a.click('Today',true); assert.ok(a.el.textContent.includes('Mark attendance') && !a.el.querySelector('[aria-label=Tools]'));
  // an open tool keeps the whole menu on the page, and the recordings line of a card lands on Recordings
  await press('.td-class[data-class="9-B"] [data-tool=sakha]'); assert.ok(open('sakha')); assert.deepEqual(a.crashed(),[]);
  assert.equal(a.el.querySelectorAll('.tm-small [data-tool]').length,13,'the short menu shows every tool'); assert.ok(!a.el.querySelector('.os-tabs'),'no row of tabs above a tool');
  await a.click('Fixes',true); assert.ok(open('fixes') && a.el.querySelector('h1').textContent==='Fixes'); assert.deepEqual(a.crashed(),[]);
  await a.click('Today',true); await a.click('All tools',true);
  assert.equal(a.el.querySelectorAll('[data-tool]').length,13,'All tools opens on thirteen tiles'); assert.deepEqual([...a.el.querySelectorAll('.tm-group > small')].map(x=>x.textContent),['Every day','Exams and gaps','Syllabus and questions','School']); assert.ok(!a.el.querySelector('[data-tool][aria-selected=true]'),'no tool is open yet');
  await a.click('House points',true); assert.ok(open('house')); await a.click('All tools',true); assert.ok(!open('house'),'All tools leads back to the tiles'); assert.deepEqual(a.crashed(),[]);
  // signing out removes the class lists kept on the phone, keeps unsent attendance
  a.dom.window.localStorage.setItem('pathshala.classLists.v1','{"u1|9|A":{"students":[]}}'); a.dom.window.localStorage.setItem('pathshala.attendanceQueue.v1','[{"id":"k@1","key":"k","uid":"u1","args":{}}]');
  await a.click('Logout'); assert.equal(a.dom.window.localStorage.getItem('pathshala.classLists.v1'),null); assert.ok(a.dom.window.localStorage.getItem('pathshala.attendanceQueue.v1'));
  assert.ok(a.el.querySelector('input#login-id'),'back on the sign-in screen');
  console.log('1 ok  teacher lands on Today; shortcuts open the right tool on the right class; logout clears class lists');

  // 2. The principal lands on Needs attention.
  a=await boot('Principal',{principal_today:()=>({date:'2026-12-09',school_day:true,sections_total:22,absent_today:0,attendance_missing:[{class:'9',section:'A',students:25}],absent_streak:[],teachers_absent:[],
    approvals:{students:0,syllabus:0},recordings:{failed:0,stuck:0,waiting_teacher:0},fees_overdue:{students:0,installments:0},usage:{teachers:25,signed_in_week:1,timetable_set:0,rows:[]}}),
    school_classes:()=>[{class:'9',section:'A',students:25,class_teacher:null,periods_today:2,absent_today:1,att_present:90,att_periods:100,gaps_live:0,gaps_ready:0},
      {class:'9',section:'T',students:5,class_teacher:'Ms Rao',periods_today:0,absent_today:0,att_present:0,att_periods:0,gaps_live:13,gaps_ready:0}],
    class_page:(x)=>({class:x.p_class,section:x.p_section,date:'2026-12-09',whole_class:true,class_teacher:'Ms Rao',
      students:[1,2,3,4,5].map(i=>({id:'s'+i,name:'TEST Student '+['One','Two','Three','Four','Five'][i-1],roll_number:String(i),house:'Red',has_login:i===1,att_present:i===1?5:0,att_periods:i===1?10:0,absent_today:false,gaps_live:i===1?4:0,gaps_ready:0})),
      subjects:[{subject_id:'m',subject:'Mathematics',teacher:'Sujatha'},{subject_id:'e',subject:'English',teacher:null}],today:[],
      exams:[{subject:'Mathematics',exam:'Class Test',date:'2026-12-07',students:4,score:44,max:64}],
      papers:[{id:'p1',paper_no:1,subject:'Mathematics',exam:'Class Test',date:'2026-12-07',title:'TEST paper: Polynomials',status:'locked',approval:'not_needed',marked:4}],
      homework:[],gaps:{open:13,practising:0,ready:0,closed:0},recordings_30:0}),
    student_page:()=>({whole_record:true,student:{id:'s1',name:'TEST Student One',class:'9',section:'T',roll_number:'1',house:'Red',admission_number:'TEST01',login_id:'TEST01',has_login:true,last_sign_in:null,
        parent:{name:'TEST Parent',login_id:'PTEST01',has_login:true,last_sign_in:null},house_points:0},
      attendance:{periods:0,present:0,absent:0,late:0,leave:0,days:0,last_date:null},days:[],
      marks:[{subject:'Mathematics',exam:'Class Test',date:'2026-12-07',score:10,max:16,class_score:44,class_max:64}],homework:[],
      gaps:[{id:'g1',topic:'Degree of a polynomial',subject:'Mathematics',chapter_no:2,status:'open',codes:[{code:'CON',meaning:'Concept not understood'}],attempts:0,passes:0,bank:0}]}),
    student_progress:()=>({class:'9',section:'T',exams:[{date:'2026-12-07',exam:'Class Test',subject:'Mathematics',score:10,max:16}],
      topics:[{subject:'Mathematics',chapter_no:2,topic:'Degree of a polynomial',times_tested:1,score:0,max:1,state:'open'},{subject:'Mathematics',chapter_no:2,topic:'Recognise a polynomial',times_tested:1,score:1,max:1,state:'strong'}],
      months:[{month:'2026-12',opened:4,closed:0,quizzes:0}]})});
  assert.deepEqual(a.crashed(),[]); t=a.el.textContent;
  assert.ok(t.includes('Needs attention') && t.includes('Attendance not marked1 of 22') && t.includes('1 of 25'),t.slice(0,400));
  assert.deepEqual(a.nav(),['Attention','School','Staff','All tools','Analytics']);
  assert.ok(t.includes('AnalyticsTeachers, students and classes'));
  // School = the class pages, not the teacher's entry screens
  await a.click('School',true); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('2 classes, 30 students') && t.includes('Learning gaps') && t.includes('9-T') && t.includes('No attendance yet') && t.includes('13 topics to fix') && !t.includes('Teacher Admin Panel'),t.slice(0,500));
  await a.click(new Date().getDay()===0 ? '9-T5 students' : '9-TNot marked today');   // nobody marks on a Sunday
  t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('Class 9-T') && t.includes('Class teacher: Ms Rao') && t.includes('1. TEST Student One') && t.includes('50% present') && t.includes('4 topic(s) to fix'),t.slice(0,600));
  await a.click('Teachers'); t=a.el.textContent; assert.ok(t.includes('Mathematics') && t.includes('No teacher') && t.includes('Change this in Staff'));
  await a.click('Exams'); t=a.el.textContent; assert.ok(t.includes('class average 69%') && t.includes('TEST paper') && t.includes('4 of 5 (80%) sheets marked'),t.slice(0,900));
  await a.click('Students 5'); await a.click('TEST Student One'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  // Stage 27: numbers and one chart first, then one tab at a time.
  assert.ok(t.includes('Class 9-T · Roll 1 · Red House') && t.includes('63%in exams10 of 16 marks') && t.includes('1topic to fix') && t.includes('Class Test · class average 69%')
    && t.includes('FIX THESE FIRST') && t.includes('Degree of a polynomial') && t.includes('No quiz taken yet') && !t.includes('Student login') && !t.includes('Strength map'),t.slice(0,1200));
  await a.click('Degree of a polynomial'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('To practise') && t.includes('Mistake: Concept not understood') && t.includes('practice questions for this topic are not ready yet'),t.slice(0,1200));
  await a.click('Exams',true); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('10 of 16 (63%)') && t.includes('class average 69%') && t.includes('Strength map') && t.includes('2 topics tested · 1 strong or fixed · 1 to fix'),t.slice(0,1200));
  await a.click('Mistakes',true); assert.ok(a.el.textContent.includes('No exam has been marked question by question yet')); assert.deepEqual(a.crashed(),[]);
  await a.click('Record',true); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('Student login: TEST01') && t.includes('never signed in') && t.includes('Parent: TEST Parent') && t.includes('No homework has been set'),t.slice(0,1200));
  await a.click('Class',true); assert.ok(a.el.textContent.includes('Class teacher: Ms Rao'));
  await a.click('All classes',true); assert.ok(a.el.textContent.includes('2 classes, 30 students'));
  // school tools: the principal gets no Marks, Attendance or Homework entry tabs
  await a.click('Exams',true); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('Exam papers') && a.el.querySelector('button[data-tool="exams"]').getAttribute('aria-pressed')==='true' && !a.el.querySelector('button[data-tool="marks"]') && !a.el.querySelector('button[data-tool="attend"]') && a.el.querySelector('button[data-tool="gaps"]'),t.slice(0,400));
  assert.deepEqual(a.nav(),['Attention','School','Staff','All tools','Analytics']);
  await a.click('School',true); assert.ok(a.el.textContent.includes('2 classes, 30 students'));
  // Stage 36: the principal has All tools in the same place as a teacher, with the same names in the same order, less the three entry tools
  await a.click('All tools',true); assert.deepEqual(a.crashed(),[]);
  assert.deepEqual([...a.el.querySelectorAll('[data-tool]')].map(b=>b.textContent),['Recordings','Exams','Learning gaps','Syllabus','Concept map','Questions','Mistake map','House points','Events']);
  assert.ok(!a.el.querySelector('[data-tool][aria-selected=true]') && a.el.querySelector('h1').textContent==='All tools');
  await a.click('Mistake map',true); assert.ok(a.el.querySelector('[data-tool=mistakes][aria-selected=true]') && a.el.querySelector('h1').textContent==='Mistake map'); assert.deepEqual(a.crashed(),[]);
  await a.click('All tools'); assert.ok(!a.el.querySelector('[data-tool][aria-selected=true]'),'back to the menu');
  // from Needs attention, a class chip opens that class
  await a.click('Attention',true); assert.ok(a.el.textContent.includes('Needs attention'));
  await a.click('Attendance not marked'); { const chip=a.el.querySelector('[data-need="missing"] .os-chips button'); assert.equal(chip.textContent,'9-A'); await act(async()=>{ chip.dispatchEvent(new a.dom.window.MouseEvent('click',{bubbles:true})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,60)); }); }
  assert.ok(a.el.textContent.includes('Class 9-A') && a.el.textContent.includes('Class teacher'),'the chip opens the class page'); assert.deepEqual(a.crashed(),[]);
  console.log('2 ok  principal: Needs attention, School = class pages, class -> student -> back, tools without entry tabs, chips open classes');

  // 3. Students, parents and office staff are where they were.
  a=await boot('Student',{family_overview:()=>({role:'Student',house_totals:[],children:[]})});
  assert.deepEqual(a.crashed(),[]); assert.ok(a.el.textContent.includes('No student record linked yet')); assert.deepEqual(a.nav(),['Home','Houses','Study','Events']);
  a=await boot('Parent',{family_overview:()=>({role:'Parent',house_totals:[],children:[]})});
  assert.deepEqual(a.crashed(),[]); assert.ok(a.el.textContent.includes('No child linked yet')); assert.deepEqual(a.nav(),['My Child','Study','Events']);
  a=await boot('Principal',{}); assert.ok(!a.nav().includes('Ask'),'Ask is for teachers only');
  a=await boot('Admin_team',{});
  assert.deepEqual(a.crashed(),[]); assert.ok(a.el.textContent.includes('This login is for the school office'));
  console.log('3 ok  student, parent and office logins open as before');

  // 4. The concept map: the file is whole, every arrow goes one way, and each login can walk it. Nothing is saved.
  const map=JSON.parse(MAP), T=map.topics; assert.equal(map.chapters.length,284); assert.equal(T.length,2491); assert.equal(T.reduce((n,x)=>n+x[2].length,0),2936);
  T.forEach((x,i)=>{ assert.ok(x[1].length<=72 && (!x[3] || x[3].length>x[1].length),'a title that fits: '+x[1]); assert.ok(map.chapters[x[0]] && x[1] && x[2].every(n=>T[n] && n!==i),'topic '+i); assert.ok(map.chapters[x[0]][0]>=Math.max(6,...x[2].map(n=>map.chapters[T[n][0]][0])),'a topic never needs one from a later class: '+x[1]); });
  const state=new Array(T.length).fill(0), loop=(i)=>{ if (state[i]===1) return true; if (state[i]===2) return false; state[i]=1; const hit=T[i][2].some(loop); state[i]=2; return hit; };
  assert.ok(!T.some((x,i)=>loop(i)),'no topic leads back to itself');
  const osm=T.findIndex(x=>x[1]==='Osmosis: endosmosis and exosmosis'), leads=T.map((x,i)=>x[2].includes(osm)?i:-1).filter(i=>i>=0); assert.ok(osm>0 && T[osm][2].length===2 && leads.length===8);
  const tap=async(b,q)=>{ const n=b.el.querySelector(q); assert.ok(n,'nothing at '+q); await act(async()=>{ n.dispatchEvent(new b.dom.window.MouseEvent('click',{bubbles:true})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,60)); }); };
  const side=(b,n)=>[...b.el.querySelectorAll('[data-side='+n+'] [data-topic]')].map(x=>Number(x.getAttribute('data-topic'))).sort((x,y)=>x-y);
  a=await boot('Teacher',{teacher_today:()=>({date:'2026-12-09',weekday:3,max_period:7,timetable_slots:0,to_review:0,periods:[],classes:[]})}); const writes=a.db.calls.length;
  await a.click('All tools',true); await tap(a,'[data-tool=concepts]'); assert.deepEqual(a.crashed(),[]); t=a.el.textContent;
  assert.ok(t.includes('Concept map') && t.includes('Real Numbers') && a.db.calls.filter(c=>c[0]==='fetch').length===1,t.slice(0,300));
  await tap(a,'[data-chip="Biological Science"]'); await tap(a,'[data-chapter="4"]'); await tap(a,'[data-topic="'+osm+'"]'); assert.deepEqual(a.crashed(),[]);
  assert.equal(a.el.querySelector('[data-topic-now]').getAttribute('data-topic-now'),String(osm)); assert.deepEqual(side(a,'needs'),T[osm][2]); assert.deepEqual(side(a,'leads'),leads);
  assert.ok(a.el.textContent.includes('Class 10, chapter 3') && a.el.textContent.includes('No teacher has checked the links yet'));
  await tap(a,'[data-side=leads] [data-topic="'+leads[7]+'"]'); assert.ok(side(a,'needs').includes(osm),'the next topic points back'); await a.click('Back to the last topic'); assert.equal(a.el.querySelector('[data-topic-now]').getAttribute('data-topic-now'),String(osm));
  await a.click('All the way back'); assert.ok(a.el.querySelectorAll('[data-fold=roots] .pg-row').length>2); await a.click('Chapter 4'); assert.ok(!a.el.querySelector('[data-topic-now]'));
  assert.ok(!a.db.calls.slice(writes).some(c=>/set|save|give|submit|decide/.test(c[0])),'reading the map saves nothing');
  const syl={get_syllabus:()=>[{chapter_id:'c4',class:9,subject:'Biological Science',chapter_no:4,chapter_name:map.chapters[T[osm][0]][3],parts:[]},{chapter_id:'e1',class:9,subject:'English',chapter_no:1,chapter_name:'A chapter',parts:[]}]};
  for (const role of ['Student','Parent']) {
    a=await boot(role,Object.assign({family_overview:()=>({role,house_totals:[],children:[]})},syl)); await a.click('Study',true); assert.deepEqual(a.crashed(),[]);
    await a.click('Concept map'); assert.ok(a.el.textContent.includes('Tap a topic') || a.el.querySelector('[data-chapter]')); await a.click('Back',true);
    await tap(a,'.os-rows [data-need="English"] .os-row'); await tap(a,'.os-rows .os-row'); assert.ok(!a.el.textContent.includes('Concept map'),'no map for a language'); await a.click('Back',true); await a.click('Back',true);
    await tap(a,'.os-rows [data-need="Biological Science"] .os-row'); await tap(a,'.os-rows .os-row'); await a.click('Concept map',true); await tap(a,'[data-topic="'+osm+'"]'); assert.deepEqual(a.crashed(),[]);
    assert.deepEqual(side(a,'needs'),T[osm][2]); assert.deepEqual(side(a,'leads'),leads);
  }
  boot.offline=true; a=await boot('Student',Object.assign({family_overview:()=>({role:'Student',house_totals:[],children:[]})},syl)); await a.click('Study',true); await a.click('Concept map'); assert.ok(a.el.textContent.includes('could not be loaded') && a.el.textContent.includes('Try again'));
  boot.offline=false; await a.click('Try again'); assert.ok(a.el.querySelector('[data-chapter]')); assert.deepEqual(a.crashed(),[]);
  console.log('4 ok  concept map: 2,491 topics, 2,936 links, no loops; teacher, student and parent walk it both ways; no signal is said plainly');

  // 5. The question bank: teacher and principal read a topic's questions with the right answer and the mistakes; nobody else has the page; nothing is saved.
  const bank=(x)=>!x.p_topic ? [{id:'t1',name:'Osmosis',questions:2,open:1},{id:'t2',name:'VSEPR theory: electron pairs as charge clouds that repel and stay as far apart as possible, and the shapes of five molecules',questions:0,open:0}]
    : x.p_topic==='t2' ? [] : [{id:'q1',text:'Which way does water move?',hint:'Think of the membrane.',level:'Easy',open:true,options:[{label:'A',text:'In',right:true,mistake:null},{label:'B',text:'Out',right:false,mistake:'Turns the direction round'},{label:'C',text:'Both',right:false,mistake:'Turns the direction round'},{label:'D',text:'Neither',right:false,mistake:'Thinks nothing moves'}]},
      {id:'q2',text:'A second question',hint:null,level:'Hard',open:false,options:[{label:'A',text:'x',right:false,mistake:'M'},{label:'B',text:'y',right:true,mistake:null}]}];
  const chs=()=>[{chapter_id:'c4',class:9,subject:'Biological Science',chapter_no:4,chapter_name:'Plasma membrane',parts:[],sub_concept_count:2},{chapter_id:'e1',class:9,subject:'English',chapter_no:1,chapter_name:'A lesson',parts:[]}];
  a=await boot('Teacher',{teacher_today:()=>({date:'2026-12-09',weekday:3,max_period:7,timetable_slots:0,to_review:0,periods:[],classes:[]}),get_syllabus:chs,question_bank_read:(x)=>{ if (boot.offline && !x.p_topic) throw new Error('boom'); return bank(x); }}); const w5=a.db.calls.length;
  await a.click('All tools',true); await tap(a,'[data-tool=questions]'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]); assert.ok(t.includes('Plasma membrane') && !t.includes('English') && t.includes('No teacher has checked these questions yet'),t.slice(0,400));
  await tap(a,'[data-chapter="4"]'); t=a.el.textContent; assert.ok(t.includes('2 questions, 1 open to students') && t.includes('VSEPR theory') && !t.includes('charge clouds') && t.includes('No questions yet'),t.slice(0,400));
  await tap(a,'[data-topic=t1]'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]); assert.equal(a.el.querySelectorAll('[data-question]').length,2);
  assert.equal(a.el.querySelector('[data-question=q1] li.right').textContent,'AInRight answer'); assert.ok(t.includes('B, C show this mistake. Turns the direction round') && t.includes('D shows this mistake. Thinks nothing moves') && t.includes('Hint for the student. Think of the membrane.') && t.includes('Not open to students'),t.slice(0,600));
  assert.ok(![...a.el.querySelectorAll('[data-bank] button')].some(b=>/approve|edit|delete|save/i.test(b.textContent)),'reading only');
  await a.click('Topics',true); await tap(a,'[data-topic=t2]'); t=a.el.textContent; assert.ok(t.includes('No questions on this topic yet') && t.includes('charge clouds')); await a.click('Topics',true); await a.click('Chapters',true); assert.ok(a.el.querySelector('[data-chapter="4"]'));
  boot.offline=true; await tap(a,'[data-chapter="4"]'); assert.ok(a.el.textContent.includes('Check your connection')); boot.offline=false; await a.click('Chapters',true); assert.ok(a.el.querySelector('[data-chapter="4"]') && !a.el.textContent.includes('Check your connection'),'going back clears the error');
  assert.ok(a.db.calls.slice(w5).every(c=>/^(get_|question_bank_read|teacher_today|class_page|fetch|activity_log)/.test(c[0])),'reads only: '+a.db.calls.slice(w5).map(c=>c[0]).join());
  a=await boot('Teacher',{teacher_today:()=>({date:'2026-12-09',weekday:3,max_period:7,timetable_slots:0,to_review:0,periods:[],classes:[]}),get_syllabus:()=>{ throw new Error('boom'); }}); await a.click('All tools',true); await tap(a,'[data-tool=questions]'); assert.ok(a.el.textContent.includes('Check your connection') && a.el.textContent.includes('Try again'));
  a=await boot('Student',{family_overview:()=>({role:'Student',house_totals:[],children:[]})}); await a.click('Study',true); assert.ok(!a.el.querySelector('[data-bank]') && !a.db.calls.some(c=>c[0]==='question_bank_read'));
  console.log('5 ok  question bank: right answer, mistakes grouped, hint, closed questions named; reading only; not in the student login');

  // 6. The mistake map: the file is whole and goes one way; a teacher walks it both ways and sees the whole journey; reading only; not for students.
  const QG=path.join(__dirname,'..','tools','core','qgen'), L=fs.readFileSync(path.join(QG,'mistake_map','all_links.tsv'),'utf8').trim().split('\n').map(x=>x.split('\t'));
  assert.equal(L.length,5394); assert.equal(new Set(L.map(x=>x[0]+' '+x[1])).size,5394); assert.ok(L.every(x=>x.length===4 && /^[01]$/.test(x[2]) && x[3].length>14 && x[0]!==x[1]));
  const cls={}; fs.readdirSync(path.join(QG,'batches')).filter(f=>f.endsWith('.json')).forEach(f=>{ const b=JSON.parse(fs.readFileSync(path.join(QG,'batches',f),'utf8')); b.topics.forEach(x=>x.mistakes.forEach(m=>{ cls[m.code]=b.class; })); });
  assert.ok(L.every(x=>cls[x[0]] && cls[x[1]] && cls[x[0]]<=cls[x[1]]),'both mistakes exist and a link never goes back a class');
  const nx={}, st={}; L.forEach(x=>{ (nx[x[0]]=nx[x[0]]||[]).push(x[1]); }); const round=(c)=>{ if (st[c]===1) return true; if (st[c]===2) return false; st[c]=1; const h=(nx[c]||[]).some(round); st[c]=2; return h; }; assert.ok(!Object.keys(nx).some(round),'no mistake leads back to itself');
  const sql=fs.readFileSync(path.join(__dirname,'..','sql','068_mistake_links.sql'),'utf8'); assert.ok(/ENABLE ROW LEVEL SECURITY/.test(sql) && /REVOKE ALL ON biz_001\.mistake_links FROM PUBLIC, anon, authenticated;\s*GRANT SELECT ON biz_001\.mistake_links TO authenticated;/.test(sql));
  const end={ a:['a','Takes 0 as a counting number','ta','Whole numbers','c6'], b:['b','Drops the sign of a negative number','t1','Integers on the number line','c7'], c:['c','Adds the powers of unlike bases','t2','Laws of exponents','c7'], d:['d','Loses a root of the equation','td','Quadratic equations','c10'] };
  const lk=(f,g,why)=>{ const o={why}; [['from',end[f]],['to',end[g]]].forEach(([s,e])=>{ o[s+'_mistake_id']=e[0]; o[s+'_mistake']=e[1]; o[s+'_topic_id']=e[2]; o[s+'_topic']=e[3]; o[s+'_chapter_id']=e[4]; }); return o; };
  const links=[lk('a','b','Why a to b'),lk('b','c','Why b to c'),lk('c','d','Why c to d')];
  const chs6=(x)=>[{chapter_id:'c6',class:6,subject:'Mathematics',chapter_no:2,chapter_name:'Whole Numbers',sub_concept_count:1},{chapter_id:'c7',class:9,subject:'Mathematics',chapter_no:1,chapter_name:'Integers',sub_concept_count:3},{chapter_id:'c10',class:10,subject:'Mathematics',chapter_no:5,chapter_name:'Quadratic Equations',sub_concept_count:1},{chapter_id:'e1',class:9,subject:'English',chapter_no:1,chapter_name:'A lesson'}];
  const mine6={teacher_today:()=>({date:'2026-12-09',weekday:3,max_period:7,timetable_slots:0,to_review:0,periods:[],classes:[]}),get_syllabus:chs6,question_bank_read:()=>[{id:'t1',name:'Integers on the number line',questions:12,open:12},{id:'t2',name:'Laws of exponents',questions:12,open:12},{id:'t3',name:'A quiet topic',questions:12,open:12}],mistake_links:links};
  const ids=(b,n)=>[...b.el.querySelectorAll('[data-side='+n+'] [data-mistake]')].map(x=>x.getAttribute('data-mistake')).join();
  a=await boot('Teacher',mine6); const w6=a.db.calls.length;
  await a.click('All tools',true); await tap(a,'[data-tool=mistakes]'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]); assert.ok(t.includes('Mistake map') && t.includes('Integers') && !t.includes('English') && t.includes('No teacher has checked these links yet'),t.slice(0,400));
  await tap(a,'[data-chapter="1"]'); t=a.el.textContent; assert.ok(t.includes('1 linked mistake') && t.includes('A quiet topicNo links yet'),t.slice(0,400));
  await tap(a,'[data-topic=t1]'); t=a.el.textContent; assert.ok(t.includes('Drops the sign of a negative numberCan come from 1 mistake, can lead to 1 mistake'),t.slice(0,400));
  await tap(a,'[data-mistake=b]'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]); assert.equal(a.el.querySelector('[data-mistake-now]').getAttribute('data-mistake-now'),'b'); assert.equal(ids(a,'from'),'a'); assert.equal(ids(a,'to'),'c');
  assert.ok(t.includes('Why a to b') && t.includes('Why b to c') && t.includes('Whole numbers. Class 6, chapter 2') && t.includes('Integers on the number line. Class 9, Mathematics, chapter 1'),t.slice(0,700));
  await a.click('Show the whole journey'); assert.equal([...a.el.querySelectorAll('[data-journey=from] .pg-row')].length,1); assert.equal([...a.el.querySelectorAll('[data-journey=to] .pg-row')].length,2); assert.ok(a.el.querySelector('[data-journey=to]').textContent.includes('Class 10Loses a root of the equation'));
  await tap(a,'[data-side=to] [data-mistake=c]'); assert.equal(ids(a,'from'),'b'); assert.equal(ids(a,'to'),'d'); assert.ok(!a.el.querySelector('[data-journey]'),'the journey belongs to one mistake');
  await tap(a,'[data-side=to] [data-mistake=d]'); assert.ok(a.el.textContent.includes('No later mistake is linked to this one')); await a.click('Back to the previous mistake'); await a.click('Back to the previous mistake'); assert.equal(a.el.querySelector('[data-mistake-now]').getAttribute('data-mistake-now'),'b');
  boot.offline=true; await a.click('Show the whole journey'); assert.ok(a.el.textContent.includes('Could not load the journey')); await tap(a,'[data-side=to] [data-mistake=c]'); assert.ok(a.el.textContent.includes('Could not load the mistake map. Check your connection')); await a.click('Try again'); boot.offline=false; await a.click('Try again'); assert.equal(ids(a,'to'),'d');
  boot.offline=true; await tap(a,'[data-side=to] [data-mistake=d]'); await a.click('Try again'); await a.click('Back to the previous mistake'); boot.offline=false; await a.click('Try again'); await a.click('Back to the previous mistake'); await a.click('Mistakes',true); assert.ok(a.el.querySelector('[data-mistakes=list] [data-mistake=b]') && !a.el.textContent.includes('No mistake in this topic'),'a failed try leaves the chapter as it was'); await a.click('Topics',true); await tap(a,'[data-topic=t3]'); assert.ok(a.el.textContent.includes('No mistake in this topic is linked')); await a.click('Topics',true); await a.click('Chapters',true); assert.ok(a.el.querySelector('[data-mistakes=chapters]')); assert.deepEqual(a.crashed(),[]);
  assert.ok(a.db.calls.slice(w6).every(c=>/^(get_|question_bank_read|mistake_links read|teacher_today|class_page|fetch|activity_log)/.test(c[0])),'reads only: '+a.db.calls.slice(w6).map(c=>c[0]).join());
  a=await boot('Student',{family_overview:()=>({role:'Student',house_totals:[],children:[]})}); await a.click('Study',true); assert.ok(!a.el.querySelector('[data-mistakes]') && !a.el.textContent.includes('Mistake map') && !a.db.calls.some(c=>c[0]==='mistake_links read'));
  console.log('6 ok  mistake map: 5,394 links, no loops, never back a class; both ways, the whole journey, no signal; reading only; not in the student login');
  process.exit(0);
})().catch(e=>{ say('FAILED',e); process.exit(1); });
