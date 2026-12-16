const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator;
global.localStorage=dom.window.localStorage; global.Blob=dom.window.Blob;
global.URL=dom.window.URL; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), ReactDOM=require('react-dom/client'), {act}=require('react-dom/test-utils');
const html=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8');
const src=html.match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
// Take only the shared UI helpers and the Sakha block, so the test does not boot the whole app.
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Login'));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const sakha=src.slice(src.indexOf('// ─── Sakha — Stage 8'), src.indexOf('function AdminPanel({ assignment'));
const code=babel.transformSync('const HOUSES={};\n'+ui+err+sakha+'\nmodule.exports={SakhaTab};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;

function makeDb(state){
  const calls=[];
  const ok=(data)=>Promise.resolve({data,error:null});
  const db={ calls,
    rpc:(name,args)=>{ calls.push([name,args]); return ok(state.rpc[name] ? state.rpc[name](args) : null); },
    from:(t)=>{ const q={ select:()=>q, is:()=>q, eq:()=>q, limit:()=>ok(state.tables[t]||[]), maybeSingle:()=>ok((state.tables[t]||[])[0]||null) }; return q; },
    storage:{ from:()=>({ upload:(path)=>{ calls.push(['upload',path]); return Promise.resolve({error:null}); },
                          list:()=>ok([]), download:()=>ok(new Blob(['x'])) }) },
    functions:{ invoke:(n,o)=>{ calls.push(['invoke',n,o.body]); return Promise.resolve({data:(state.invoke ? state.invoke(n,o.body) : {}),error:null}); } } };
  return db;
}
async function mount(db, props){
  const mod={exports:{}};
  new Function('React','useState','useRef','useEffect','db','module','window','localStorage','navigator','setTimeout','clearTimeout', code)
    (React,React.useState,React.useRef,React.useEffect,db,mod,dom.window,dom.window.localStorage,dom.window.navigator,setTimeout,clearTimeout);
  const el=document.createElement('div'); document.body.appendChild(el);
  const root=ReactDOM.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(mod.exports.SakhaTab,{...props,showToast:(m)=>toasts.push(m)})); });
  await act(async()=>{ await new Promise(r=>setTimeout(r,20)); });
  return {el,root,toasts};
}
const click=async(el,text)=>{ const b=[...el.querySelectorAll('button')].find(x=>x.textContent.includes(text)); assert.ok(b,'button not found: '+text+' in ['+[...el.querySelectorAll('button')].map(x=>x.textContent).join(' | ')+']');
  await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,30)); }); };
const sess=(o)=>Object.assign({id:'s1',class:'9',section:'A',subject_name:'Social Studies',teacher_name:'L S',status:'needs_review',started_at:'2026-12-02T04:00:00Z',duration_seconds:2400,failure_reason:null,topics_covered:0,is_mine:true},o);

