// Stage 14: teacher Today, quick attendance (with and without internet), timetable, principal Needs attention, parent messages.
const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Change password'));
const HOUSES=src.slice(src.indexOf('const HOUSES = {'), src.indexOf('const font '));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const day=src.slice(src.indexOf('// ─── Day screens'), src.indexOf('// ─── Study / Learn Screen'));
assert.ok(day.length>5000,'day screens block not found');
const code=babel.transformSync(ui.replace(HOUSES,'')+HOUSES+err+day+'\nmodule.exports={TeacherToday,QuickAttendance,TimetableEditor,PrincipalToday,ParentMessages,attQueueAll,dayIsNetErr,dayMaxPeriod};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
let online=true; Object.defineProperty(dom.window.navigator,'onLine',{get:()=>online,configurable:true});
const UID='u-teacher';
function mk(rpc){ const calls=[]; return { calls, auth:{ getSession:()=>Promise.resolve({data:{session:{user:{id:UID}}}}) },
  rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; if(r&&r.__throw) return Promise.reject(new Error(r.__throw)); return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); } }; }
function load(db){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,setTimeout,clearTimeout); return mod.exports; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,40)); });
async function mount(db,name,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el);
  await act(async()=>{ root.render(React.createElement(M[name],props||{})); }); await wait(); return {el,M}; }
