const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), RDC=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Change password'));
const HOUSES=src.slice(src.indexOf('const HOUSES = {'), src.indexOf('const INITIAL_STUDENTS'));
const block=src.slice(src.indexOf('// ─── Houses and events'), src.indexOf('// ─── TEACHER / ADMIN SCREENS'));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const fmt=src.slice(src.indexOf('function examFmtDate'), src.indexOf('function examTotal'));
const code=babel.transformSync(ui.replace(HOUSES,'')+HOUSES+err+fmt+block+'\nmodule.exports={StudentHouses,PointsAdmin,EventsList,StudentEvents,FamilyRecordings};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function mk(rpc,storage){ const calls=[]; return { calls, storage, rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); } }; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
async function mount(db,name,props){ const mod={exports:{}}; new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','URL','Blob',code)(React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,document,{createObjectURL:()=>'blob:x'},dom.window.Blob);
  const el=document.createElement('div'); document.body.appendChild(el); const root=RDC.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(mod.exports[name],Object.assign({showToast:m=>toasts.push(m)},props||{}))); }); await wait(); return {el,toasts}; }
const click=async(el,t,exact)=>{ const b=[...el.querySelectorAll('button')].find(x=>exact?x.textContent===t:x.textContent.includes(t)); assert.ok(b,'no button '+t+' in '+[...el.querySelectorAll('button')].map(x=>x.textContent).join('|')); await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const type=async(i,v)=>{ await act(async()=>{ Object.getOwnPropertyDescriptor(dom.window.HTMLInputElement.prototype,'value').set.call(i,v); i.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
const pick=async(sel,v)=>{ await act(async()=>{ sel.value=v; sel.dispatchEvent(new dom.window.Event('change',{bubbles:true})); }); await wait(); };
const byLabel=(el,l,tag)=>[...el.querySelectorAll('label')].filter(x=>x.textContent.toLowerCase().startsWith(l.toLowerCase())).map(x=>x.parentElement.querySelector(tag));
(async()=>{
  const empty={totals:['Red','Blue','Green','Yellow'].map(h=>({house:h,points:0})),top_students:[],recent:[]};
  let v=await mount(mk({house_board:()=>empty}),'StudentHouses');
  assert.ok(v.el.textContent.includes('No house points have been awarded yet') && !v.el.textContent.includes('1842') && !v.el.textContent.includes('🥇'));
  v=await mount(mk({house_board:()=>({totals:[{house:'Red',points:20},{house:'Blue',points:3},{house:'Green',points:27},{house:'Yellow',points:0}],
    top_students:[{name:'Asha Rao',class:'9',section:'A',house:'Green',points:7}],recent:[{house:'Red',points:20,reason:'Won the relay',category:'Sports',date:'2026-12-08',student:null}]})}),'StudentHouses');
  let t=v.el.textContent; assert.ok(t.indexOf('Green') < t.indexOf('Red') && t.includes('1. Asha Rao · 9A · Green') && t.includes('+20 Red') && t.includes('Won the relay · Sports · 8 Dec 2026'));
  console.log('1 ok  house board: honest when empty, ranked when not');

  let kids=[{student_id:'s1',name:'Asha Rao',roll_number:'1',house:null,points:0},{student_id:'s2',name:'Bala K',roll_number:'2',house:'Blue',points:3}];
  let db=mk({house_board:()=>empty, staff_class_sections:()=>[{class:'9',section:'A'},{class:'9',section:'B'}], staff_class_students:()=>kids.map(k=>Object.assign({},k)),
    house_points_award:()=>'x', student_house_set:(a)=>{ kids[0].house=a.p_house; return null; }});
  v=await mount(db,'PointsAdmin',{assignment:{class:'9',section:'A'}});
  await click(v.el,'Award points',true); assert.ok(v.el.textContent.includes('Write the reason'));
  await type(byLabel(v.el,'Reason','input')[0],'Won the relay'); await type(byLabel(v.el,'Points','input')[0],'500');
  await click(v.el,'Award points',true); assert.ok(v.el.textContent.includes('whole number from 1 to 100'));
  await type(byLabel(v.el,'Points','input')[0],'20'); await click(v.el,'Green'); await pick(byLabel(v.el,'For','select')[0],'Sports'); await click(v.el,'Award points',true);
  assert.deepEqual(db.calls.find(c=>c[0]==='house_points_award')[1],{p_house:'Green',p_points:20,p_reason:'Won the relay',p_category:'Sports',p_student_id:null});
  assert.equal(v.toasts[0],'+20 points to Green House');
  await click(v.el,'To a student'); assert.deepEqual(db.calls.find(c=>c[0]==='staff_class_students')[1],{p_class:'9',p_section:'A'});
  await pick(byLabel(v.el,'Student','select')[0],'s1'); assert.ok(v.el.textContent.includes('Asha Rao has no house yet'));
  await type(byLabel(v.el,'Reason','input')[0],'Neat notebook'); await click(v.el,'Award points',true); assert.ok(v.el.textContent.includes('Set the house first'));
  await click(v.el,'Set Yellow'); assert.deepEqual(db.calls.find(c=>c[0]==='student_house_set')[1],{p_student_id:'s1',p_house:'Yellow'}); assert.ok(!v.el.textContent.includes('has no house yet'));
  await click(v.el,'Award points',true);
  assert.deepEqual(db.calls.filter(c=>c[0]==='house_points_award')[1][1],{p_house:null,p_points:20,p_reason:'Neat notebook',p_category:'Sports',p_student_id:'s1'});
  assert.equal(v.toasts[2],'+20 points to Asha Rao (Yellow)');
  console.log('2 ok  award to a house and to a student; house must be set first');

  let evs=[{id:'e1',title:'Science Fair',event_date:'2026-12-19',category:'Academic',description:'Projects',icon:'🔬',can_cancel:true},{id:'e2',title:'Sports Day',event_date:'2026-12-29',category:'Sports',description:null,icon:'🏅',can_cancel:false}];
  db=mk({school_events_list:()=>evs.slice(), school_event_add:()=>'e3', school_event_cancel:(a)=>{ evs=evs.filter(e=>e.id!==a.p_id); return null; }});
  v=await mount(db,'EventsList',{canAdd:true});
  assert.ok(v.el.textContent.includes('Science Fair') && v.el.textContent.includes('19 Dec 2026'));
  assert.equal([...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Remove').length,1,'only own event can be removed');
  await click(v.el,'Add event'); assert.ok(v.el.textContent.includes('Give the event a title and a date'));
  await type(byLabel(v.el,'Title','input')[0],'Annual Day'); await type(byLabel(v.el,'Date','input')[0],'2027-01-10'); await pick(byLabel(v.el,'Kind','select')[0],'Cultural'); await click(v.el,'Add event');
  assert.deepEqual(db.calls.find(c=>c[0]==='school_event_add')[1],{p_title:'Annual Day',p_date:'2027-01-10',p_category:'Cultural',p_description:null,p_icon:'🎭'});
  await click(v.el,'Remove'); assert.deepEqual(db.calls.find(c=>c[0]==='school_event_cancel')[1],{p_id:'e1'}); assert.ok(!v.el.textContent.includes('Science Fair'));
  await click(v.el,'Cultural',true); assert.ok(v.el.textContent.includes('No events have been added yet'));
  v=await mount(mk({school_events_list:()=>[]}),'StudentEvents'); assert.ok(v.el.textContent.includes('No events have been added yet') && !v.el.textContent.includes('Add an event'));
  console.log('3 ok  events: add, remove own, filter; students only read');

  db=mk({sakha_family_sessions:()=>[{id:'r1',class:'9',section:'A',subject_name:'Social Studies',started_at:'2026-12-01T22:09:00Z',duration_seconds:2400,topics:'Causes · Estates'}]},
    {from:()=>({list:()=>Promise.resolve({data:[{name:'chunk-0002.aac'},{name:'chunk-0001.aac'}],error:null}), download:(p)=>{ db.calls.push(['download',p]); return Promise.resolve({data:new dom.window.Blob(['x']),error:null}); }})});
  v=await mount(db,'FamilyRecordings');
  assert.ok(v.el.textContent.includes('Social Studies · 1 Dec 2026') && v.el.textContent.includes('40 min · Causes · Estates'));
  await click(v.el,'Play'); assert.deepEqual(db.calls.filter(c=>c[0]==='download').map(c=>c[1]),['r1/chunk-0001.aac','r1/chunk-0002.aac']); assert.ok(v.el.querySelector('audio'));
  v=await mount(mk({sakha_family_sessions:()=>[]}),'FamilyRecordings'); assert.equal(v.el.textContent,'');
  console.log('4 ok  families can play their class recordings');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
