// Stage 20: AI paper assistant, old question papers, reading a front page photo.
const fs=require('fs'), babel=require('@babel/core'), {JSDOM}=require('jsdom'), assert=require('assert');
const dom=new JSDOM('<!doctype html><html><body></body></html>',{url:'https://localhost/',pretendToBeVisual:true});
global.window=dom.window; global.document=dom.window.document; global.navigator=dom.window.navigator; global.IS_REACT_ACT_ENVIRONMENT=true;
const React=require('react'), ReactDOMClient=require('react-dom/client'), ReactDOM=require('react-dom'), {act}=require('react-dom/test-utils');
const src=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8').match(/<script type="text\/babel">([\s\S]*?)<\/script>/)[1];
const ui=src.slice(src.indexOf('const font '), src.indexOf('// ─── Login'));
const err=src.slice(src.indexOf('function dbErrText'), src.indexOf('const REQ_STATUS'));
const types=src.slice(src.indexOf('const EXAM_TYPES'), src.indexOf('];', src.indexOf('const EXAM_TYPES'))+2);
const exams=src.slice(src.indexOf('// ─── Exams — Stage 9'), src.indexOf('function AdminPanel({ assignment'));
const code=babel.transformSync('const HOUSES={};\n'+ui+err+types+exams+'\nmodule.exports={ExamsTab,examRowsFromPhoto,examParseQr};',{presets:[['@babel/preset-react',{runtime:'classic'}]]}).code;
function load(db){ const mod={exports:{}};
  new Function('React','ReactDOM','useState','useRef','useEffect','db','module','window','document','setTimeout','clearTimeout',code)
    (React,ReactDOM,React.useState,React.useRef,React.useEffect,db,mod,dom.window,dom.window.document,setTimeout,clearTimeout); return mod.exports; }
function makeDb(rpc,invoke){ const calls=[]; return { calls, rpc:(n,a)=>{ calls.push([n,a]); const r=rpc[n]?rpc[n](a):null; return Promise.resolve(r&&r.__err?{data:null,error:r.__err}:{data:r,error:null}); },
  functions:{ invoke:(n,o)=>{ calls.push(['invoke:'+n,o.body]); return Promise.resolve({data:invoke(o.body),error:null}); } },
  storage:{ from:(b)=>({ upload:(path,file,opt)=>{ calls.push(['upload:'+b,path,opt.contentType]); return Promise.resolve({error:null}); } }) } }; }
async function mount(db,props){ const M=load(db); const el=document.createElement('div'); document.body.appendChild(el); const root=ReactDOMClient.createRoot(el); const toasts=[];
  await act(async()=>{ root.render(React.createElement(M.ExamsTab,{...props,showToast:m=>toasts.push(m)})); }); await act(async()=>{ await new Promise(r=>setTimeout(r,20)); }); return {el,toasts,M}; }
const wait=()=>act(async()=>{ await new Promise(r=>setTimeout(r,30)); });
const click=async(el,text)=>{ const b=[...el.querySelectorAll('button')].find(x=>x.textContent.includes(text)); assert.ok(b,'button not found: '+text+' in ['+[...el.querySelectorAll('button')].map(x=>x.textContent).join(' | ')+']');
  await act(async()=>{ b.dispatchEvent(new dom.window.MouseEvent('click',{bubbles:true})); }); await wait(); };
