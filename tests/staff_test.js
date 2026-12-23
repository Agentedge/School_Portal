// Stage 15: the principal's Staff screen. Subject lines, class teacher, to-confirm list, add / remove a teacher.
const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Change password'));
const HOUSES=src.slice(src.indexOf('const HOUSES = {'), src.indexOf('const font '));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const day=src.slice(src.indexOf('// ─── Day screens'), src.indexOf('// ─── Study / Learn Screen'));
assert.ok(day.includes('function StaffScreen'),'staff block not found');
const code=babel.transformSync(ui.replace(HOUSES,'')+HOUSES+err+day+'\nmodule.exports={StaffScreen,staffGroupLines};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
const S={ eng6:'s-eng6', mat6:'s-mat6', sst6:'s-sst6' };
function world(){ return {
  sections:[{class:'5',section:'A'},{class:'6',section:'A'},{class:'6',section:'B'}],
  subjects:[{subject_id:S.eng6,class:'6',subject_name:'English'},{subject_id:S.mat6,class:'6',subject_name:'Mathematics'},{subject_id:S.sst6,class:'6',subject_name:'Social Studies'}],
  teachers:[
    {teacher_id:'t1',name:'Ms Akanksha',active:true,login_id:'akanksha',has_login:true,own_login:true,class_teacher_of:[{class:'5',section:'A'}],
      lines:[{subject_id:S.eng6,subject_name:'English',class:'6',section:'A'},{subject_id:S.eng6,subject_name:'English',class:'6',section:'B'}]},
    {teacher_id:'t2',name:'Ms Manjula',active:true,login_id:null,has_login:false,own_login:false,class_teacher_of:[],lines:[]},
    {teacher_id:'t3',name:'Mrs J Sylvia Reddy',active:true,login_id:'principal.test@agentedge.in',has_login:true,own_login:false,class_teacher_of:[],lines:[]}],
  flags:[{id:'f1',kind:'unclear',teacher_id:'t1',teacher:'Akanksha',class:'8',section:'B',subject:'English',note:'Written "VIII B E". Loaded as 8B.'},
         {id:'f2',kind:'gap',teacher_id:null,teacher:null,class:'5',section:'A',subject:'English',note:'No English teacher is shown for Class 5.'}] }; }
function mk(w, fnReply){ const calls=[], fn=[]; const rpc={
  staff_overview:()=>JSON.parse(JSON.stringify(w)),
  staff_subject_set:(a)=>{ const t=w.teachers.find(x=>x.teacher_id===a.p_teacher); const s=w.subjects.find(x=>x.subject_id===a.p_subject_id);
    t.lines=t.lines.filter(l=>!(l.subject_id===a.p_subject_id&&l.class===a.p_class&&l.section===a.p_section)); if(a.p_on) t.lines.push({subject_id:s.subject_id,subject_name:s.subject_name,class:a.p_class,section:a.p_section}); return a.p_on?'on':'off'; },
  staff_class_teacher_set:(a)=>{ w.teachers.forEach(t=>{ t.class_teacher_of=t.class_teacher_of.filter(c=>!(c.class===a.p_class&&c.section===a.p_section)); }); if(a.p_teacher) w.teachers.find(t=>t.teacher_id===a.p_teacher).class_teacher_of.push({class:a.p_class,section:a.p_section}); return null; },
  staff_subject_add:(a)=>{ w.subjects.push({subject_id:'s-new',class:a.p_class,subject_name:a.p_name}); return 's-new'; },
  staff_flag_resolve:(a)=>{ w.flags=w.flags.filter(f=>f.id!==a.p_id); return null; } };
  return { calls, fn, rpc:(n,a)=>{ calls.push([n,a]); if(w.__err&&n===w.__err.on) return Promise.resolve({data:null,error:w.__err.error}); return Promise.resolve({data:rpc[n]?rpc[n](a):null,error:null}); },
    functions:{ invoke:(name,opt)=>{ fn.push([name,opt.body]); const r=fnReply?fnReply(opt.body,w):{error:'no reply set'}; return Promise.resolve(r&&r.__down?{data:null,error:{message:'down'}}:{data:r,error:null}); } } }; }
function load(db){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,setTimeout,clearTimeout); return mod.exports; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,40)); });
async function mount(db){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(M.StaffScreen,{showToast:m=>toasts.push(m)})); }); await wait(); return {el,M,toasts}; }
const btn=(el,t,exact)=>[...el.querySelectorAll('button')].find(x=>exact?x.textContent===t:(x.textContent.includes(t)||(x.getAttribute('aria-label')||'').includes(t)));
const click=async(el,t,exact)=>{ const b=btn(el,t,exact); assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|')); assert.ok(!b.disabled,'button '+t+' is disabled'); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const pick=async(el,label,v)=>{ const sel=el.querySelector('select[aria-label="'+label+'"]'); assert.ok(sel,'no select '+label); await act(async()=>{ sel.value=v; sel.dispatchEvent(new dom.window.Event('change',{bubbles:true})); }); await wait(); };
const type=async(el,label,v)=>{ const i=el.querySelector('input[aria-label="'+label+'"]'); assert.ok(i,'no input '+label); await act(async()=>{ Object.getOwnPropertyDescriptor(dom.window.HTMLInputElement.prototype,'value').set.call(i,v); i.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
(async()=>{
  let w=world(), db=mk(w), v=await mount(db), t=v.el.textContent;
  assert.deepEqual(v.M.staffGroupLines(w.teachers[0].lines),[{subject:'English',classes:['6A','6B']}]);
  assert.ok(t.includes('3 teachers · 2 subject lines · 2 to confirm') && t.includes('English: 6A, 6B') && t.includes('Class teacher of 5A'));
  assert.ok(t.includes('No login yet') && t.includes('No subject set') && t.includes('1 to confirm') && t.includes('To confirm · 2'));
  console.log('1 ok  list: teachers, their lines, class teacher, missing login, things to confirm');

  await click(v.el,'Change Ms Akanksha'); assert.ok(v.el.textContent.includes('To confirm for this teacher') && v.el.textContent.includes('VIII B E'));
  assert.ok(!btn(v.el,'Mathematics'),'subjects hidden until a class is picked');
  await pick(v.el,'Class to change','6|A');
  assert.equal(btn(v.el,'English').getAttribute('aria-pressed'),'true'); assert.equal(btn(v.el,'Mathematics').getAttribute('aria-pressed'),'false');
  await click(v.el,'Mathematics');
  assert.deepEqual(db.calls.find(c=>c[0]==='staff_subject_set')[1],{p_teacher:'t1',p_class:'6',p_section:'A',p_subject_id:S.mat6,p_on:true});
  assert.equal(btn(v.el,'Mathematics').getAttribute('aria-pressed'),'true'); assert.equal(v.toasts[0],'Added Mathematics 6A'); assert.ok(v.el.textContent.includes('Mathematics: 6A'));
  await click(v.el,'English');
  assert.deepEqual(db.calls.filter(c=>c[0]==='staff_subject_set')[1][1],{p_teacher:'t1',p_class:'6',p_section:'A',p_subject_id:S.eng6,p_on:false});
  assert.ok(v.el.textContent.includes('English: 6B') && !v.el.textContent.includes('English: 6A'));
  console.log('2 ok  change subjects: one tap gives or takes a line, saved at once, screen follows the database');

  await click(v.el,'Make class teacher of 6A');
  assert.deepEqual(db.calls.find(c=>c[0]==='staff_class_teacher_set')[1],{p_class:'6',p_section:'A',p_teacher:'t1'});
  assert.ok(v.el.textContent.includes('Class teacher of 5A, 6A'));
  await click(v.el,'Class teacher of 6A (tap to remove)');
  assert.deepEqual(db.calls.filter(c=>c[0]==='staff_class_teacher_set')[1][1],{p_class:'6',p_section:'A',p_teacher:null});
  await pick(v.el,'Class to change','5|A'); assert.ok(v.el.textContent.includes('Class 5 has no subjects yet'));
  assert.ok(btn(v.el,'Add',true).disabled,'Add waits for a name'); await type(v.el,'New subject name','English'); await click(v.el,'Add',true);
  assert.deepEqual(db.calls.find(c=>c[0]==='staff_subject_add')[1],{p_class:'5',p_name:'English'}); assert.ok(btn(v.el,'English'),'new subject can be given at once');
  await click(v.el,'Settled'); assert.deepEqual(db.calls.find(c=>c[0]==='staff_flag_resolve')[1],{p_id:'f1'}); assert.ok(!v.el.textContent.includes('VIII B E'));
  console.log('3 ok  class teacher on and off, add a subject to a class, settle a flag');

  w=world(); db=mk(w,(b,ww)=>{ if(b.action==='password') return {teacher_id:b.teacher_id,login_id:'akanksha',password:'Abc2-Def3-Ghj4'};
    if(b.action==='remove'){ ww.teachers.find(x=>x.teacher_id===b.teacher_id).active=false; return {teacher_id:b.teacher_id,active:false,login:'blocked'}; }
    if(b.action==='restore'){ ww.teachers.find(x=>x.teacher_id===b.teacher_id).active=true; return {teacher_id:b.teacher_id,active:true,login:'open'}; }
    if(b.action==='login'){ const x=ww.teachers.find(y=>y.teacher_id===b.teacher_id); x.has_login=true; x.own_login=true; x.login_id='manjula'; return {teacher_id:b.teacher_id,login_id:'manjula',password:'Kmn5-Pqr6-Stu7'}; }
    if(b.action==='add'){ if(b.first_name==='Dup') return {error:'A teacher with this name is already on the list'}; ww.teachers.push({teacher_id:'t9',name:'Mr New Sir',active:true,login_id:'newsir',has_login:true,own_login:true,class_teacher_of:[],lines:[]}); return {teacher_id:'t9',login_id:'newsir',password:'Xyz8-Abc9-Def2'}; } });
  v=await mount(db); await click(v.el,'Change Ms Akanksha'); await click(v.el,'Give a new password');
  assert.deepEqual(db.fn[0],['staff-admin',{action:'password',teacher_id:'t1'}]); assert.ok(v.el.textContent.includes('Abc2-Def3-Ghj4') && v.el.textContent.includes('not shown again'));
  await click(v.el,'Remove this teacher'); assert.equal(db.fn.length,1,'nothing is removed on the first tap'); assert.ok(v.el.textContent.includes('Records already made are kept'));
  await click(v.el,'Yes, remove'); assert.deepEqual(db.fn[1],['staff-admin',{action:'remove',teacher_id:'t1'}]);
  assert.ok(v.el.textContent.includes('(switched off)') && !btn(v.el,'Give a new password') && !v.el.querySelector('select[aria-label="Class to change"]') && !v.el.textContent.includes('Abc2-Def3-Ghj4'));
  await click(v.el,'Bring this teacher back'); assert.deepEqual(db.fn[2][1],{action:'restore',teacher_id:'t1'}); assert.ok(!v.el.textContent.includes('(switched off)'));
  console.log('4 ok  new password shown once; remove asks twice, keeps records, can be undone');

  await click(v.el,'Back'); await click(v.el,'Change Ms Manjula'); assert.ok(!btn(v.el,'Give a new password')); await click(v.el,'Give a login');
  assert.deepEqual(db.fn[3][1],{action:'login',teacher_id:'t2'}); assert.ok(v.el.textContent.includes('Login ID: manjula') && v.el.textContent.includes('Kmn5-Pqr6-Stu7'));
  await click(v.el,'Back'); await click(v.el,'Change Mrs J Sylvia Reddy');
  assert.ok(v.el.textContent.includes('shared test login') && !btn(v.el,'Give a new password') && !btn(v.el,'Give a login'));
  await click(v.el,'Back'); await click(v.el,'+ Add teacher'); assert.ok(btn(v.el,'Add teacher and make a login').disabled);
  await type(v.el,'First name','Dup'); await click(v.el,'Add teacher and make a login'); assert.ok(v.el.textContent.includes('already on the list'));
  await type(v.el,'First name','New'); await type(v.el,'Last name','Sir'); await pick(v.el,'Title','Mr'); await click(v.el,'Add teacher and make a login');
  assert.deepEqual(db.fn[db.fn.length-1][1],{action:'add',honorific:'Mr',first_name:'New',last_name:'Sir',phone:''});
  assert.ok(v.el.textContent.includes('Login ID: newsir') && v.el.textContent.includes('Xyz8-Abc9-Def2') && v.el.textContent.includes('open the teacher and set the subjects'));
  console.log('5 ok  give a login, shared test login left alone, add a teacher (and a refused duplicate)');

  w=world(); db=mk(w); v=await mount(db); await click(v.el,'Classes'); await pick(v.el,'Class to view','6|A');
  t=v.el.textContent; assert.ok(t.includes('Class teacher: nobody set') && t.includes('EnglishMs Akanksha') && t.includes('MathematicsNo teacher'));
  await click(v.el,'To confirm'); assert.ok(v.el.textContent.includes('Missing · 5A · English') && v.el.textContent.includes('Unclear · Akanksha · 8B · English'));
  w=world(); w.__err={on:'staff_subject_set',error:{code:'42501',message:'Only the principal can change staff and subjects'}}; db=mk(w); v=await mount(db);
  await click(v.el,'Change Ms Akanksha'); await pick(v.el,'Class to change','6|A'); await click(v.el,'Mathematics');
  assert.ok(v.el.textContent.includes('Only the principal') && btn(v.el,'Mathematics').getAttribute('aria-pressed')==='false' && v.toasts.length===0);
  db=mk(world(),()=>({__down:true})); v=await mount(db); await click(v.el,'Change Ms Manjula'); await click(v.el,'Give a login'); assert.ok(v.el.textContent.includes('could not be reached'));
  console.log('6 ok  class view shows gaps, to-confirm list, refusals and a down service are shown plainly');
  w=world(); db=mk(w,(b)=>b.action==='student_slips'?{slips:[{student_id:'x1',name:'Asha Rao',roll_number:'1',class:'6',section:'A',login_id:'AR1001',password:'Kite-4827'},{student_id:'x2',name:'Bala K',roll_number:null,class:'6',section:'A',login_id:'BK1002',password:'Lamp-3956'}],failed:0}:b.action==='parent_slips'?{slips:[{parent_id:'p1',name:'Rao Srinivas',children:'Asha Rao (6A), Bala Rao (4B)',login_id:'PAR1001',password:'Moon-2734'}],failed:0}:{error:'x'});
  const rpc0=db.rpc; db.rpc=(n,a)=>n==='staff_student_login_summary'?(db.calls.push([n,a]),Promise.resolve({data:[{class:'6',section:'A',students:2,with_login:2,signed_in:0},{class:'6',section:'B',students:3,with_login:0,signed_in:0}],error:null})):rpc0(n,a);
  v=await mount(db); await click(v.el,'Logins'); assert.ok(v.el.textContent.includes('2 of 5 students have a login. 0 have signed in'));
  await pick(v.el,'Class for logins','6|B'); assert.ok(btn(v.el,'Make login slips for 6B').disabled,'no slips for a class with no logins');
  await pick(v.el,'Class for logins','6|A'); await click(v.el,'Make login slips for 6A'); assert.equal(db.fn.length,0,'nothing happens on the first tap');
  assert.ok(v.el.textContent.includes('Any password given earlier stops working')); await click(v.el,'Yes, make the slips');
  assert.deepEqual(db.fn[0],['staff-admin',{action:'student_slips',class:'6',section:'A'}]);
  t=v.el.textContent; assert.ok(t.includes('Login slips: Class 6-A (2)') && t.includes('1. Asha Rao') && t.includes('AR1001') && t.includes('Kite-4827') && t.includes('Lamp-3956') && t.includes('not shown again'));
  await click(v.el,'Teachers'); await click(v.el,'Logins'); assert.ok(!v.el.textContent.includes('Kite-4827'),'slips are gone after leaving the view');
  await pick(v.el,'Class for logins','6|A'); await click(v.el,'Make parent login slips for 6A'); assert.equal(db.fn.length,1,'nothing happens on the first tap');
  await click(v.el,'Yes, make the parent slips'); assert.deepEqual(db.fn[1],['staff-admin',{action:'parent_slips',class:'6',section:'A'}]);
  t=v.el.textContent; assert.ok(t.includes('Parent login slips: Class 6-A (1)') && t.includes('Rao Srinivas') && t.includes('PAR1001') && t.includes('Moon-2734') && t.includes('Parent of Asha Rao (6A), Bala Rao (4B)'));
  console.log('7 ok  student and parent logins: counts per class, slips need a second tap, shown once');
  // the mock classes can be removed by the principal, after a second tap; the database removes them a part at a time
  w=world(); db=mk(w,()=>({})); const rpc1=db.rpc; let gone=false, parts=0;
  db.rpc=(n,a)=>n==='school_settings_get'?Promise.resolve({data:{quiz_pass_percent:80,quiz_passes_needed:2,alert_ready_days:3,alert_no_practice_days:5,approval_class_tests:false},error:null})
    :n==='test_data_status'?Promise.resolve({data:gone?{students:0,papers:0,gaps:0}:{students:60,teachers:7,papers:50,gaps:2679,habits:320},error:null})
    :n==='test_data_remove'?(db.calls.push([n,a]),parts++,parts<3?Promise.resolve({data:{done:false,students_left:60-parts*10},error:null})
        :(gone=true,Promise.resolve({data:{done:true,papers:50,people:126},error:null}))):rpc1(n,a);
  v=await mount(db); await click(v.el,'Settings'); t=v.el.textContent;
  assert.ok(t.includes('Mock classes 9 T and 10 T') && t.includes('60 students with invented names, 7 mock teachers marked (demo), 50 exam paper(s), 2679 learning gap(s) and 320 mistake habit(s)'),t.slice(-900));
  await click(v.el,'Remove the mock classes'); assert.ok(!db.calls.some(c=>c[0]==='test_data_remove'),'first tap only asks'); assert.ok(v.el.textContent.includes('Real classes are not touched'));
  await click(v.el,'Yes, remove it'); await wait(); await wait();
  assert.equal(db.calls.filter(c=>c[0]==='test_data_remove').length,3,'called again until the database says done');
  assert.ok(!v.el.textContent.includes('Mock classes 9 T and 10 T') && v.el.textContent.includes('The mock classes were removed: 126 mock record(s) and 50 paper(s)'),v.el.textContent.slice(-500));
  console.log('8 ok  mock classes: shown in Settings, removed only after a second tap, in parts until done');
  console.log('staff screen: all checks pass'); process.exit(0);
})().catch(e=>{ console.error('FAIL',e); process.exit(1); });