(async()=>{
  // 1. Teacher in a browser: review a period and confirm it.
  let db=makeDb({ rpc:{ sakha_my_sessions:()=>[sess({})], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Social Studies'}],
      sakha_session_review:()=>({status:'needs_review',proposed:[{id:'c1',sub_concept_id:'t1',chapter_no:1,chapter_name:'Our Earth',topic:'Time zones',verdict:'pending'},{id:'c2',sub_concept_id:'t2',chapter_no:1,chapter_name:'Our Earth',topic:'Grid',verdict:'pending'}],
        topics:[{sub_concept_id:'t1',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Time zones'},{sub_concept_id:'t2',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Grid'},{sub_concept_id:'t4',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Interior'},{sub_concept_id:'t3',subject:'Social Studies',chapter_no:2,chapter_name:'Lithosphere',topic:'Plates'}]}),
      sakha_confirm_coverage:()=>({topics_covered:2}) }, tables:{ sakha_consents:[{id:'k1'}], sakha_transcripts:[{transcript:'Teacher: hello'}] } });
  let v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  assert.ok(v.el.textContent.includes('Upload an audio file (test)'),'browser test-upload button missing');
  assert.ok(!v.el.textContent.includes('Start recording'),'Start must not show in a browser');
  await click(v.el,'Review');
  assert.ok(v.el.textContent.includes('Did you cover these?') && v.el.textContent.includes('Time zones'));
  await click(v.el,'Confirm this period');
  assert.ok(v.el.textContent.includes('Mark every topic Yes or No first'),'must block confirm until all marked');
  const yes=[...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Yes, covered'), no=[...v.el.querySelectorAll('button')].filter(b=>b.textContent==='No');
  await act(async()=>{ yes[0].dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); no[1].dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); });
  let sels=[...v.el.querySelectorAll('select')];
  assert.equal(sels.length,2,'chapter picker and topic picker');
  assert.equal(sels[0].value,'Social Studies|1','the chapter Sakha matched should be preselected');
  assert.deepEqual([...sels[1].options].map(o=>o.textContent),['Choose a topic…','Interior'],'only unlisted topics of that chapter');
  await act(async()=>{ sels[0].value='Social Studies|2'; sels[0].dispatchEvent(new dom.window.Event('change',{bubbles:true})); });
  sels=[...v.el.querySelectorAll('select')];
  assert.deepEqual([...sels[1].options].map(o=>o.textContent),['Choose a topic…','Plates'],'switching chapter shows that chapter only');
  await act(async()=>{ sels[1].value='t3'; sels[1].dispatchEvent(new dom.window.Event('change',{bubbles:true})); });
  await click(v.el,'Confirm this period');
  const cc=db.calls.find(c=>c[0]==='sakha_confirm_coverage');
  assert.deepEqual(cc[1],{p_session_id:'s1',p_verdicts:[{id:'c1',covered:true},{id:'c2',covered:false}],p_added:['t3']});
  assert.ok(v.toasts[0].includes('2 topic'));
  console.log('1 ok  teacher review and confirm');

  // 2. Teacher without consent: no way to start.
  db=makeDb({ rpc:{ sakha_my_sessions:()=>[], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Maths'}] }, tables:{ sakha_consents:[] } });
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  assert.ok(v.el.textContent.includes('switched off until the principal'));
  assert.ok(!v.el.textContent.includes('Upload an audio file') && !v.el.textContent.includes('Start recording'));
  console.log('2 ok  no consent, no recording');

  // 3. Principal: consent register, record a consent.
  db=makeDb({ rpc:{ sakha_my_sessions:()=>[sess({is_mine:false,status:'confirmed',topics_covered:3})], sakha_consent_register:()=>[{teacher_id:'e1',teacher_name:'Fareena',classes:'9A, 9B',consent_id:null}], record_sakha_consent:()=>'k9' }, tables:{} });
  v=await mount(db,{assignment:null,role:'Principal'});
  assert.ok(v.el.textContent.includes('All recordings') && v.el.textContent.includes('Fareena') && v.el.textContent.includes('3 topic(s)'));
  await click(v.el,'Record'); await click(v.el,'Record consent');
  const rc=db.calls.find(c=>c[0]==='record_sakha_consent');
  assert.equal(rc[1].p_teacher_id,'e1'); assert.equal(rc[1].p_consent_version,'v1'); assert.ok(/^\d{4}-\d\d-\d\d$/.test(rc[1].p_signed_on));
  console.log('3 ok  principal records consent');

  // 4. Teacher in the Android app: start, chunks upload, stop, finish, send to Sakha.
  const held=[{name:'chunk-0001.aac',bytes:3}]; const pc=[];
  dom.window.Capacitor={ isNativePlatform:()=>true, Plugins:{ SakhaRecorder:{
    ensurePermission:async()=>({granted:true}), start:async(a)=>{pc.push(['start',a]);}, getState:async()=>({recording:false}),
    listChunks:async()=>({chunks:held.slice()}), readChunk:async()=>({data:btoa('abc')}), deleteChunk:async(a)=>{ const i=held.findIndex(h=>h.name===a.name); if(i>=0) held.splice(i,1); },
    stop:async()=>{ pc.push(['stop']); held.push({name:'chunk-0002.aac',bytes:3}); return {durationSeconds:61.4,interruptions:[{from:1,to:2,reason:'call'}]}; },
    getMeta:async()=>({durationSeconds:0,interruptions:[]}), clearSession:async(a)=>{pc.push(['clear',a]);} } } };
  db=makeDb({ rpc:{ sakha_my_sessions:()=>[], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Maths'}], sakha_start_session:()=>'s9', sakha_finish_session:()=>null }, tables:{ sakha_consents:[{id:'k1'}] } });
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  await click(v.el,'Start recording');
  assert.deepEqual(db.calls.find(c=>c[0]==='sakha_start_session')[1].p_subject_id,'sub1');
  assert.deepEqual(pc[0],['start',{sessionId:'s9'}]);
  assert.ok(v.el.textContent.includes('RECORDING'));
  await act(async()=>{ await new Promise(r=>setTimeout(r,60)); });
  assert.ok(db.calls.some(c=>c[0]==='upload'&&c[1]==='s9/chunk-0001.aac'),'first chunk should upload during recording');
  await click(v.el,'Stop and send to Sakha');
  await act(async()=>{ await new Promise(r=>setTimeout(r,60)); });
  const fin=db.calls.find(c=>c[0]==='sakha_finish_session');
  assert.deepEqual(fin[1],{p_session_id:'s9',p_duration_seconds:61,p_audio_chunks:2,p_audio_bytes:6,p_interruptions:[{from:1,to:2,reason:'call'}]});
  const order=db.calls.map(c=>c[0]==='upload'?'upload:'+c[1]:c[0]).filter(n=>/upload|finish|invoke/.test(n));
  assert.deepEqual(order,['upload:s9/chunk-0001.aac','upload:s9/chunk-0002.aac','sakha_finish_session','invoke']);
  assert.deepEqual(db.calls.find(c=>c[0]==='invoke').slice(1),['sakha-process',{session_id:'s9'}]);
  assert.ok(pc.some(c=>c[0]==='clear'));
  console.log('4 ok  android record, upload, finish, process');

  // 5. First time for a class + subject: the teacher says which chapters are finished.
  dom.window.Capacitor=undefined;
  const chapters=[{chapter_id:'c1',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',done:false,topics_total:5,topics_covered:0},{chapter_id:'c2',subject:'Social Studies',chapter_no:2,chapter_name:'Lithosphere',done:false,topics_total:6,topics_covered:0}];
  db=makeDb({ rpc:{ sakha_my_sessions:()=>[], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Social Studies'}],
      sakha_prep:()=>({setup_done:false,chapters,next:[],revise:[]}), sakha_set_chapters_done:()=>1 }, tables:{ sakha_consents:[{id:'k1'}] } });
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  assert.ok(v.el.textContent.includes('Where is this class now?') && !v.el.textContent.includes('What to teach this period'));
  const boxes=[...v.el.querySelectorAll('input[type=checkbox]')]; assert.equal(boxes.length,2);
  await act(async()=>{ boxes[0].click(); });
  await click(v.el,'Save finished chapters');
  assert.deepEqual(db.calls.find(c=>c[0]==='sakha_set_chapters_done')[1],{p_class:'9',p_section:'A',p_subject_id:'sub1',p_chapter_ids:['c1']});
  console.log('5 ok  teacher marks finished chapters');

  // 6. Plan for the period: tick a topic, read talking points, start, and the plan is saved.
  const pc2=[];
  dom.window.Capacitor={ isNativePlatform:()=>true, nativePromise:(pl,m,a)=>{ pc2.push([pl,m,a]);
    if(m==='ensurePermission') return Promise.resolve({granted:true}); if(m==='listChunks') return Promise.resolve({chunks:[]});
    if(m==='getState') return Promise.resolve({recording:false}); return Promise.resolve({}); } };
  db=makeDb({ rpc:{ sakha_my_sessions:()=>[], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Social Studies'}],
      sakha_prep:()=>({setup_done:true,chapters:chapters.map(c=>({...c,done:c.chapter_id==='c1'})),
        next:[{sub_concept_id:'n1',subject:'Social Studies',chapter_no:2,chapter_name:'Lithosphere',topic:'Plate tectonics'},{sub_concept_id:'n2',subject:'Social Studies',chapter_no:2,chapter_name:'Lithosphere',topic:'Volcanoes'}],
        revise:[{sub_concept_id:'r1',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Time zones',reason:'Quiz: 4 of 6 answers wrong'}]}),
      sakha_start_session:()=>'s7', sakha_set_plan:()=>2 }, tables:{ sakha_consents:[{id:'k1'}] },
    invoke:(n,b)=> n==='sakha-brief' ? {briefs:[{sub_concept_id:b.sub_concept_ids[0],brief:{points:['Plates move slowly'],example:'Himalayas',questions:['What is a plate?'],mistake:'Thinking plates float on water'}}],unavailable:[]} : {} });
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  assert.ok(v.el.textContent.includes('What to teach this period') && v.el.textContent.includes('Revise or carry over') && v.el.textContent.includes('Quiz: 4 of 6 answers wrong') && v.el.textContent.includes('Plate tectonics'));
  const pb=[...v.el.querySelectorAll('input[type=checkbox]')]; assert.equal(pb.length,3);
  await act(async()=>{ pb[0].click(); pb[1].click(); });
  const tp=[...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Talking points');
  await act(async()=>{ tp[1].dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
  assert.deepEqual(db.calls.find(c=>c[0]==='invoke'&&c[1]==='sakha-brief')[2],{sub_concept_ids:['n1']});
  assert.ok(v.el.textContent.includes('Plates move slowly') && v.el.textContent.includes('Himalayas') && v.el.textContent.includes('Written by AI'));
  await click(v.el,'Start recording');
  const names=db.calls.map(c=>c[0]);
  assert.ok(names.indexOf('sakha_set_plan') > names.indexOf('sakha_start_session'),'plan is saved after the recording opens');
  assert.deepEqual(db.calls.find(c=>c[0]==='sakha_set_plan')[1],{p_session_id:'s7',p_planned:['r1','n1']});
  assert.ok(pc2.some(c=>c[0]==='SakhaRecorder'&&c[1]==='start'&&c[2].sessionId==='s7'),'native recorder is called directly when no plugin object exists');
  console.log('6 ok  plan, talking points, start saves the plan');

  // 7. Review: a planned topic Sakha did not hear must be answered, and "I covered it" counts.
  dom.window.Capacitor=undefined;
  db=makeDb({ rpc:{ sakha_my_sessions:()=>[sess({})], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Social Studies'}],
      sakha_session_review:()=>({status:'needs_review',proposed:[{id:'c1',sub_concept_id:'t1',chapter_no:1,chapter_name:'Our Earth',topic:'Time zones',verdict:'pending'}],
        planned:[{sub_concept_id:'t1',chapter_no:1,chapter_name:'Our Earth',topic:'Time zones'},{sub_concept_id:'t2',chapter_no:1,chapter_name:'Our Earth',topic:'Grid'}],
        topics:[{sub_concept_id:'t1',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Time zones'},{sub_concept_id:'t2',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Grid'}]}),
      sakha_confirm_coverage:()=>({topics_covered:2}) }, tables:{ sakha_consents:[{id:'k1'}], sakha_transcripts:[] } });
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  await click(v.el,'Review');
  assert.ok(v.el.textContent.includes('You planned these, but Sakha did not hear them') && v.el.textContent.includes('Grid'));
  await click(v.el,'Yes, covered');
  await click(v.el,'Confirm this period');
  assert.ok(v.el.textContent.includes('Mark every topic Yes or No first'),'planned-only topic must be answered');
  await click(v.el,'I covered it');
  await click(v.el,'Confirm this period');
  assert.deepEqual(db.calls.find(c=>c[0]==='sakha_confirm_coverage')[1],{p_session_id:'s1',p_verdicts:[{id:'c1',covered:true}],p_added:['t2']});
  console.log('7 ok  planned versus covered in review');
  process.exit(0);
})().catch(e=>{ console.log('UI TEST FAILED:', e.message); process.exit(1); });
