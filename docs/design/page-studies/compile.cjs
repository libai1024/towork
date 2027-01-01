// Offline rendering of the design alternatives. No third-party screens are bundled.
const fs = require('node:fs'), path = require('node:path');
const dir = __dirname;
const read = name => fs.readFileSync(path.resolve(dir,name),'utf8');
const root = path.resolve(dir,'../../..');
const pkg = JSON.parse(read('../../../.dart_tool/package_config.json')).packages.find(p=>p.name==='lucide_icons_flutter');
const pack = require('node:url').fileURLToPath(new URL(pkg.rootUri,require('node:url').pathToFileURL(path.join(root,'.dart_tool/package_config.json'))));
const input = fs.readFileSync(path.join(pack,'lib/lucide_icons.dart'),'utf8');
const names = new Map();
for(const match of input.matchAll(/\/\/\/ ([a-z0-9-]+)\s+\/\/\/ !\[[^\]]*\]\(data:image\/svg\+xml;base64,([\w+/=]+)\)/g)){
 const svg = Buffer.from(match[2],'base64').toString('utf8');
 if(!names.has(match[1]))names.set(match[1],svg.slice(svg.indexOf('>',svg.indexOf('<svg'))+1,svg.indexOf('</svg>')).trim());
}
const missed=new Set();
function icon(name,n=20){
 if(!names.has(name)) missed.add(name);
 return `<svg aria-hidden="true" class="line-icon" width="${n}" height="${n}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.75">${names.get(name)||''}</svg>`;
}
function mark(n=32){
 return `<svg class="signature" aria-hidden="true" width="${n}" height="${n*.8}" viewBox="0 0 40 32" fill="var(--clay,#be5837)"><path d="M1.1 8.1C.4 5.2 4.3 3.8 5.7 6.9C7.2 10.2 8.5 17 10.2 21.8C12.9 17.8 15.1 13.4 17.4 10.4C19.2 8.1 21.2 8.7 22 11.6C23 15 23.7 19.2 25.4 22.7C28.2 16.9 32.3 8 36.3 3.4C37.7 1.8 39.8 2.6 38.8 4.8C34.8 12.7 31.2 21.9 28.2 27.2C26.7 30.1 24.3 30.3 22.5 27.7C20.4 24.8 19.6 20.3 18.6 16.7C15.8 20.9 13.8 25.1 11.3 28C9.9 29.8 7.7 29.4 6.6 27.1C4.7 22.9 2.1 12.4 1.1 8.1Z"/></svg>`;
}
const variants = {};
const styles = {};
const files = {sonata:'membership/sonata.jpg',prelude:'membership/prelude.jpg',kimi:'brands/kimi.png',winter:'skins/home_felt_light_face.png'};
function bitmap(p){
 const type = /\.jpg$/.test(p)?'jpeg':'png';
 return 'data:image/'+type+';base64,'+fs.readFileSync(p).toString('base64');
}
function assets(html){
 return html.replace(/asset:([a-z]+)/g,(_,name)=>bitmap(path.join(root,'assets',files[name])));
}
global.register=(key,create)=>{
 const records=variants[key]={};
 const add=(id,title,reason,html)=>{
   if(records[id]||![title,reason,html].every(x=>typeof x==='string'&&x.length>0))throw Error(key+' / '+id);
   records[id]={title,reason,html:assets(html)};
 };
 styles[key]=assets(create(add,icon,mark));
 if(Object.keys(records).length!==28)throw Error('Expected 28 scenes for '+key);
};
const indicators=`<div class="indicators" aria-hidden="true"><b>9:41</b><span>${icon('signal',17)}${icon('wifi',16)}${icon('battery-full',22)}</span></div>`;
function handset(variant,id){
 return `<div class="handset">${indicators}<div class="canvas v${variant}">${variants[variant][id].html}</div><div class="indicator-bar"></div></div>`;
}
const sample=process.argv[2]==='proof';
for(const k of (sample?process.argv[3]:'ABC')) require('./'+k.toLowerCase()+'.js');
const baseCSS=read('frame.css')+'\n'+Object.values(styles).join('\n');
if(missed.size)throw Error('Missing icons '+[...missed].join(', '));
if(sample){
 const ids=process.argv[4]?process.argv[4].split(','):Object.keys(Object.values(variants)[0]);
 fs.mkdirSync(path.join(root,'build/studies'),{recursive:true});
 const width=Number(process.argv[5]||.62);
 const cols=Number(process.argv[6]||4);
 let body=ids.flatMap(id=>Object.keys(variants).map(k=>`<section style="width:${360*width}px;height:${780*width+24}px;overflow:hidden"><div style="height:24px;font:13px system-ui">${k}　${id}</div><div style="transform:scale(${width});transform-origin:0 0">${handset(k,id)}</div></section>`)).join('');
 fs.writeFileSync(path.join(root,'build/studies/proof-'+process.argv[3]+'.html'),`<!doctype html><meta charset="utf-8"><style>${baseCSS}main{display:grid;grid-template-columns:repeat(${cols},max-content);gap:6px}</style><main class="${process.argv[7]||''}">${body}</main>`);
} else {
 require('./review.cjs')({read,root,baseCSS,variants,indicators,mark,bitmap,icon,pack});
}
