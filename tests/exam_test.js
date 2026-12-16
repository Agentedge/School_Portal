const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body><div id="root"></div></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), ReactDOMClient=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const jsQR=require('jsqr'); dom.window.qrcode=require('qrcode-generator');
const html=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8');
const src=html.match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Login'));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const types=src.slice(src.indexOf('const EXAM_TYPES'), src.indexOf('];', src.indexOf('const EXAM_TYPES'))+2);
const exams=src.slice(src.indexOf('// ─── Exams — Stage 9'), src.indexOf('function AdminPanel({ assignment'));
const code=babel.transformSync('const HOUSES={};\n'+ui+err+types+exams+'\nmodule.exports={ExamsTab,ExamSheets,examPaginate,examQrText,examQrPath,EXAM_SHEET,EXAM_PRINT_CSS,examTotal,examChoiceProblem};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function load(db){ const mod={exports:{}};
  new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)
    (React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,dom.window.document,setTimeout,clearTimeout); return mod.exports; }
function makeDb(rpc){ const calls=[]; return { calls, rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); } }; }
async function mount(db,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=ReactDOMClient.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(M.ExamsTab,{...props,showToast:m=>toasts.push(m)})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,20)); }); return {el,root,toasts,M}; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
const click=async(el,text)=>{ const b=[...el.querySelectorAll('button')].find(x=>x.textContent.includes(text)); assert.ok(b,'button not found: '+text+' in ['+[...el.querySelectorAll('button')].map(x=>x.textContent).join(' | ')+']');
  await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const type=async(input,v)=>{ await act(async()=>{ Object.getOwnPropertyDescriptor(dom.window.HTMLInputElement.prototype,'value').set.call(input,v); input.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
const pick=async(sel,v)=>{ await act(async()=>{ sel.value=v; sel.dispatchEvent(new dom.window.Event('change',{bubbles:true})); }); await wait(); };
const byLabel=(el,label,tag)=>{ const l=[...el.querySelectorAll('label')].filter(x=>x.textContent.toLowerCase().startsWith(label.toLowerCase())); return l.map(x=>x.parentElement.querySelector(tag)); };
function decode(path,n){ const scale=6, q=4, size=(n+2*q)*scale, px=new Uint8ClampedArray(size*size*4).fill(255);
  const re=/M(\d+) (\d+)h1v1h-1z/g; let m; while((m=re.exec(path))){ const c=+m[1], r=+m[2];
    for(let y=0;y<scale;y++) for(let x=0;x<scale;x++){ const i=(((r+q)*scale+y)*size+(c+q)*scale+x)*4; px[i]=px[i+1]=px[i+2]=0; } }
  const out=jsQR(px,size,size); return out&&out.data; }

const topics=[{sub_concept_id:'t1',chapter_id:'c1',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Time zones'},
  {sub_concept_id:'t2',chapter_id:'c1',subject:'Social Studies',chapter_no:1,chapter_name:'Our Earth',topic:'Grid'},
  {sub_concept_id:'t3',chapter_id:'c12',subject:'Social Studies',chapter_no:12,chapter_name:'French Revolution',topic:'Causes'}];
const codes=['FACT','CHRON','CAUSE','DEF','MAP','ANAL','INC','NIL','OTH'].map((c,i)=>({code:c,meaning:'Meaning '+c,universal:i>5}));
const students=[{student_id:'11111111-1111-4111-8111-111111111111',name:'Asha Rao',roll_number:'1',admission_number:'1446'},{student_id:'22222222-2222-4222-8222-222222222222',name:'Bala K',roll_number:'2',admission_number:'1348'}];
const sheetData=(qs)=>({paper:{id:'p1',paper_no:7,class:'9',section:'A',subject_id:'sub1',subject_name:'Social Studies',exam_type:'Class Test',exam_date:'2026-12-11',title:'Class Test 3',status:'locked'},questions:qs,codes,students});

(async()=>{
  // 1. Teacher: new paper, save, lock, answer sheets with readable QR codes.
  let saved=null, locked=false;
  let db=makeDb({ exam_my_papers:()=>locked?[{id:'p1',paper_no:7,subject_id:'sub1',subject_name:'Social Studies',exam_type:'Class Test',exam_date:'2026-12-11',title:'Class Test 3',status:'locked',question_count:2,total_marks:15,can_edit:true}]:[],
    sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Social Studies'}], exam_setup:()=>({topics,codes}),
    exam_paper_save:(a)=>{ saved=a; return 'p1'; }, exam_paper_lock:()=>{ locked=true; return null; },
    exam_paper_data:(a)=>sheetData(saved.p_questions.map((q,i)=>({q_no:i+1,label:q.label,max_marks:q.max_marks,answer_lines:q.answer_lines,sub_concept_id:q.sub_concept_id,chapter_id:'c1',topic:'Time zones',chapter_no:1,chapter_name:'Our Earth'}))) });
  let v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  assert.ok(v.el.textContent.includes('No exam papers yet'));
  await click(v.el,'New exam paper');
  assert.deepEqual(db.calls.find(c=>c[0]==='exam_setup')[1],{p_class:'9',p_section:'A',p_subject_id:'sub1'});
  await click(v.el,'Save draft');
  assert.ok(v.el.textContent.includes('Give the paper a title and an exam date'));
  await type(byLabel(v.el,'Title','input')[0],'Class Test 3'); await type(byLabel(v.el,'Exam date','input')[0],'2026-12-11');
  await click(v.el,'Save draft');
  assert.ok(v.el.textContent.includes('Question 1: enter the marks'),'marks are required');
  await type(byLabel(v.el,'Marks','input')[0],'5');
  await click(v.el,'Lock paper');
  assert.ok(v.el.textContent.includes('Question 1 has no topic yet'),'lock is blocked until every question has a topic');
  assert.ok(!db.calls.find(c=>c[0]==='exam_paper_lock'));
  await pick(byLabel(v.el,'Chapter','select')[0],'c1');
  assert.deepEqual([...byLabel(v.el,'Topic','select')[0].options].map(o=>o.textContent),['Choose a topic…','Time zones','Grid'],'only topics of the chosen chapter');
  await pick(byLabel(v.el,'Topic','select')[0],'t1');
  await click(v.el,'Add a question');
  assert.equal(byLabel(v.el,'Chapter','select')[1].value,'c1','new question starts in the previous chapter');
  await type(byLabel(v.el,'Marks','input')[1],'10'); await type(byLabel(v.el,'Number on paper','input')[1],'2(a)');
  await pick(byLabel(v.el,'Topic','select')[1],'t2');
  assert.ok(v.el.textContent.includes('2 question(s) · 15 marks · 1 front page(s) per student'));
  await click(v.el,'Save draft');
  assert.deepEqual(saved,{p_paper_id:null,p_class:'9',p_section:'A',p_subject_id:'sub1',p_exam_type:'Class Test',p_exam_date:'2026-12-11',p_title:'Class Test 3',
    p_questions:[{label:'1',max_marks:5,sub_concept_id:'t1',choice_group:null,choice_pick:null},{label:'2(a)',max_marks:10,sub_concept_id:'t2',choice_group:null,choice_pick:null}]});
  assert.equal(v.toasts[0],'Draft saved');
  await click(v.el,'Lock paper');
  assert.ok(v.el.textContent.includes('cannot be changed') && !locked,'first tap only warns');
  await click(v.el,'Lock — yes');
  assert.ok(locked); assert.equal(saved.p_paper_id,'p1','second save updates the same paper');
  assert.deepEqual(db.calls.filter(c=>c[0]==='exam_paper_data').pop()[1],{p_paper_id:'p1',p_with_students:true});
  assert.ok(v.el.textContent.includes('2 student(s) × 1 front page(s) = 2 page(s) to print'));
  assert.ok(v.el.textContent.includes('Print or save as PDF'));
  const host=document.getElementById('exam-print'); let pages=[...host.querySelectorAll('.exam-page')];
  assert.equal(pages.length,2);
  pages.forEach((pg,i)=>{ const svg=[...pg.querySelectorAll('svg')].find(s=>s.querySelector('path')); const n=Number(svg.getAttribute('viewBox').split(' ')[2])-8;
    assert.equal(decode(svg.querySelector('path').getAttribute('d'),n),'AE2:7:'+students[i].student_id+':1:1','QR on page '+i);
    assert.ok(pg.textContent.includes(students[i].name) && pg.textContent.includes('Q 2(a)') && pg.textContent.includes('/ 10') && pg.textContent.includes('CHRON') && pg.textContent.includes('Total') && pg.textContent.includes('/ 15'));
    assert.ok(!pg.textContent.includes('Time zones'),'topics must not be printed'); assert.equal(pg.querySelectorAll('svg').length,5,'4 corner marks + QR'); });
  await pick(byLabel(v.el,'Print for','select')[0],students[1].student_id);
  pages=[...host.querySelectorAll('.exam-page')]; assert.equal(pages.length,1); assert.ok(pages[0].textContent.includes('Bala K'));
  await click(v.el,'Back');
  assert.ok(v.el.textContent.includes('Locked') && v.el.textContent.includes('Front pages') && !v.el.textContent.includes('Edit'));
  await click(v.el,'Discard'); assert.ok(!db.calls.find(c=>c[0]==='exam_paper_discard'),'first tap only asks');
  console.log('1 ok  teacher sets a paper, locks it, sheets carry the right QR codes');

  // 2. Principal: sees all classes, cannot create.
  db=makeDb({ exam_all_papers:()=>[{id:'p1',paper_no:7,class:'9',section:'B',subject_name:'Mathematics',exam_type:'Unit Test 1',exam_date:'2026-12-15',title:'UT1',status:'locked',question_count:3,total_marks:25,can_edit:false},
      {id:'p2',paper_no:8,class:'9',section:'A',subject_name:'English',exam_type:'Class Test',exam_date:'2026-12-16',title:'Draft one',status:'draft',question_count:1,total_marks:5,can_edit:false}],
    exam_paper_data:()=>sheetData([{q_no:1,label:'1',max_marks:25,answer_lines:20,chapter_no:1,chapter_name:'X',topic:'Y'}]) });
  v=await mount(db,{assignment:null,role:'Principal'});
  assert.ok(v.el.textContent.includes('Class 9B · Mathematics · Unit Test 1 · 15 Dec 2026'));
  assert.ok(!v.el.textContent.includes('New exam paper') && !v.el.textContent.includes('Discard') && !v.el.textContent.includes('Edit'));
  assert.equal([...v.el.querySelectorAll('button')].filter(b=>b.textContent==='Front pages').length,1,'only the locked paper offers sheets');
  await click(v.el,'Front pages'); assert.ok(v.el.textContent.includes('Print or save as PDF'));
  console.log('2 ok  principal reads every class, cannot change');

  // 3. Inside the phone app: no print button, a clear note instead. Server errors are shown.
  dom.window.Capacitor={ isNativePlatform:()=>true };
  v=await mount(db,{assignment:null,role:'Principal'}); await click(v.el,'Front pages');
  assert.ok(v.el.textContent.includes('Printing does not work inside the phone app') && !v.el.textContent.includes('Print or save as PDF'));
  delete dom.window.Capacitor;
  db=makeDb({ exam_my_papers:()=>({__err:{message:'boom',code:'42501'}}), sakha_my_subjects:()=>[] });
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'}); assert.ok(v.el.textContent.includes('boom (42501)'));
  db=makeDb({ exam_my_papers:()=>[], sakha_my_subjects:()=>[] });
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  assert.ok(v.el.textContent.includes('not listed as teaching a subject') && !v.el.textContent.includes('New exam paper'));
  v=await mount(db,{assignment:{class:'9',section:'A'},role:'Parent'}); assert.ok(v.el.textContent.includes('available to teachers and the principal'));
  console.log('3 ok  phone app note, errors, no-subject teacher, other roles');

  // 4. Page layout: nothing runs off a page, whatever the mix of questions.
  const M=load(makeDb({})), S=M.EXAM_SHEET; let worst=0;
  for(let n=1;n<=60;n++){ const qs=Array.from({length:n},(_,i)=>({q_no:i+1})); const pg=M.examPaginate(qs); let k=0, totals=0;
    pg.forEach((p,pi)=>{ assert.ok(p.length>0); p.forEach((b,bi)=>{ if(b.total){ totals++; assert.ok(pi===pg.length-1&&bi===p.length-1,'Total is the last row'); } else assert.equal(b.q.q_no,++k,'order kept');
      assert.ok(b.top>=(pi===0?S.firstTop:S.nextTop)+S.head-1e-9); assert.ok(b.top+S.row<=S.bottom+1e-9,'row past the bottom');
      if(bi>0) assert.ok(Math.abs(b.top-p[bi-1].top-S.row)<1e-9,'rows touch'); worst=Math.max(worst,b.top+S.row); }); });
    assert.equal(k,n); assert.equal(totals,1); if(n===20) assert.equal(pg.length,1,'20 questions fit on one page'); if(n===60) assert.equal(pg.length,3); }
  assert.equal(M.examPaginate([]).length,1);
  console.log('4 ok  papers of 1 to 60 questions paginate cleanly (lowest row ends at '+worst.toFixed(1)+' mm of '+S.bottom+')');

  // 4b. Approval: a main exam waits for the principal; the teacher cannot print or enter marks until then.
  {
    const wp={id:'p9',paper_no:9,class:'9',section:'A',subject_id:'sub1',subject_name:'Social Studies',exam_type:'Half Yearly',exam_date:'2026-12-20',title:'Half Yearly SS',status:'locked',question_count:2,total_marks:15,can_edit:true};
    const extra=[{id:'p9',approval_status:'waiting',approval_note:null,choices:[]}];
    let d2=makeDb({ exam_my_papers:()=>[wp], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Social Studies'}], exam_paper_extras:()=>extra });
    let w=await mount(d2,{assignment:{class:'9',section:'A'},role:'Teacher'});
    const names=()=>[...w.el.querySelectorAll('button')].map(b=>b.textContent);
    assert.ok(w.el.textContent.includes('Waiting for approval') && !names().includes('Front pages') && !names().includes('Enter marks'),'teacher waits for approval');
    const decided=[];
    d2=makeDb({ exam_all_papers:()=>[Object.assign({},wp,{can_edit:false})], exam_paper_extras:()=>extra, exam_paper_decide:(a)=>{ decided.push(a); return null; } });
    w=await mount(d2,{assignment:null,role:'Principal'});
    assert.ok(names().includes('Approve') && names().includes('Send back') && names().includes('See the paper') && !names().includes('Marks'));
    await click(w.el,'Send back'); await click(w.el,'Send back now');
    assert.ok(w.el.textContent.includes('Write what the teacher should change') && decided.length===0,'sending back needs a reason');
    await type(byLabel(w.el,'What should the teacher change','input')[0],'Add a map question');
    await click(w.el,'Send back now');
    assert.deepEqual(decided[0],{p_paper_id:'p9',p_approve:false,p_note:'Add a map question'});
    await click(w.el,'Approve');
    assert.deepEqual(decided[1],{p_paper_id:'p9',p_approve:true,p_note:null});
    assert.equal(M.examTotal([{max_marks:5},{max_marks:4,choice_group:1,choice_pick:1},{max_marks:4,choice_group:1,choice_pick:1}]),9);
    assert.ok(M.examChoiceProblem([{max_marks:4,choice_group:1,choice_pick:2},{max_marks:4,choice_group:1,choice_pick:2}]).includes('Choice group A'));
    assert.equal(M.examChoiceProblem([{max_marks:4,choice_group:1,choice_pick:1},{max_marks:4,choice_group:1,choice_pick:1},{max_marks:2}]),'');
    console.log('4b ok approval: teacher waits, principal approves or sends back with a reason; choice group maths');
  }

  // 5. Write a real print file for a 25-student class to check on paper size.
  const {renderToStaticMarkup}=require('react-dom/server');
  const cls=Array.from({length:25},(_,i)=>({student_id:require('crypto').randomUUID(),name:['Sample Student','Another Longer Sample Name Here'][i%2]+' '+(i+1),roll_number:String(i+1),admission_number:String(1300+i)}));
  const qs=[1,1,1,2,2,2,4,4,8].map((m,i)=>({q_no:i+1,label:i===6?'7(a)':String(i+1),max_marks:m}));
  const data=Object.assign(sheetData(qs),{students:cls}); data.paper.title='Class Test 3 — French Revolution';
  const body=renderToStaticMarkup(React.createElement(M.ExamSheets,{data,students:cls}));
  fs.writeFileSync(require('path').join(require('os').tmpdir(),'pathshala-sheets.html'),'<!doctype html><html><head><meta charset="utf-8"><style>'+M.EXAM_PRINT_CSS.replace('#exam-print { display: none; }','')+' body{margin:0}</style></head><body><div id="exam-print">'+body+'</div></body></html>');
  fs.writeFileSync(require('path').join(require('os').tmpdir(),'pathshala-sheets.json'),JSON.stringify({ids:cls.map(c=>c.student_id),pages:M.examPaginate(qs).length}));
  console.log('5 ok  wrote sheets.html: 25 students x '+M.examPaginate(qs).length+' pages');
  process.exit(0);
})().catch(e=>{ console.error('FAILED', e); process.exit(1); });
