const fs = require('node:fs');
const path = require('node:path');
const groups = require('./catalog.cjs');

module.exports = ({read,root,variants,baseCSS,indicators,mark,bitmap,icon,pack})=>{
  const arg = key => process.argv.find(x=>x.startsWith('--'+key+'='))?.split('=').slice(1).join('=');
  const dest = path.resolve(arg('out') || path.join(root,'build/studies/ToWork.html'));
  fs.mkdirSync(path.dirname(dest),{recursive:true});
  const ids=groups.flatMap(([,items])=>items.map(i=>i[0]));
  const scenes = ['membership-free','membership-beta','membership-pro','membership-max','membership-yearly','membership-current','membership-success'];
  const shots = {};
  for(const id of ids)for(const variant of Object.values(variants)){
    if(!variant[id])throw Error('Missing proposal for '+id);
  }
  for(const kind of ['before','phone','small']){
    const dir = arg(kind);
    if(!dir)continue;
    const files=shots[kind]={};
    for(const id of [...ids,...scenes]){
      const pair=['light','dark'].map(tone=>path.join(dir,'audit-android-'+id+'-'+tone+'.png'));
      if(pair.every(p=>fs.existsSync(p)))files[id]=pair.map(bitmap);
    }
  }
  const icons = Object.fromEntries(['arrow-left','arrow-right','sun','moon','check','download','x','search','expand','sliders-horizontal','bookmark','panel-left','notebook-pen','chevron-down','chevron-right','maximize-2','columns-3','maximize','info','arrow-up-right'].map(id=>[id,icon(id,17)]));
  const json=JSON.stringify({groups,variants,shots,indicators,icons,brand:mark(27)}).replaceAll('<','\\u003c');
  const license=fs.readFileSync(path.join(pack,'LICENSE'),'utf8');
  const body=read('review.html')
    .replace('/* DESIGN */',()=>baseCSS+'\n'+read('review.css'))
    .replace('/* DATA */',()=>json)
    .replace('/* JS */',()=>read('review.js'))
    .replace('<!-- LICENSE -->',()=>'<!-- lucide_icons_flutter\n'+license+' -->');
  fs.writeFileSync(dest,body);
  console.log('Saved',dest,body.length,'characters.',ids.length,'pages.', Object.keys(variants).length,'directions.',Object.entries(shots).map(([k,v])=>[k,Object.keys(v).length*2]));
};
