'use strict';
const $ = selector => document.querySelector(selector);
const {groups,variants,shots,indicators,icons,brand} = JSON.parse($('#payload').textContent);
const pages = groups.flatMap(([group,entries]) => entries.map(([id,title,pick,reason]) => ({group,id,title,pick,reason})));
const names={A:'页面结构',B:'组件交互',C:'内容排版'};
const steps={membership:'默认预选','membership-free':'免费档','membership-beta':'Beta 档','membership-pro':'Pro 月付','membership-max':'Max 月付','membership-yearly':'预选年付','membership-success':'切换完成','membership-current':'重新打开'};
const sets={before:'上一版',phone:'常规手机',small:'窄屏大字'};
const $data='towork-review-v1';
const idx=id=>pages.findIndex(page=>page.id===id);
const data={picks:{},notes:{}};
let mode='ABC',night=false,selected=idx('membership'),step='membership',storage=true;
try{
 const old=JSON.parse(localStorage.getItem($data)||'{}');
 for (const {id} of pages) {
  if(['A','B','C'].includes(old?.picks?.[id])) data.picks[id]=old.picks[id];
  if(typeof old?.notes?.[id]==='string') data.notes[id]=old.notes[id].slice(0,800);
 }
}catch{storage=false}
function save(){
 try{localStorage.setItem($data,JSON.stringify(data))}catch{storage=false}
 $('#persist').textContent=storage?' 偏好只保存在当前浏览器。':' 浏览器限制了本地存储，请在关闭前导出偏好。';
}
const num=i=>String(i+1).padStart(2,'0');
const current=()=>pages[selected];
const esc=s=>s.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
function button(label,cls,fn,pressed){
 const el=document.createElement('button');
 el.type='button'; el.innerHTML=label; el.className=cls;
 if(pressed!==undefined)el.setAttribute('aria-pressed',String(pressed));
 el.onclick=fn;
 return el;
}
function phone(id,variant){
 return '<div class="handset">'+indicators+'<div class="canvas v'+variant+'" aria-label="静态设计稿">'+variants[variant][id].html+'</div><div class="indicator-bar" aria-hidden="true"></div></div>';
}
const scaler=new ResizeObserver(list=>{
 for(const {target,contentRect} of list)target.style.setProperty('--scale',String(contentRect.width/360));
});
function frame(markup,screen){
 const box = document.createElement('div');
 box.className=screen?'frame screen':'frame';
 box.innerHTML=markup;
 if(!screen)scaler.observe(box);
 return box;
}
function addPageLinks(){
 $('#index').replaceChildren();
 const query=$('#search').value.toLowerCase().trim();
 let last,count=0;
 pages.forEach(({id,group,title},i)=>{
  if(query && ![id,group,title,num(i),...Object.values(variants).map(x=>x[id].title)].join(' ').toLowerCase().includes(query))return;
  if(last!==group){
   const section=document.createElement('div');
   section.className='index-title'; section.textContent=group; $('#index').append(section);last=group;
  }
  const link=button('<span class="n">'+num(i)+'</span>'+title+'<span class="flag">'+(data.picks[id]||'')+'</span>',
    'navitem'+(selected===i?' active':''),()=>go(i));
  if(selected===i)link.setAttribute('aria-current','page');
  $('#index').append(link);count++;
 });
 if(!count)$('#index').textContent='没有匹配场景';
 $('#picker').value=selected;
 $('#saved').innerHTML=icons.bookmark+'<span class="optional">已选 </span>'+Object.keys(data.picks).length;
}
function go(i){
 selected=(i+pages.length)%pages.length;step='membership';
 draw();
 const active=$('.navitem.active');
 if(active){const list=$('#index'),r=active.getBoundingClientRect(),p=list.getBoundingClientRect();
   if(r.bottom>p.bottom||r.top<p.top)list.scrollTop+=r.top-p.top-p.height*.35;}
 window.scrollTo(0,0);
}
function setMode(next){mode=next;step='membership';draw()}
function titleBar(title,tag,zoom){
 const bar=document.createElement('div');bar.className='capline';
 bar.innerHTML=(tag?'<span class="token">'+tag+'</span>':'')+'<b>'+title+'</b>';
 const el=button(icons['maximize-2'],'zoom',zoom);
 el.setAttribute('aria-label','放大'+title);bar.append(el);
 return bar;
}
function modal(title,contents){
 const dialog=$('#modal');
 $('.dialog-bar strong').textContent=title;
 $('#detail').replaceChildren(...contents);
 dialog.showModal();dialog.scrollTop=0;
}
function proposal(k){
 const {id}=current();
 const {title,reason}=variants[k][id];
 const study=document.createElement('div');study.className='study';
 const description=document.createElement('p');
 description.className='reason';description.textContent=reason;
 const view=()=>frame(phone(id,k),false);
 const zoom=()=>modal(k+'　'+title,[view(),description.cloneNode(true)]);
 const line=document.createElement('div');line.className='pickline';
 const isSelected=data.picks[id]===k;
 const pick=button(isSelected?icons.check+' 已选 '+k:icons.bookmark+' 选 '+k,'pick'+(isSelected?' on':''),()=>{
  if(data.picks[id]===k)delete data.picks[id];else data.picks[id]=k;
  save();
  const scroll=$('#grid').scrollLeft;
  showStudies();addPageLinks();$('#grid').scrollLeft=scroll;
  document.querySelector('[data-pick="'+k+'"]')?.focus({preventScroll:true});
 },isSelected);
 pick.dataset.pick=k;
 const note=document.createElement('small');note.textContent=names[k];
 line.append(pick,note);
 study.append(titleBar(title,k,zoom),view(),line,description);
 return study;
}
function captured(key,id){
 const title=sets[key];
 const block=document.createElement('div');block.className='study';
 const display=()=>{
  const img=new Image();img.src=shots[key][id][+night];img.alt=current().title+' · '+title;img.className='fullshot';
  return img;
 };
 const zoom=()=>modal(title+' · '+(steps[id]||current().title),[display()]);
 const box=frame('',true);box.append(display());
 block.append(titleBar(title,'',zoom),box);
 return block;
}
function showStudies(){
 const {id,pick,reason}=current();
 const grid=$('#grid');grid.replaceChildren();grid.scrollLeft=0;scaler.disconnect();
 const count=mode==='device'?Object.keys(sets).filter(k=>shots[k]?.[id]).length:mode.length;
 grid.classList.toggle('single',count===1);
 $('#extras').replaceChildren();
 if(mode==='device'){
  if(id==='membership'){
   const tabs=document.createElement('div');tabs.className='tabs';
   for(const [state,label] of Object.entries(steps)){
    if(shots.phone?.[state]||shots.small?.[state])tabs.append(button(label,step===state?'on':'',()=>{step=state;showStudies()},step===state));
   }
   $('#extras').append(tabs);
  }
  const state=id==='membership'?step:id;
  for(const k in sets)if(shots[k]?.[state])grid.append(captured(k,state));
  const tip=document.createElement('div');tip.className='shot-note';
  tip.textContent='Android 16 模拟器 · 常规约 411 dp / 100% 字号 · 窄屏 320 dp / 130% 字号。'+
   (shots.before?.[state]?'上一版为本轮开始前的截图。':'此状态仅收录本轮实测。');
  $('#extras').append(tip);
 } else for(const k of mode)grid.append(proposal(k));
 grid.style.setProperty('--amount',grid.children.length);
 $('#decision').innerHTML='<strong>建议从 '+pick+' 开始</strong><span>'+reason+'</span>';
 if(mode==='device'&&id==='membership'){
  $('#decision').innerHTML='<strong>当前实现</strong><span>沿用 B 的分档选择，显示每月积分的变化。计价区采用 A 的周期总额并标明年省金额。确认只在当前会话中生效，没有支付请求。</span>';
 }
}
function draw(){
 const {id,title,group}=current();
 if(mode==='device'&&!shots.phone?.[id]&&!shots.small?.[id])mode='ABC';
 addPageLinks();
 document.title=title+' · ToWork 设计评审';
 $('#scene-title').textContent=title;
 $('#group').textContent=group;
 $('#page').textContent=num(selected)+' / '+pages.length;
 $('#notes').value=data.notes[id]||'';
 $('#modes').replaceChildren();
 for(const [m,label] of [['ABC','三稿并排'],['device','Android 实测'],['A','A · 结构'],['B','B · 控件'],['C','C · 内容']]){
  if(m==='device'&&!shots.phone?.[id]&&!shots.small?.[id])continue;
  $('#modes').append(button(label,mode===m?'on':'',()=>setMode(m),mode===m));
 }
 document.body.classList.toggle('night',night);
 $('#theme').innerHTML=night?icons.sun+'<span class="optional">浅色</span>':icons.moon+'<span class="optional">深色</span>';
 $('#theme').setAttribute('aria-label',night?'切换到浅色':'切换到深色');
 showStudies();
 try{history.replaceState(null,'','#'+id+'/'+mode+'/'+(night?'dark':'light'))}catch{}
}
function preferences(){
 const list=pages.filter(({id})=>data.picks[id]||data.notes[id]);
 const msg = document.createElement('p');msg.textContent=list.length?'点击场景返回设计稿。':'还没有记录。可以在每张方案下方选稿或写下评审笔记。';
 modal('偏好与笔记',[msg,...list.map(({id,title})=>{
  const k=data.picks[id];
  return button(title+'　'+(k?k+' · '+variants[k][id].title:'未选稿')+(data.notes[id]?'\n'+esc(data.notes[id]):''),'savedrow',()=>{
   $('#modal').close();mode='ABC';go(idx(id));
  });
 })]);
}
function exportNotes(){
 const rows=['# ToWork 移动端设计偏好',''];
 for(const {id,title} of pages){
  const k=data.picks[id];
  if(!k&&!data.notes[id])continue;
  rows.push('## '+title+'  `'+id+'`','');
  if(k)rows.push('选择 '+k+' · '+variants[k][id].title,'',variants[k][id].reason,'');
  if(data.notes[id])rows.push(data.notes[id],'');
 }
 if(rows.length===2)return preferences();
 const link=document.createElement('a');
 link.href=URL.createObjectURL(new Blob([rows.join('\n')],{type:'text/markdown;charset=utf-8'}));
 link.download='ToWork-设计偏好.md';document.body.append(link);link.click();link.remove();setTimeout(()=>URL.revokeObjectURL(link.href),5000);
}
$('#search').oninput=addPageLinks;
$('#brand').innerHTML=brand+'ToWork';$('#brand').onclick=()=>go(idx('home'));
$('.lookup span').innerHTML=icons.search;
$('#export span').innerHTML=icons.download;$('#export').onclick=exportNotes;
$('#saved').onclick=preferences;
$('#exit').innerHTML=icons.x;$('#exit').onclick=()=>$('#modal').close();
$('#modal').onclick=e=>{if(e.target===$('#modal'))$('#modal').close()};
$('#theme').onclick=()=>{night=!night;draw()};
$('#back').innerHTML=icons['arrow-left'];$('#back').onclick=()=>go(selected-1);
$('#forward').innerHTML=icons['arrow-right'];$('#forward').onclick=()=>go(selected+1);
$('#notes').oninput=e=>{data.notes[current().id]=e.target.value;save()};
pages.forEach(({title},i)=>$('#picker').add(new Option(num(i)+'　'+title,i)));
$('#picker').onchange=e=>go(Number(e.target.value));
window.addEventListener('keydown',e=>{
 if($('#modal').open||e.metaKey||e.ctrlKey||e.altKey||['SELECT','TEXTAREA','INPUT'].includes(e.target.tagName))return;
 if(e.key==='ArrowLeft')go(selected-1);
 if(e.key==='ArrowRight')go(selected+1);
 if(['a','b','c'].includes(e.key))setMode(e.key.toUpperCase());
 if(e.key==='0')setMode('ABC');
});
const [initial,start,theme]=location.hash.slice(1).split('/');
if(idx(initial)>=0)selected=idx(initial);
if(['A','B','C','ABC','device'].includes(start))mode=start;
night=theme==='dark';
go(selected);save();