const type=async(input,v)=>{ await act(async()=>{ Object.getOwnPropertyDescriptor(dom.window.HTMLInputElement.prototype,'value').set.call(input,v); input.dispatchEvent(new dom.window.Event('input',{bubbles:true})); }); };
const byLabel=(el,label,tag)=>{ const l=[...el.querySelectorAll('label')].filter(x=>x.textContent.toLowerCase().startsWith(label.toLowerCase())); return l.map(x=>x.parentElement.querySelector(tag)); };
const topics=[{sub_concept_id:'t1',chapter_id:'c1',subject:'Mathematics',chapter_no:1,chapter_name:'Real Numbers',topic:'Division algorithm'},{sub_concept_id:'t2',chapter_id:'c1',subject:'Mathematics',chapter_no:1,chapter_name:'Real Numbers',topic:'HCF'}];
const codes=['SE','CE','CON','STEP','UNIT','NOT','INC','NIL','OTH'].map((c,i)=>({code:c,meaning:'Meaning '+c,universal:i>5}));
(async()=>{
  // 1. The assistant suggests; the teacher adds one and skips one; texts are saved with where they came from.
  const sugg=[{type:'mcq',text:'Which remainder is possible when dividing by 5?\n(a) 5   (b) 4   (c) 6   (d) 7',marks:1,sub_concept_id:'t1',topic:'Division algorithm',chapter_no:1,chapter:'Real Numbers',gaps:7,answer:'(b) 4',why:'Seven students accept a remainder equal to the divisor.',source:'ai'},
    {type:'written',text:'Find the HCF of 96 and 404.',marks:2,sub_concept_id:'t2',topic:'HCF',chapter_no:1,chapter:'Real Numbers',gaps:0,answer:'4',why:'From the 2025 paper.',source:'old_paper'}];
  let saved=null, texts=null;
  let db=makeDb({ exam_my_papers:()=>[], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Mathematics'}], exam_setup:()=>({topics,codes}),
    exam_paper_save:(a)=>{ saved=a; return 'p1'; }, exam_paper_texts_set:(a)=>{ texts=a; return null; } }, (b)=>b.action==='suggest'?{suggestions:sugg,old_papers:1}:{error:'no'});
  let v=await mount(db,{assignment:{class:'10',section:'A'},role:'Teacher'});
  await click(v.el,'New exam paper');
  assert.ok(v.el.textContent.includes('AI paper assistant') && v.el.textContent.includes('Check every question and answer yourself'));
  await type(byLabel(v.el,'Written','input')[0],'30'); await click(v.el,'Suggest questions');
  assert.ok(v.el.textContent.includes('Ask for between 1 and 25 questions') && !db.calls.some(c=>c[0]==='invoke:exam-ai'),'too many is stopped before the AI is called');
  await type(byLabel(v.el,'Written','input')[0],'1'); await click(v.el,'Suggest questions');
  const asked=db.calls.find(c=>c[0]==='invoke:exam-ai')[1];
  assert.deepEqual(asked,{action:'suggest',class:'10',section:'A',subject_id:'sub1',chapter_id:null,written:1,mcq:3,fill:2,use_old:true});
  let t=v.el.textContent;
  for (const x of ['Multiple choice · 1 mark','7 student(s) have a gap here','Answer: (b) 4','Why: Seven students','from an old paper, word for word','Find the HCF of 96 and 404.']) assert.ok(t.includes(x),'missing '+x);
  assert.equal(v.el.querySelectorAll('textarea').length,1,'nothing is added by itself');
  await click(v.el,'Add to the paper');
  assert.equal(v.el.querySelectorAll('textarea').length,1,'the first suggestion replaces the empty question'); assert.ok(v.el.querySelector('textarea').value.startsWith('Which remainder'));
  assert.ok(v.el.textContent.includes('suggested by the AI assistant') && v.el.textContent.includes('1 question(s) · 1 marks'));
  await click(v.el,'Skip'); assert.ok(v.el.textContent.includes('No suggestions left'));
  await type(byLabel(v.el,'Title','input')[0],'Unit Test 2'); await type(byLabel(v.el,'Exam date','input')[0],'2026-12-20');
  await click(v.el,'Save draft');
  assert.deepEqual(saved.p_questions,[{label:'1',max_marks:1,sub_concept_id:'t1',choice_group:null,choice_pick:null}]);
  assert.deepEqual(texts,{p_paper_id:'p1',p_rows:[{q_no:1,text:sugg[0].text,type:'mcq',source:'ai'}]});
  console.log('1 ok  assistant: asks, shows why and the answer, adds only what the teacher taps, saves the source');

  // 2. Old papers: list, upload, read.
  let papers=[{id:'o1',title:'Annual 2024',year:'2024',kind:'board',subject:'Mathematics',status:'failed',fail_reason:'No questions could be read',questions:0,by:'Akash Babu'}];
  db=makeDb({ exam_my_papers:()=>[], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Mathematics'}],
    old_papers_list:()=>({subjects:[{subject_id:'sub1',subject_name:'Mathematics'}],papers}), old_paper_add:()=>({id:'o2',path:'o2/paper.pdf'}) },
    (b)=>{ if(b.action==='read_old_paper'){ papers=[{id:b.id,title:'Half Yearly 2025',year:'2025',kind:'school',subject:'Mathematics',status:'read',questions:24,by:'Akash Babu'}].concat(papers.filter(p=>p.id!==b.id)); return {ok:true,questions:24}; } return {error:'x'}; });
  v=await mount(db,{assignment:{class:'10',section:'A'},role:'Teacher'});
  await click(v.el,'Old question papers'); t=v.el.textContent;
  assert.deepEqual(db.calls.find(c=>c[0]==='old_papers_list'),['old_papers_list',{p_class:'10'}]);
  for (const x of ['Annual 2024 · 2024','Mathematics · Board paper · added by Akash Babu','Could not be read: No questions could be read','Try reading it again','Add a paper · Class 10']) assert.ok(t.includes(x),'missing '+x);
  const fileInput=v.el.querySelector('input[type=file]');
  const give=async(file)=>{ Object.defineProperty(fileInput,'files',{value:[file],configurable:true}); await act(async()=>{ fileInput.dispatchEvent(new dom.window.Event('change',{bubbles:true})); }); await wait(); };
  await give({type:'application/pdf',size:1000,name:'p.pdf'}); assert.ok(v.el.textContent.includes('give the paper a title first') && !db.calls.some(c=>c[0]==='old_paper_add'));
  await type(byLabel(v.el,'Title','input')[0],'Half Yearly 2025'); await type(byLabel(v.el,'Year','input')[0],'2025');
  await give({type:'text/plain',size:10,name:'x.txt'}); assert.ok(v.el.textContent.includes('must be a PDF or a photo'));
  await give({type:'application/pdf',size:9*1024*1024,name:'big.pdf'}); assert.ok(v.el.textContent.includes('larger than 8 MB'));
  await give({type:'application/pdf',size:1000,name:'p.pdf'});
  assert.deepEqual(db.calls.find(c=>c[0]==='old_paper_add')[1],{p_class:'10',p_subject_id:'sub1',p_title:'Half Yearly 2025',p_year:'2025',p_kind:'school',p_ext:'pdf'});
  assert.deepEqual(db.calls.find(c=>c[0]==='upload:old-papers'),['upload:old-papers','o2/paper.pdf','application/pdf']);
  assert.deepEqual(db.calls.find(c=>c[0]==='invoke:exam-ai')[1],{action:'read_old_paper',id:'o2'});
  assert.ok(v.el.textContent.includes('24 question(s) read') && v.toasts[0]==='Paper read: 24 question(s) found');
  console.log('2 ok  old papers: wrong files stopped, upload, read once, result shown');

  // 3. What the photo reader returns becomes rows to check; the QR text names the sheet.
  const M=v.M, data={questions:[{q_no:1,label:'1',max_marks:5},{q_no:2,label:'2',max_marks:5},{q_no:3,label:'3',max_marks:4}]};
  let g=M.examRowsFromPhoto(data,{rows:[{q_no:1,marks:5,code:'',sure:true},{q_no:2,marks:3,code:'CE',sure:true},{q_no:3,marks:null,code:'',sure:false}],total:10});
  assert.deepEqual(g.rows,{1:{score:'5',code:''},2:{score:'3',code:'CE'},3:{score:'',code:''}}); assert.deepEqual(g.check,{3:true});
  assert.ok(g.note.includes('total written on the sheet is 10 but the rows read from the photo add up to 8'));
  g=M.examRowsFromPhoto(data,{rows:[{q_no:1,marks:5,code:'',sure:true},{q_no:2,marks:3,code:'',sure:true},{q_no:3,marks:4,code:'',sure:false}],total:12});
  assert.deepEqual(g.check,{2:true,3:true},'marks lost with no circle read, or an unsure row, must be checked'); assert.ok(g.note.startsWith('Read from the photo. Check every row'));
  assert.ok(M.examRowsFromPhoto(data,{rows:[]}).note.includes('No marks could be read'));
  assert.deepEqual(M.examParseQr('AE2:7:11111111-1111-4111-8111-111111111111:1:1'),{paperNo:7,studentId:'11111111-1111-4111-8111-111111111111'});
  assert.equal(M.examParseQr('AE1:7:x:1:1'),null); assert.equal(M.examParseQr('hello'),null);
  console.log('3 ok  photo rows: unsure rows flagged, totals compared, QR text checked');
  // Whole paper at a level: the plan and its reasons are shown, add-all adds every question, nothing is added by itself.
  {
    const plan={level:'tough',level_name:'Tough',questions:3,total_marks:7,weak_marks:6,weak_questions:2,has_data:true,class_size:25,hardness:{easy:1,medium:0,hard:2},weak_topics:[{topic:'HCF',gaps:9}],notes:[]};
    const sg=[{type:'mcq',text:'Pick one\n(a) 1   (b) 2   (c) 3   (d) 4',marks:1,sub_concept_id:'t1',topic:'Division algorithm',chapter_no:1,chapter:'Real Numbers',gaps:0,hardness:'easy',weak:false,answer:'(b)',why:'Not tested in this class yet',source:'ai'},
      {type:'written',text:'Find the HCF of 96 and 404 by two methods.',marks:2,sub_concept_id:'t2',topic:'HCF',chapter_no:1,chapter:'Real Numbers',gaps:9,hardness:'hard',weak:true,answer:'4',why:'9 of 25 students have an open gap on this topic',source:'ai'},
      {type:'written',text:'Explain why the HCF method works.',marks:4,sub_concept_id:'t2',topic:'HCF',chapter_no:1,chapter:'Real Numbers',gaps:9,hardness:'hard',weak:true,answer:'Key points',why:'9 of 25 students have an open gap on this topic',source:'ai'}];
    const db3=makeDb({ exam_my_papers:()=>[], sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Mathematics'}], exam_setup:()=>({topics,codes}) }, (b)=>b.level?{plan,suggestions:sg}:{error:'no'});
    const w=await mount(db3,{assignment:{class:'10',section:'A'},role:'Teacher'});
    await click(w.el,'New exam paper');
    assert.ok(w.el.textContent.includes('Or plan the whole paper') && w.el.textContent.includes('Two things make a paper tough'));
    await type(byLabel(w.el,'Written','input')[0],'1'); await type(byLabel(w.el,'Multiple choice','input')[0],'1'); await type(byLabel(w.el,'Fill in blank','input')[0],'0'); await click(w.el,'Tough');
    assert.ok(w.el.textContent.includes('between 3 and 30 questions') && !db3.calls.some(c=>c[0]==='invoke:paper-plan'),'too few is stopped before the AI is called');
    await type(byLabel(w.el,'Written','input')[0],'2'); await click(w.el,'Tough');
    assert.deepEqual(db3.calls.find(c=>c[0]==='invoke:paper-plan')[1],{class:'10',section:'A',subject_id:'sub1',chapter_id:null,level:'tough',written:2,mcq:1,fill:0});
    const t3=w.el.textContent;
    for (const x of ['Tough paper: 3 questions, 7 marks','Why it is tough','6 of 7 marks (86%) are on topics where this class has open learning gaps','HCF (9 of 25 students)','2 hard, 0 medium, 1 easy','Add all 3 to the paper','· hard · weak topic','Why: 9 of 25 students have an open gap']) assert.ok(t3.includes(x),'missing '+x);
    assert.equal(w.el.querySelectorAll('textarea').length,1,'nothing is added by itself');
    await click(w.el,'Add all 3 to the paper');
    assert.equal(w.el.querySelectorAll('textarea').length,3); assert.ok(w.el.textContent.includes('3 question(s) · 7 marks') && w.toasts.some(m=>m.includes('Read each one')));
    console.log('5 ok  whole paper at a level: reasons shown with their numbers, add all, nothing added by itself');
  }
  // The question paper: texts, marks, choice instruction, missing text flagged.
  {
    const data={paper:{id:'p9',paper_no:9,class:'9',section:'T',subject_id:'sub1',subject_name:'Mathematics',exam_type:'Class Test',exam_date:'2026-12-15',title:'TEST paper',status:'locked'},
      questions:[{q_no:1,label:'1',max_marks:1,sub_concept_id:'t1',chapter_id:'c1',chapter_no:1,chapter_name:'Real Numbers',topic:'Division algorithm'},{q_no:2,label:'2',max_marks:4,sub_concept_id:'t2',chapter_id:'c1',chapter_no:1,chapter_name:'Real Numbers',topic:'HCF'},
        {q_no:3,label:'3',max_marks:4,sub_concept_id:'t2',chapter_id:'c1',chapter_no:1,chapter_name:'Real Numbers',topic:'HCF'}],codes,students:[]};
    const db4=makeDb({ exam_my_papers:()=>[{id:'p9',paper_no:9,subject_id:'sub1',subject_name:'Mathematics',exam_type:'Class Test',exam_date:'2026-12-15',title:'TEST paper',status:'locked',question_count:3,total_marks:5,can_edit:true}],
      sakha_my_subjects:()=>[{subject_id:'sub1',subject_name:'Mathematics'}], exam_paper_data:()=>data,
      exam_paper_extras:()=>[{id:'p9',approval_status:'not_needed',approval_note:null,choices:[{q_no:2,choice_group:1,choice_pick:1},{q_no:3,choice_group:1,choice_pick:1}]}],
      exam_paper_texts:()=>[{q_no:1,text:'The coefficient of x in 3x + 2 is ____.',type:'fill',source:'teacher'},{q_no:2,text:'Find the zero of 3x + 12.',type:'written',source:'ai'}] }, ()=>({}));
    const q=await mount(db4,{assignment:{class:'9',section:'T'},role:'Teacher'});
    await click(q.el,'Question paper'); const t4=q.el.textContent;
    for (const x of ['St. Stephen\'s School','Class Test · Mathematics · Class 9','Maximum marks: 5','Questions 2 and 3: answer any 1. Each carries 4 marks.','The coefficient of x in 3x + 2 is ____.','[4]','(question text not entered)','1 question(s) have no text yet','Print or save as PDF'])
      assert.ok(t4.includes(x),'missing '+x+' in '+t4.slice(0,900));
    assert.ok([...document.querySelectorAll('#exam-print')].some(x=>x.textContent.includes('Find the zero of 3x + 12.')),'the printed copy holds the paper');
    await click(q.el,'← Back'); assert.ok(q.el.textContent.includes('Front pages'));
    console.log('6 ok  question paper: header, choice instruction, texts and marks, missing text flagged, sent to the printer holder');
  }
  process.exit(0);
})().catch(e=>{ console.error('FAILED', e); process.exit(1); });
