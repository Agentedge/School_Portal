// The whole page, as it is served: sign-in restore, the home screen each role lands on, the bottom bar,
// and the shortcuts from Today into the tools.
const fs=require('fs'), path=require('path'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const src=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const code=babel.transformSync(src,{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
const say=console.error.bind(console);
const React=require('react'), RDC=require('react-dom/client'), {act}=require('react-dom/test-utils');
function chain(result){ const p=new Proxy(function(){},{ get:(t,k)=> k==='then' ? (res,rej)=>Promise.resolve(result).then(res,rej)
  : (k==='single'||k==='maybeSingle') ? ()=>Promise.resolve({data:Array.isArray(result.data)?(result.data[0]||null):result.data,error:null}) : ()=>p }); return p; }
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
    from:(tbl)=>chain({data:tbl==='teacher_assignments'?[{class:'9',section:'A',role:'Subject Teacher'},{class:'9',section:'B',role:'Subject Teacher'}]:[],error:null}),
    storage:{ from:()=>chain({data:[],error:null}) }, functions:{ invoke:()=>Promise.resolve({data:null,error:null}) } };
  dom.window.supabase={ createClient:()=>db };
  const errors=[]; const orig=console.error; console.error=(...a)=>{ errors.push(a.map(String).join(' ')); };
  await act(async()=>{ new Function('React','ReactDOM','window','document','navigator','localStorage',code)(React,RDC,dom.window,dom.window.document,dom.window.navigator,dom.window.localStorage); });
  const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,60)); });
  await wait(); await wait(); console.error=orig;
  const el=dom.window.document.getElementById('root');
  const click=async(t,exact)=>{ const b=[...el.querySelectorAll('button')].find(x=>exact?x.textContent===t:x.textContent.includes(t)); assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|'));
    await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
  const nav=()=>[...el.querySelectorAll('button')].filter(b=>b.querySelectorAll('span').length===2 && b.style.flex).map(b=>b.textContent);
  return {dom,el,db,click,nav,errors,crashed:()=>errors.filter(e=>/Error: Uncaught|The above error occurred|is not defined|Cannot read prop/.test(e))};
}
const period=(o)=>Object.assign({period:2,class:'9',section:'B',subject_id:'soc',subject_name:'Social Studies',students:20,marked:0,absent:0,late:0,homework_today:0,recording:null},o);
(async()=>{
  // 1. A teacher lands on Today, not on the tools.
  let a=await boot('Teacher',{teacher_today:()=>({date:'2026-12-09',weekday:3,max_period:7,timetable_slots:3,to_review:0,periods:[period({})],classes:[{class:'9',section:'A',students:25,periods_marked:[]},{class:'9',section:'B',students:20,periods_marked:[]}]})});
  assert.deepEqual(a.crashed(),[]); let t=a.el.textContent;
  assert.ok(t.includes('Today') && t.includes('Period 2') && t.includes('Class 9-B') && t.includes('Take attendance') && !t.includes('Teacher Admin Panel'),t.slice(0,400));
  assert.deepEqual(a.nav(),['☀️Today','🧰All tools','📊Analytics']);
  // the homework shortcut opens the tools on Class 9-B with the Homework tab chosen
  await a.click('📚 Homework'); t=a.el.textContent; assert.deepEqual(a.crashed(),[]);
  assert.ok(t.includes('Teacher Admin Panel') && !t.includes('Take attendance'));
  const sel=[...a.el.querySelectorAll('select')].find(s=>[...s.options].some(o=>o.textContent.includes('Class 9-B'))); assert.equal(sel.value,'1','working on Class 9-B');
  const tab=(label)=>[...a.el.querySelectorAll('button')].find(b=>b.textContent.trim()===label);
  assert.equal(tab('📚 Homework').style.color,'white','Homework is the open tool'); assert.notEqual(tab('📝 Marks').style.color,'white');
  await a.click('☀️Today'); assert.ok(a.el.textContent.includes('Take attendance') && !a.el.textContent.includes('Teacher Admin Panel'));
  // the bottom bar opens the tools too, and Sakha from a card lands on Sakha
  await a.click('🎙️ Sakha'); assert.equal(tab('🎙️ Sakha').style.color,'white'); assert.deepEqual(a.crashed(),[]);
  await a.click('☀️Today'); await a.click('🧰All tools'); assert.ok(a.el.textContent.includes('Teacher Admin Panel'));
  // signing out removes the class lists kept on the phone, keeps unsent attendance
  a.dom.window.localStorage.setItem('pathshala.classLists.v1','{"u1|9|A":{"students":[]}}'); a.dom.window.localStorage.setItem('pathshala.attendanceQueue.v1','[{"id":"k@1","key":"k","uid":"u1","args":{}}]');
  await a.click('Logout'); assert.equal(a.dom.window.localStorage.getItem('pathshala.classLists.v1'),null); assert.ok(a.dom.window.localStorage.getItem('pathshala.attendanceQueue.v1'));
  assert.ok(a.el.querySelector('input[placeholder="Login ID"]'),'back on the sign-in screen');
  console.log('1 ok  teacher lands on Today; shortcuts open the right tool on the right class; logout clears class lists');

  // 2. The principal lands on Needs attention.
  a=await boot('Principal',{principal_today:()=>({date:'2026-12-09',school_day:true,sections_total:22,absent_today:0,attendance_missing:[{class:'9',section:'A',students:25}],absent_streak:[],teachers_absent:[],
    approvals:{students:0,syllabus:0},recordings:{failed:0,stuck:0,waiting_teacher:0},fees_overdue:{students:0,installments:0},usage:{teachers:25,signed_in_week:1,timetable_set:0,rows:[]}})});
  assert.deepEqual(a.crashed(),[]); t=a.el.textContent;
  assert.ok(t.includes('Needs attention') && t.includes('class(es) with no attendance today, of 22') && t.includes('1 of 25'),t.slice(0,400));
  assert.deepEqual(a.nav(),['🔔Attention','🏫School','📊Analytics','👩‍🏫Staff']);
  await a.click('🏫School'); assert.ok(a.el.textContent.includes('Teacher Admin Panel')); assert.deepEqual(a.crashed(),[]);
  await a.click('🔔Attention'); assert.ok(a.el.textContent.includes('Needs attention'));
  console.log('2 ok  principal lands on Needs attention; School opens the older screens');

  // 3. Students, parents and office staff are where they were.
  a=await boot('Student',{family_overview:()=>({role:'Student',house_totals:[],children:[]})});
  assert.deepEqual(a.crashed(),[]); assert.ok(a.el.textContent.includes('No student record linked yet')); assert.deepEqual(a.nav(),['🏠Home','🏆Houses','📖Study','📅Events']);
  a=await boot('Parent',{family_overview:()=>({role:'Parent',house_totals:[],children:[]})});
  assert.deepEqual(a.crashed(),[]); assert.ok(a.el.textContent.includes('No child linked yet')); assert.deepEqual(a.nav(),['🏠My Child','📖Study','📅Events']);
  a=await boot('Admin_team',{});
  assert.deepEqual(a.crashed(),[]); assert.ok(a.el.textContent.includes('This login is for the school office'));
  console.log('3 ok  student, parent and office logins open as before');
  process.exit(0);
})().catch(e=>{ say('FAILED',e); process.exit(1); });
