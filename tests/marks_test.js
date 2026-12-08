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
const exams=src.slice(src.indexOf('// ─── Exams — Stage 9'), src.indexOf('function AdminPanel({ students'));
const code=babel.transformSync('const HOUSES={};\n'+ui+err+types+exams+'\nmodule.exports={ExamsTab,examSummary,examResultMap};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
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
const codes=['FACT','CHRON','CAUSE','DEF','MAP','ANAL','INC','NIL','OTH'].map((c,i)=>({code:c,meaning:'Meaning '+c,universal:i>5}));
const studs=['Asha','Bala','Chitra','Dev','Esha'].map((n,i)=>({student_id:'s'+(i+1),name:n+' K',roll_number:String(i+1),admission_number:'10'+i}));
const qs=[{q_no:1,label:'1',max_marks:5,sub_concept_id:'t1',topic:'Time zones',chapter_no:1,chapter_name:'Our Earth'},{q_no:2,label:'2(a)',max_marks:10,sub_concept_id:'t2',topic:'Grid',chapter_no:1,chapter_name:'Our Earth'}];
(async()=>{
  let results=[], absent=[], saves=[], copies=[];
  const sheet=()=>({paper:{id:'p1',paper_no:7,class:'9',section:'A',subject_id:'sub1',subject_name:'Social Studies',exam_type:'Class Test',exam_date:'2026-12-11',title:'Class Test 3',status:'locked'},
    questions:qs,codes,students:studs,results:results.slice(),absent:absent.slice(),can_edit:true});
  const paper={id:'p1',paper_no:7,subject_id:'sub1',subject_name:'Social Studies',exam_type:'Class Test',exam_date:'2026-12-11',title:'Class Test 3',status:'locked',question_count:2,total_marks:15,can_edit:true};
  let db=makeDb({ exam_my_papers:()=>[paper], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Social Studies'}], exam_results_sheet:()=>sheet(),
    exam_results_save:(a)=>{ saves.push(a); if(a.p_absent){ results=results.filter(r=>r.student_id!==a.p_student_id); absent.push(a.p_student_id); return {absent:true,complete:false}; }
      a.p_rows.forEach(r=>{ results=results.filter(x=>!(x.student_id===a.p_student_id&&x.q_no===r.q_no)); results.push({student_id:a.p_student_id,q_no:r.q_no,score:r.score,error_code:r.error_code}); });
      const mine=results.filter(r=>r.student_id===a.p_student_id); return {absent:false,complete:mine.length===2,total:mine.reduce((x,r)=>x+r.score,0),max:15}; },
    exam_copy_targets:()=>[{section:'B'}], exam_paper_copy:(a)=>{ copies.push(a); return 'p2'; } });
  let v=await mount(db,{assignment:{class:'9',section:'A'},role:'Teacher'});
  await click(v.el,'Enter marks');
  assert.ok(v.el.textContent.includes('0 of 5 student(s) entered') && v.el.textContent.includes('Not entered'));
  await click(v.el,'Enter');
  assert.ok(v.el.textContent.includes('1 · Asha K') && v.el.textContent.includes('Q 2(a)'));
  let ins=[...v.el.querySelectorAll('input[type=number]')]; assert.equal(ins.length,2);
  await click(v.el,'Save and go'); assert.ok(v.el.textContent.includes('Enter the marks for at least one question'));
  await type(ins[0],'7'); await click(v.el,'Save and go'); assert.ok(v.el.textContent.includes('Q 1: marks must be between 0 and 5') && saves.length===0,'over the maximum is stopped');
  await type(ins[0],'2'); await type(ins[1],'9.5');
  const fact=[...v.el.querySelectorAll('button')].filter(b=>b.textContent==='FACT')[0];
  await act(async()=>{ fact.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); });
  assert.ok(v.el.textContent.includes('Meaning FACT') && v.el.textContent.includes('Total 11.5 / 15 · 2 of 2'));
  await click(v.el,'Save and go');
  assert.deepEqual(saves[0],{p_paper_id:'p1',p_student_id:'s1',p_absent:false,p_rows:[{q_no:1,score:2,error_code:'FACT'},{q_no:2,score:9.5,error_code:null}]});
  assert.equal(v.toasts[0],'Asha K: 11.5 / 15 saved'); assert.ok(v.el.textContent.includes('2 · Bala K'),'moves to the next student');
  await click(v.el,'Full'); ins=[...v.el.querySelectorAll('input[type=number]')]; assert.equal(ins[0].value,'5');
  await click(v.el,'Save and go'); assert.deepEqual(saves[1].p_rows,[{q_no:1,score:5,error_code:null}]); assert.ok(v.toasts[1].includes('some questions still empty'));
  assert.ok(v.el.textContent.includes('3 · Chitra K'));
  await click(v.el,'Absent for this exam'); assert.deepEqual(saves[2],{p_paper_id:'p1',p_student_id:'s3',p_absent:true,p_rows:null}); assert.equal(v.toasts[2],'Chitra K marked absent');
  await click(v.el,'Back');
  let t=v.el.textContent;
  for (const x of ['1 of 5 student(s) entered · 1 absent','11.5 / 15','1 of 2 questions entered','Absent','Question by question','Q 1 · average 3.5 / 5 (70%)','common mistake FACT (1)','Time zones']) assert.ok(t.includes(x),'missing '+x+'\n'+t);
  assert.ok(!t.includes('Topics to revise'),'needs 5 results before calling a topic weak');
  // change an entered student: fields prefilled
  await click(v.el,'Change'); ins=[...v.el.querySelectorAll('input[type=number]')]; assert.equal(ins[0].value,'2'); assert.equal(ins[1].value,'9.5');
  await click(v.el,'Back'); await click(v.el,'Back');
  await click(v.el,'Copy to another section'); await click(v.el,'Copy to 9B');
  assert.deepEqual(copies[0],{p_paper_id:'p1',p_section:'B'}); assert.ok(v.toasts[3].includes('Copied to 9B as a draft'));
  console.log('1 ok  teacher enters marks and mistake codes, absent, partial, summary, copy to 9B');

  // 2. Summary maths with a full class, and a principal who can only read.
  const M=load(makeDb({}));
  results=[]; [[1,9,'FACT'],[2,10,'FACT'],[1,8,'CHRON'],[3,9,null],[2,10,'FACT']].forEach((r,i)=>{ results.push({student_id:'s'+(i+1),q_no:1,score:r[0],error_code:r[2]}); results.push({student_id:'s'+(i+1),q_no:2,score:r[1],error_code:null}); });
  absent=[]; const sm=M.examSummary(sheet());
  assert.equal(sm.qs[0].pct,36); assert.equal(sm.qs[0].top,'FACT'); assert.equal(sm.qs[0].topCount,3); assert.equal(sm.qs[1].pct,92);
  assert.deepEqual(sm.weak.map(w=>[w.topic,w.pct]),[['Time zones',36]]);
  db=makeDb({ exam_all_papers:()=>[Object.assign({},paper,{class:'9',section:'A',can_edit:false})], exam_results_sheet:()=>Object.assign(sheet(),{can_edit:false}) });
  v=await mount(db,{assignment:null,role:'Principal'});
  await click(v.el,'Marks'); t=v.el.textContent;
  assert.ok(t.includes('5 of 5 student(s) entered') && t.includes('Topics to revise') && t.includes('36% · Ch 1 · Our Earth → Time zones'));
  assert.ok(![...v.el.querySelectorAll('button')].some(b=>b.textContent==='Enter'||b.textContent==='Change'),'principal cannot enter marks');
  console.log('2 ok  class summary finds the weak topic; principal reads only');
  process.exit(0);
})().catch(e=>{ console.error('FAILED',e); process.exit(1); });
