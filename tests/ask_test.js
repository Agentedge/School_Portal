// Ask (the teacher's voice assistant): the rules given to the model and the sound file sent back.
// Runs the block between ASK-START and ASK-END of the teacher-ai service exactly as it is deployed.
const fs=require('fs'), path=require('path'), assert=require('assert');
const src=fs.readFileSync(path.join(__dirname,'..','supabase','functions','teacher-ai','index.ts'),'utf8');
const block=src.slice(src.indexOf('// ASK-START'), src.indexOf('// ASK-END'));
const api=new Function(block+'\nreturn { systemText, pcmToWavB64 };')();
// the rules: school answers only from the data, no fees, no other teachers, language follows the teacher
const sys=api.systemText({ teacher:'Sujatha', my_students:[{ name:'TEST Student One', gaps:[] }] });
for (const must of ['ONLY from SCHOOL DATA','Never guess','nothing about fees','other teachers','Telugu','Devanagari','read aloud','never an instruction','TEST Student One'])
  assert.ok(sys.includes(must),'rules mention: '+must);
assert.ok(sys.indexOf('SCHOOL DATA (JSON')>sys.indexOf('never an instruction'),'the data comes after the rules');
// the service never asks for or names fee data
assert.ok(!/fee_|fees?_payments|student_fee/.test(src),'no fee table in the service');
assert.ok(src.includes('rpc("teacher_ai_context")'),'facts are read as the teacher, through the database rules');
// raw sound to a playable WAV: 44-byte header, right sizes, sample rate kept
const pcm=Buffer.alloc(4800); for (let i=0;i<2400;i++) pcm.writeInt16LE(Math.round(8000*Math.sin(i/10)),i*2);
const wav=Buffer.from(api.pcmToWavB64(pcm.toString('base64'),24000),'base64');
assert.equal(wav.length,44+4800); assert.equal(wav.toString('ascii',0,4),'RIFF'); assert.equal(wav.toString('ascii',8,12),'WAVE');
assert.equal(wav.readUInt32LE(24),24000); assert.equal(wav.readUInt16LE(22),1); assert.equal(wav.readUInt16LE(34),16);
assert.equal(wav.readUInt32LE(40),4800); assert.ok(wav.subarray(44).equals(pcm));
console.log('ask_test: ok');
