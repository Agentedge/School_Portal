const fs=require('fs'), babel=require('@babel/core');
const html=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8');
const m=html.match(/<script type="text\/babel">([\s\S]*?)<\/script>/);
try{ const out=babel.transformSync(m[1],{presets:['@babel/preset-react'],filename:'index.jsx'}); fs.writeFileSync(require('path').join(require('os').tmpdir(),'pathshala-compiled.js'),out.code); console.log('JSX compiles, output', out.code.length,'bytes'); }
catch(e){ console.log('COMPILE ERROR', e.message.slice(0,600)); process.exit(1); }
// Every screen piece that is used must also be defined. (A missing one compiles fine and
// only fails when a person opens that screen.)
{
  const out = fs.readFileSync(require('path').join(require('os').tmpdir(),'pathshala-compiled.js'),'utf8');
  const used = new Set(); let m; const re = /(?:React\.createElement|_jsxs?|_jsxDEV)\(([A-Z][A-Za-z0-9]*)[,)]/g;
  while ((m = re.exec(out))) used.add(m[1]);
  const missing = [...used].filter(n => !new RegExp('(function|const|let|var)\\s+' + n + '\\b').test(out));
  if (missing.length) { console.log('USED BUT NOT DEFINED:', missing.join(', ')); process.exit(1); }
  if (used.size < 10) { console.log('The used-pieces check found too few pieces; it is not reading the compiled page correctly'); process.exit(1); }
  console.log('All', used.size, 'screen pieces that are used are defined');
}