const btn=(el,t,exact)=>[...el.querySelectorAll('button')].find(x=>exact?x.textContent===t:x.textContent.includes(t));
const click=async(el,t,exact)=>{ const b=btn(el,t,exact); assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|')); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const clickLabel=async(el,l)=>{ const b=el.querySelector('button[aria-label="'+l+'"]'); assert.ok(b,'no button labelled '+l); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const pick=async(sel,v)=>{ await act(async()=>{ sel.value=v; sel.dispatchEvent(new dom.window.Event('change',{bubbles:true})); }); await wait(); };
const last=(db,n)=>{ const c=db.calls.filter(x=>x[0]===n); return c.length?c[c.length-1][1]:undefined; };
const kids=()=>[{student_id:'s1',name:'Asha Rao',roll_number:'1',status:null},{student_id:'s2',name:'Bala K',roll_number:'2',status:null},{student_id:'s3',name:'Chitra M',roll_number:'3',status:null}];
const today=(o)=>Object.assign({date:'2026-12-09',weekday:3,max_period:7,timetable_slots:0,to_review:0,periods:[],
  classes:[{class:'9',section:'A',students:3,periods_marked:[1]},{class:'9',section:'B',students:20,periods_marked:[]}]},o);
(async()=>{
  dom.window.localStorage.clear();
  // 1. No timetable yet: explain it, list the classes, take a period's attendance by tapping only the absent.
  let saved=null;
  let db=mk({teacher_today:()=>today({}), attendance_period_sheet:()=>({students:kids(),marked:0,can_save:true,max_period:7}),
    attendance_quick_mark:(a)=>{ saved=a; return {total:3,present:1,absent:1,late:1,other:0}; }});
  let v=await mount(db,'TeacherToday',{onOpenTool:()=>{}}); let t=v.el.textContent;
  assert.ok(/^\d{4}-\d\d-\d\d$/.test(last(db,'teacher_today').p_date),'asks for a local date');
  for (const x of ['Today','Wednesday, 9 Dec','Set your timetable once','Your classes','Class 9-A','Class 9-B']) assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  assert.ok(v.el.querySelector('button[aria-label="Class 9-A period 1, marked"]') && v.el.querySelector('button[aria-label="Class 9-A period 2"]'));
  await clickLabel(v.el,'Class 9-A period 2'); t=v.el.textContent;
  assert.deepEqual({c:last(db,'attendance_period_sheet').p_class,s:last(db,'attendance_period_sheet').p_section,p:last(db,'attendance_period_sheet').p_period},{c:'9',s:'A',p:2});
  for (const x of ['Class 9-A','Period 2, ','Everyone is present','1. Asha Rao','3 present, 0 absent']) assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  await click(v.el,'1. Asha Rao'); assert.ok(v.el.textContent.includes('2 present, 1 absent'));
  await click(v.el,'2. Bala K'); await click(v.el,'2. Bala K'); assert.ok(v.el.textContent.includes('1 present, 1 absent, 1 late'));
  await click(v.el,'3. Chitra M'); await click(v.el,'3. Chitra M'); await click(v.el,'3. Chitra M'); assert.ok(v.el.textContent.includes('1 present, 1 absent, 1 late'),'third tap returns to present');
  await click(v.el,'← Today'); assert.ok(v.el.textContent.includes('This attendance is not saved yet')); await click(v.el,'Keep working');
  const before=db.calls.filter(c=>c[0]==='teacher_today').length;
  await click(v.el,'Save attendance');
  assert.equal(saved.p_class,'9'); assert.equal(saved.p_section,'A'); assert.equal(saved.p_period,2); assert.deepEqual(saved.p_marks,{s1:'Absent',s2:'Late'}); assert.equal(saved.p_date,last(db,'teacher_today').p_date);
  assert.ok(v.el.textContent.includes('Attendance saved: 1 present, 1 absent, 1 late') && v.el.textContent.includes('Your classes'),'back on Today with a confirmation');
  assert.equal(db.calls.filter(c=>c[0]==='teacher_today').length,before+1,'Today reloads after a save');
  assert.ok(dom.window.localStorage.getItem('pathshala.classLists.v1').includes('Asha Rao'),'class list kept for offline use');
  console.log('1 ok  teacher with no timetable: classes, tap-only-absentees attendance, save');

  // 2. With a timetable: the next period first, then a card for each class of the day with its periods and what is open for it, then every tool.
  let jumps=[];
  db=mk({teacher_today:()=>today({timetable_slots:9,to_review:2,periods:[
    {period:1,class:'9',section:'A',subject_id:'soc',subject_name:'Social Studies',students:25,marked:25,absent:2,late:0,homework_today:1,recording:'confirmed'},
    {period:3,class:'9',section:'B',subject_id:'soc',subject_name:'Social Studies',students:20,marked:0,absent:0,late:0,homework_today:0,recording:null},
    {period:5,class:'8',section:'A',subject_id:null,subject_name:null,students:30,marked:0,absent:0,late:0,homework_today:0,recording:'needs_review'},
    {period:6,class:'9',section:'A',subject_id:'soc',subject_name:'Social Studies',students:25,marked:0,absent:0,late:0,homework_today:1,recording:null}]}),
    school_classes:()=>[{class:'9',section:'A',students:25,gaps_live:12,gaps_ready:3},{class:'9',section:'B',students:20,gaps_live:0,gaps_ready:0}],
    attendance_period_sheet:()=>({students:kids().map((k,i)=>Object.assign(k,{status:i===0?'Leave':'Present'})),marked:3,can_save:true})});
  v=await mount(db,'TeacherToday',{onOpenTool:(a,b,c)=>jumps.push([a,b,c])}); t=v.el.textContent;
  const tileOf=(n)=>v.el.querySelector('.td-class button[data-period="'+n+'"]'), card=(k)=>v.el.querySelector('.td-class[data-class="'+k+'"]');
  const press=async(b)=>{ assert.ok(b,'no such button'); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
  for (const x of ['1 of 4 periods marked','Next, Class 9-B','Period 3, Social Studies, 20 students','Mark attendance','2 recordings to check','My timetable','Your classes today','All tools']) assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  assert.ok(!t.includes('Set your timetable once'));
  // one card for each class, in the order of the day; a class with two periods today is one card
  assert.deepEqual([...v.el.querySelectorAll('.td-class')].map(c=>c.getAttribute('data-class')),['9-A','9-B','8-A']);
  assert.deepEqual([1,3,5,6].map(n=>tileOf(n).getAttribute('aria-label')),['Period 1, Class 9-A, marked','Period 3, Class 9-B, next','Period 5, Class 8-A, not marked','Period 6, Class 9-A, not marked']);
  assert.equal((t.match(/Next/g)||[]).length,1,'exactly one period is Next'); assert.ok(card('9-B').className.includes('next') && !card('9-A').className.includes('next'));
  // what is open for each class
  let c=card('9-A').textContent; assert.ok(c.includes('Social Studies, 25 students') && c.includes('2 open') && c.includes('23 present, 2 absent') && c.includes('Period 6Mark attendance') && c.includes('Homework1 given today') && c.includes('RecordingsConfirmed') && c.includes('Learning gaps12 to fix, 3 ready to close'),c);
  c=card('9-B').textContent; assert.ok(c.includes('1 open') && c.includes('HomeworkNone given today') && c.includes('RecordingsNone today') && c.includes('Learning gapsNone open'),c);
  c=card('8-A').textContent; assert.ok(c.includes('Subject not set, 30 students') && c.includes('2 open') && c.includes('RecordingsNeeds your yes/no') && c.includes('Learning gapsMarks'),c);
  // every tool is on the home screen, under one name each, and nothing is in a row to swipe
  const menu=[...v.el.querySelectorAll('[role=tablist][aria-label="All tools"] [data-tool]')].map(b=>b.textContent);
  assert.deepEqual(menu,['Attendance','Marks','Homework','Recordings','Exams','Learning gaps','Fixes','Syllabus','Concept map','Questions','Mistake map','House points','Events']);
  assert.ok(!v.el.querySelector('.os-tabs'),'no row of tabs on Today');
  // a line in a class card opens that tool on that class; the menu opens a tool on the class in hand
  await press(card('9-B').querySelector('[data-tool=sakha]')); await click(v.el,'2 recordings to check'); await press(card('9-A').querySelector('[data-tool=marks]')); await press(card('8-A').querySelector('[data-tool=gaps]'));
  await press(v.el.querySelector('[aria-label="All tools"] [data-tool=mistakes]')); await press(v.el.querySelector('[aria-label="All tools"] [data-tool=fixes]'));
  assert.deepEqual(jumps,[['sakha','9','B'],['sakha',null,null],['marks','9','A'],['gaps','8','A'],['mistakes',null,null],['fixes',null,null]]);
  await click(v.el,'Another class or period'); assert.ok(v.el.querySelector('button[aria-label="Class 9-B period 1"]'));
  await press(tileOf(1)); t=v.el.textContent;
  assert.ok(t.includes('Already marked for this period') && t.includes('Social Studies') && t.includes('2 present, 0 absent, 1 on leave'),t);
  assert.ok(!btn(v.el,'P2',true),'no period picker when opened from a period');
  await click(v.el,'← Today'); assert.ok(v.el.textContent.includes('Your classes today'),'back without a question when nothing changed');
  console.log('2 ok  teacher with a timetable: next period, a card for each class with what is open, every tool in view');

  // 3. No internet: the class list comes from the phone, the save waits on the phone and is sent later.
  dom.window.localStorage.removeItem('pathshala.attendanceQueue.v1');
  let up=false, sent=[];
  db=mk({teacher_today:()=>up?today({}):{__throw:'TypeError: Failed to fetch'}, attendance_period_sheet:()=>({__throw:'TypeError: Failed to fetch'}),
    attendance_quick_mark:(a)=>{ sent.push(a); return {total:3,present:2,absent:1,late:0,other:0}; }});
  online=false;
  v=await mount(db,'QuickAttendance',{cls:'9',section:'A',date:'2026-12-09',period:4,uid:UID,onClose:()=>{},showToast:()=>{}});
  assert.ok(v.el.textContent.includes('No internet. This is the class list kept on this phone') && v.el.textContent.includes('2. Bala K'));
  let closed=null, said='';
  v=await mount(db,'QuickAttendance',{cls:'9',section:'A',date:'2026-12-09',period:4,uid:UID,onClose:(c)=>{closed=c;},showToast:(m)=>{said=m;}});
  await click(v.el,'2. Bala K'); await click(v.el,'Save attendance');
  assert.equal(closed,true); assert.ok(said.includes('Kept on this phone')); assert.equal(sent.length,0,'nothing is sent while offline');
  let q=v.M.attQueueAll(); assert.equal(q.length,1); assert.deepEqual(q[0].args,{p_class:'9',p_section:'A',p_date:'2026-12-09',p_period:4,p_marks:{s2:'Absent'}}); assert.equal(q[0].uid,UID);
  v=await mount(db,'QuickAttendance',{cls:'9',section:'A',date:'2026-12-09',period:4,uid:UID,onClose:()=>{},showToast:()=>{}});
  assert.ok(v.el.textContent.includes('has not been sent yet') && v.el.textContent.includes('2 present, 1 absent'),'reopening shows what is waiting');
  v=await mount(db,'QuickAttendance',{cls:'7',section:'C',date:'2026-12-09',period:1,uid:UID,onClose:()=>{},showToast:()=>{}});
  assert.ok(v.el.textContent.includes('this class list is not on this phone yet'),'a class never opened cannot be taken offline');
  v=await mount(db,'QuickAttendance',{cls:'9',section:'A',date:'2026-12-09',period:4,uid:'someone-else',onClose:()=>{},showToast:()=>{}});
  assert.ok(v.el.textContent.includes('not on this phone yet'),'another login does not see this teacher\'s class list');
  v=await mount(db,'TeacherToday',{onOpenTool:()=>{}});
  assert.ok(v.el.textContent.includes('1 attendance save(s) are on this phone and not sent yet') && v.el.textContent.includes('No internet. Today'));
  assert.equal(sent.length,0);
  online=true; up=true; await click(v.el,'Send now');
  assert.equal(sent.length,1); assert.deepEqual(sent[0].p_marks,{s2:'Absent'}); assert.equal(v.M.attQueueAll().length,0);
  assert.ok(!v.el.textContent.includes('not sent yet') && v.el.textContent.includes('1 attendance save(s) sent'));
  // a save that the database refuses is removed and reported, not retried for ever
  dom.window.localStorage.setItem('pathshala.attendanceQueue.v1',JSON.stringify([{id:'x@1',key:'8|B|2026-12-08|2',uid:UID,args:{p_class:'8',p_section:'B',p_date:'2026-12-08',p_period:2,p_marks:{}},savedAt:1},
    {id:'y@1',key:'6|A|2026-12-08|1',uid:'other-teacher',args:{},savedAt:1}]));
  const errs=console.error; console.error=()=>{};
  db=mk({teacher_today:()=>today({}), attendance_quick_mark:()=>({__err:{message:'Class 8-B is not one of your classes',code:'42501'}})});
  v=await mount(db,'TeacherToday',{onOpenTool:()=>{}}); console.error=errs;
  assert.ok(v.el.textContent.includes('were refused and removed') && v.el.textContent.includes('Class 8-B, Tuesday, 8 Dec, period 2: Class 8-B is not one of your classes (42501)'),v.el.textContent);
  q=v.M.attQueueAll(); assert.equal(q.length,1); assert.equal(q[0].uid,'other-teacher','another teacher\'s waiting save is left alone');
  assert.equal(v.M.dayIsNetErr({message:'permission denied',code:'42501'}),false); assert.equal(v.M.dayIsNetErr({message:'TypeError: Failed to fetch'}),true);
  assert.deepEqual([v.M.dayMaxPeriod('2026-12-06'),v.M.dayMaxPeriod('2026-12-12'),v.M.dayMaxPeriod('2026-12-09')],[0,4,7]);
  dom.window.localStorage.removeItem('pathshala.attendanceQueue.v1');
  // a save refused while online is shown and stays on the screen
  db=mk({attendance_period_sheet:()=>({students:kids(),marked:0,can_save:true}), attendance_quick_mark:()=>({__err:{message:'That date is a Sunday',code:'22023'}})});
  console.error=()=>{}; v=await mount(db,'QuickAttendance',{cls:'9',section:'A',date:'2026-12-06',period:1,uid:UID,pickPeriod:true,onClose:()=>{ throw new Error('must not close'); },showToast:()=>{}});
  await click(v.el,'Save attendance'); console.error=errs; assert.ok(v.el.textContent.includes('That date is a Sunday (22023)')); assert.equal(v.M.attQueueAll().length,0);
  // principal reads, cannot change
  db=mk({attendance_period_sheet:()=>({students:kids().map(k=>Object.assign(k,{status:'Present'})),marked:3,can_save:false})});
  v=await mount(db,'QuickAttendance',{cls:'9',section:'A',date:'2026-12-09',period:1,uid:'p',pickPeriod:true,onClose:()=>{},showToast:()=>{}});
  await click(v.el,'1. Asha Rao'); assert.ok(v.el.textContent.includes('3 present, 0 absent') && v.el.textContent.includes('Only the class\'s teachers can change it') && !btn(v.el,'Save attendance'));
  await click(v.el,'P3',true); assert.equal(last(db,'attendance_period_sheet').p_period,3,'period picker reloads the sheet');
  console.log('3 ok  no internet: list from the phone, save waits, sent later; refusals are reported');

  // 4. Timetable: pick a class for a period, clear it, a clash is explained, Saturday has four periods.
  let slots=[{weekday:3,period:1,class:'9',section:'A',subject_id:'soc',subject_name:'Social Studies'}], fail=false;
  const teachables=[{class:'8',section:'A',subject_id:null,subject_name:null},{class:'9',section:'A',subject_id:'soc',subject_name:'Social Studies'},{class:'9',section:'B',subject_id:'soc',subject_name:'Social Studies'}];
  db=mk({timetable_my_week:()=>({slots:slots.slice(),teachables}), timetable_set_slot:(a)=>{ if(fail) return {__err:{message:'Class 9-B period 2 on Wednesday is already in the timetable of K Amarnath Reddy',code:'23505'}};
    slots=slots.filter(s=>!(s.weekday===a.p_weekday&&s.period===a.p_period)); if(a.p_class) slots.push({weekday:a.p_weekday,period:a.p_period,class:a.p_class,section:a.p_section,subject_id:a.p_subject_id,subject_name:a.p_subject_id?'Social Studies':null}); return null; }});
  let toasts=[]; v=await mount(db,'TimetableEditor',{onClose:()=>{},showToast:(m)=>toasts.push(m)});
  await click(v.el,'Wed'); assert.ok(v.el.textContent.includes('1 period set') && v.el.textContent.includes('Wednesday'));
  let sels=[...v.el.querySelectorAll('select')]; assert.equal(sels.length,7); assert.equal(sels[0].value,'9|A|soc'); assert.equal(sels[1].value,'');
  assert.deepEqual([...sels[1].options].map(o=>o.textContent),['Free','Class 8-A','Class 9-A · Social Studies','Class 9-B · Social Studies']);
  await pick(sels[1],'8|A|'); assert.deepEqual(last(db,'timetable_set_slot'),{p_weekday:3,p_period:2,p_class:'8',p_section:'A',p_subject_id:null}); assert.equal(toasts[0],'Wednesday period 2 set');
  assert.equal([...v.el.querySelectorAll('select')][1].value,'8|A|'); assert.ok(v.el.textContent.includes('2 periods set') && v.el.textContent.includes('Wed · 2'));
  await pick([...v.el.querySelectorAll('select')][0],''); assert.deepEqual(last(db,'timetable_set_slot'),{p_weekday:3,p_period:1,p_class:null,p_section:null,p_subject_id:null}); assert.equal(toasts[1],'Wednesday period 1 is free');
  fail=true; console.error=()=>{}; await pick([...v.el.querySelectorAll('select')][2],'9|B|soc'); console.error=errs;
  assert.ok(v.el.textContent.includes('already in the timetable of K Amarnath Reddy (23505)')); assert.equal([...v.el.querySelectorAll('select')][2].value,'','a refused slot stays free');
  await click(v.el,'Sat'); assert.equal(v.el.querySelectorAll('select').length,4);
  console.log('4 ok  timetable: set, clear, clash explained, Saturday is short');

  // 5. Principal: only what needs attention; honest when nothing does; usage numbers.
  db=mk({principal_today:()=>({date:'2026-12-09',school_day:true,sections_total:22,absent_today:0,attendance_missing:[],absent_streak:[],teachers_absent:[],
    approvals:{students:0,syllabus:0},recordings:{failed:0,stuck:0,waiting_teacher:0},fees_overdue:{students:0,installments:0},usage:{teachers:25,signed_in_week:25,timetable_set:25,rows:[]}})});
  v=await mount(db,'PrincipalToday',{onOpenTool:()=>{}}); t=v.el.textContent;
  assert.ok(t.includes('Nothing needs you right now') && t.includes('25 of 25') && !t.includes('Attendance not marked') && !t.includes('Requests to approve') && !t.includes('never signed in'),t);
  jumps=[];
  db=mk({principal_today:()=>({date:'2026-12-09',school_day:true,sections_total:22,absent_today:14,
    attendance_missing:Array.from({length:14},(_,i)=>({class:String(i+1),section:'A',students:20})),
    absent_streak:[{student_id:'s1',name:'Asha Rao',class:'9',section:'A',days:4,since:'2026-12-04'}],
    teachers_absent:[{name:'K Indira Kumari',status:'Leave'}], approvals:{students:2,syllabus:1}, recordings:{failed:1,stuck:1,waiting_teacher:0},
    fees_overdue:{students:12,installments:15},
    usage:{teachers:25,signed_in_week:3,timetable_set:1,rows:[{name:'Laxmi Swaroopa',last_sign_in:new Date(Date.now()-86400000*1.2).toISOString(),attendance_periods:4,homework:1,recordings:2,timetable_set:true},
      {name:'Fareena',last_sign_in:null,attendance_periods:0,homework:0,recordings:0,timetable_set:false}]}}),
    staff_class_sections:()=>[{class:'9',section:'A'},{class:'9',section:'B'}],
    parent_messages_preview:(a)=>({class:a.p_class,section:a.p_section,date:'2026-12-09',sending:false,messages:[
      {student_id:'s1',student:'Asha Rao',parent:'Ravi Rao',has_number:true,text:"St. Stephen's School · Wed 9 Dec\nAsha · Class 9A\nAttendance: absent in period 3. Present in 6 of 7.\nNo homework was given today."},
      {student_id:'s2',student:'Bala K',parent:'',has_number:false,text:'x'}]})});
  v=await mount(db,'PrincipalToday',{onOpenTool:(a,b,c)=>jumps.push([a,b,c])}); t=v.el.textContent;
  for (const x of ['Needs attention','Wednesday, 9 Dec','Attendance not marked14 of 22','Absent 3 days or more1 student','Teachers away today1 teacher','Requests to approve3 requests','Recordings that did not go through2','Fees past the due date12 students',
    '3 of 25','Teachers signed in','1 of 25','Timetables set','14','Absent today']) assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  assert.ok(!t.includes('A dark room'),'plain screens: no line about the picture');
  assert.ok(!t.includes('Nothing needs you') && !t.includes('1-A') && !t.includes('Asha Rao'),'the lists stay closed until asked');
  for (const x of ['Attendance not marked','Absent 3 days or more','Teachers away today','Requests to approve','Recordings that did not go through','Fees past the due date']) await click(v.el,x);
  t=v.el.textContent;
  for (const x of ['1-A','12-A','Show all 14','Asha Rao, 9-A4 days','K Indira KumariLeave','Student changes from the office2','Syllabus changes from teachers1','Failed1','Not processed for over an hour1','Instalments overdue15'])
    assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  assert.ok(!t.includes('13-A'),'only the first twelve classes until asked');
  await click(v.el,'Show all 14'); assert.ok(v.el.textContent.includes('13-A'));
  assert.equal([...v.el.querySelectorAll('a')].filter(a=>a.href.includes('agent-edge-unified')).length,2);
  await click(v.el,'Open recordings'); assert.deepEqual(jumps,[['sakha',null,null]]);
  await click(v.el,'Teachers signed in'); t=v.el.textContent;
  assert.ok(t.includes('1 teacher never signed in') && t.includes('Laxmi Swaroopa4 attendance, 1 homework, 2 recordingsyesterday') && t.includes('Fareena0 attendance, 0 homework, 0 recordings, no timetablenever signed in'),t);
  // 6. The parent message preview says plainly that nothing is sent, and never shows a phone number.
  await click(v.el,"Today's message to parents"); t=v.el.textContent;
  assert.deepEqual({c:last(db,'parent_messages_preview').p_class,s:last(db,'parent_messages_preview').p_section},{c:'9',s:'A'});
  for (const x of ['Preview only. Nothing is sent to any parent yet','2 message(s) · 1 parent(s) have no phone number on record','To: Ravi Rao','Attendance: absent in period 3. Present in 6 of 7.','To: parent not recorded','No number'])
    assert.ok(t.includes(x),'missing: '+x+'\n'+t);
  await pick(v.el.querySelector('select'),'9|B'); assert.equal(last(db,'parent_messages_preview').p_section,'B');
  await click(v.el,'← Back'); assert.ok(v.el.textContent.includes('Needs attention'));
  console.error=()=>{}; db=mk({principal_today:()=>({__err:{message:'Only the principal has this screen',code:'42501'}})});
  v=await mount(db,'PrincipalToday',{onOpenTool:()=>{}}); console.error=errs; assert.ok(v.el.textContent.includes('Only the principal has this screen (42501)') && btn(v.el,'Try again'));
  console.log('5 ok  principal: exceptions only, all-clear is honest, usage per teacher');
  console.log('6 ok  parent message preview: nothing sent, no phone numbers');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
