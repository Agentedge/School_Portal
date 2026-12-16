// The plan behind "plan the whole paper": which topics and how hard, worked out without any AI.
// Runs the block between PLAN-START and PLAN-END of the paper-plan service exactly as it is deployed.
const fs=require('fs'), path=require('path'), assert=require('assert');
const src=fs.readFileSync(path.join(__dirname,'..','supabase','functions','paper-plan','index.ts'),'utf8');
const block=src.slice(src.indexOf('// PLAN-START'), src.indexOf('// PLAN-END'));
const buildPlan=new Function(block+'\nreturn buildPlan;')();
const T=(n,g,t)=>({id:'t'+n,chapter_id:'c',chapter_no:1,chapter:'Ch',topic:'Topic '+n,gaps:g,tested:t});
const topics=[T(1,9,25),T(2,6,25),T(3,0,25),T(4,0,25),T(5,0,0),T(6,0,0),T(7,3,25),T(8,0,0)];
const want={written:5,mcq:5,fill:2};
const e=buildPlan(topics,25,'easy',want).plan, m=buildPlan(topics,25,'medium',want).plan, t=buildPlan(topics,25,'tough',want);
// same paper size at every level; only where the marks sit and how hard the questions are changes
assert.equal(e.total_marks,27); assert.equal(m.total_marks,27); assert.equal(t.plan.total_marks,27); assert.equal(t.plan.questions,12);
assert.ok(e.weak_marks<m.weak_marks && m.weak_marks<t.plan.weak_marks,'weak-topic marks rise with the level: '+[e.weak_marks,m.weak_marks,t.plan.weak_marks]);
assert.ok(t.plan.weak_marks/27>0.6 && e.weak_marks/27<0.2);
assert.ok(e.hardness.hard<m.hardness.hard && m.hardness.hard<t.plan.hardness.hard && e.hardness.easy>t.plan.hardness.easy);
for (const p of [e,m,t.plan]) assert.equal(p.hardness.easy+p.hardness.medium+p.hardness.hard,12);
// tough: the 8-mark question is on the topic with the most gaps and is hard; every slot has a topic
const big=t.slots.find(s=>s.marks===8); assert.ok(big.weak && big.hardness==='hard' && Number(big.topic.gaps)>0);
assert.ok(t.slots.every(s=>s.topic && s.hardness)); assert.deepEqual(t.plan.weak_topics.map(x=>x.topic).sort(),['Topic 1','Topic 2','Topic 7']);
// a class with no marked exam: nothing is called weak, the note says so, hardness still follows the level
const n=buildPlan(topics.map(x=>({...x,gaps:0,tested:0})),25,'tough',{written:3,mcq:3,fill:0}).plan;
assert.equal(n.weak_marks,0); assert.equal(n.has_data,false); assert.ok(n.notes[0].includes('does not know its weak topics')); assert.equal(n.hardness.hard,3);
// tested, but no open gap: said plainly
const g=buildPlan(topics.map(x=>({...x,gaps:0})),25,'medium',want).plan; assert.ok(g.has_data && g.weak_marks===0 && g.notes[0].includes('no open learning gap'));
// only weak topics exist: every question lands on one
const w=buildPlan([T(1,9,25),T(2,4,25)],25,'easy',{written:2,mcq:2,fill:0}); assert.ok(w.slots.every(s=>s.weak));
console.log('1 ok  paper plan: weak-topic marks and hard questions rise from easy to tough; no-data and no-gap cases are said plainly');
