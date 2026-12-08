const fs=require('fs'), babel=require('@babel/core');
const html=fs.readFileSync(require('path').join(__dirname,'..','index.html'),'utf8');
const m=html.match(/<script type="text\/babel">([\s\S]*?)<\/script>/);
try{ const out=babel.transformSync(m[1],{presets:['@babel/preset-react'],filename:'index.jsx'}); fs.writeFileSync(require('path').join(require('os').tmpdir(),'pathshala-compiled.js'),out.code); console.log('JSX compiles, output', out.code.length,'bytes'); }
catch(e){ console.log('COMPILE ERROR', e.message.slice(0,600)); process.exit(1); }
