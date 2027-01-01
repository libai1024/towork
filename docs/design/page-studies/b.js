register('B', (add, icon, mark) => {
  // B · 原位操作。浮在纸面上的控件可以触发动作，正文和数据共用纸面。
  const d = (cls, body = '') => `<div class="${cls}">${body}</div>`;
  const t = (cls, body) => `<span class="${cls}">${body}</span>`;
  const row = (...items) => d('brw', items.join(''));
  const fill = body => d('bfill', body);
  const meta = body => d('bmeta', body);
  const bold = body => t('bbold', body);
  const accent = body => t('baccent', body);
  const group = (label, side = '') => d('bgroup brw', fill(label) + side);
  const turn = icon('chevron-right', 16), down = icon('chevron-down', 14), more = icon('ellipsis', 19);
  const kimi = '<img class="bkimi" src="asset:kimi" alt="Kimi">';
  const circle = (i, type = '', size = 20) => d(`bcircle ${type}`, icon(i, size));
  const button = (text, type = '') => d(`bbtn ${type}`, text);
  const history = '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.75"><path d="M3 4v6h6 M3 10a9 9 0 1 1 1.7 7.2 M12 7v5l3 2"/></svg>';
  const tools = (...ids) => d('btools', ids.map(i => t('bicon',i==='history'?history:icon(i,19))).join(''));
  const nav = (label, ...ids) => d('bnav brw', tools('arrow-left') + fill(label) + (ids.length ? tools(...ids) : ''));
  const scene = (...parts) => d('bdoc', parts.join(''));
  const tabs = (labels, n = 0) => d('btabs', labels.map((v,i) => t(i === n ? 'bsel' : '',v)).join(''));
  const toggle = (on = false) => d(on ? 'bswitch bon' : 'bswitch');
  const bar = value => d('bbar', `<i style="width:${value}%"></i>`);
  const dock = (label, action = '', buttons = '') => d('bdock brw',
    d('bsearch brw bfill', icon('search', 18) + fill(label) + buttons) + (action ? circle(action, 'binvert', 23) : ''));
  const check = done => d(`bcheck ${done ? 'bdone' : ''}`, done ? icon('check',14) : '');
  const cell = (i, label, right = '', arrow = true) => d('bcell brw',
    (i ? icon(i,18) : '') + fill(label) + (right ? t('bvalue',right) : '') + (arrow ? turn : ''));
  const modal = (under, title, body, save = '', extra = '') => d('blayers', under + d('bdim') +
    d(`bsheet ${extra}`, d('bgrab') + d('bsheetbar brw', circle(extra === 'bpickermodel'?'chevron-left':'x','bface',18) + fill(title) +
      (save || d('bspacer'))) + body));
  const chatHead = (existing = false) => d('bnav brw', tools('menu') + fill('') +
    tools('search','list-checks','square-pen',...(existing ? ['ellipsis'] : [])));
  const user = text => d('bbubble',text);
  const answer = text => d('breply',text);

  const chatTools = (shown = false) => row(circle('plus','bsoft'),button(kimi + 'Kimi K2.8 '+down,'bsoft bchip'),fill(''),
    circle(shown?'arrow-up':'audio-lines',shown?'bsend':'binvert'));
  const textBar = d('bcompose',d('btyping',t('bmuted','尽管问…')) + chatTools());
  const greeting = d('bgreeting', mark(37) + d('btitle','想先做哪件事？'));
  const home = scene(chatHead(),greeting,textBar);
  add('home','给第一句话一整行','把手写标记放在问候上方。输入区上排留给文字，下排分列附件、模型与语音，输入后声波键原位变成发送。',home);

  const badge = t('bbadge',icon('music-2',13)+'Note');
  const sidebar = d('bside',
    row(fill(t('bwordmark','ToWork')),icon('search',19),icon('moon',18)) +
    d('bmodel brw',kimi + fill('Kimi K2.8') + down) +
    d('bapps',[['list-checks','待办'],['calendar-days','日程'],['file-text','报告'],['table-2','核心数据'],['brain','记忆库'],['settings-2','设置']]
      .map(([i,title])=>row(icon(i,18),title)).join('')) +
    group('分类 '+down,icon('arrow-down-up',15)+icon('folder-plus',17)) +
    row(icon('book-open',17),fill('春季特刊'),turn) + d('bhistory',row(icon('house',17),'生活')) +
    group('历史会话') + d('bcurrent','周五去印厂要带什么？') +
    d('bhistory','下周校样交付时间') + d('bhistory','纸张开本和印数') +
    d('bfoot brw',d('bavatar','本') + fill(badge) + button(icon('plus',15)+'新对话','binvert')));
  add('sidebar','六个入口沿一列展开','侧栏推开对话，露出右侧返回区域。图标与名称同排，当前会话衬一层灰底，新对话固定在右下方。',d('blayers',d('bpush',home) + sidebar));
  // 清单与日历使用相同的完成圆圈。表单选择和记忆审核另用方框。
  const todo = (text, when = '', state = '', note = '') => d('btodo brw',check(state === 'done') +
    fill(d(state === 'done' ? 'bstrike' : '',text) + (note ? meta(note) : '')) +
    t('btime '+(state === 'late' ? 'baccent' : ''),when));
  const filters = (counts, selected = 0) => d('bfilters', ['全部','今天','本周','逾期','无截止','已完成']
    .map((name,i) => d(i === selected ? 'bselected' : '', name + t(i === 3 ? 'baccent' : '', counts[i]))).join(''));
  const taskDock = dock('搜索待办','plus',icon('mic',18));
  const review = d('breview brw',icon('calendar-check',19) + fill(bold('12 月回顾') + meta('上月完成 24 项')) + button('查看月报','bface') + icon('x',15));
  const todos = scene(nav('待办','columns-3','ellipsis'),filters([5,2,4,1,1,8]), review,
    cell('calendar-sync','每月固定事项','4 项'),
    group('春季特刊　3',down),
    todo('寄出封面纸样','昨天 18:00','late'),todo('核对打样清单','今天 14:00'),todo('看印厂第二版校样','明天 10:00'),
    group('生活　2',down),todo('去邮局取包裹','今天 16:00'),todo('给阳台换盆'),taskDock);
  add('todos','时间靠右，状态靠左','把月报和固定事项压成两条窄行。任务左端勾选，右端扫读截止时间，长按整行进入批量操作。',todos);
  add('category','先选分类，再看时间','子分类改成标题下的路径选择器，范围总数注明含未来事项，分清当前列表与全部未完成数。',scene(
    nav('春季特刊','columns-3','ellipsis'),
    d('bpath brw',icon('book-open',18) + fill('整个分类 '+down) + meta('含未来待办 6 项') + icon('folder-plus',19)),
    filters([3,1,3,1,0,2]),group('待处理　3'),
    todo('寄出封面纸样','昨天 18:00','late','印制'),todo('核对打样清单','今天 14:00','','编辑'),
    todo('看印厂第二版校样','明天 10:00','','印制'),group('已完成　2',down),
    todo('标注跨页插图','周二','done'),todo('校对扉页','周一','done'),taskDock));
  const wave = d('bwave',[3,5,8,12,7,16,29,40,24,14,19,9,5,8,6,17,26,20,34,48,38,29,13,8,12,9,17,31,39,26,17,9,6,12,25,19,28,17,8,12,6,5,3]
    .map(n => `<i style="height:${n}px"></i>`).join(''));
  add('quick-capture','在清单上方听写','录音时让波形和转写占据同一张底页。可先编辑草稿，也可停止并保存，提交后仍能核对日期或撤销。',modal(todos,'离线快记',
    d('bmic',icon('mic',44))+d('bcenter',meta('仅保存在本机，不使用模型额度')) +
    d('btrans','明天下午三点，<br>带着封面纸样去印厂。'+t('bcaret','')) +
    wave + d('blistening',accent('录音中') + '　00:06') +
    d('brecbar brw',button('取消') + button('改为草稿','bsoft') + button(icon('square',14)+'完成并记下','binvert bfill'))));

  const event = (when, i, action, text, source = '') => d('bevent',t('beventtime',when) +
    d('bpin',icon(i,15)) + d('bcontent',row(meta(action), fill(''),source ? t('bsource',source + icon('arrow-up-right',13)) : '') + text));
  add('activity','把每条变动钉在时间上','让时刻沿左边线对齐，图标区分新建、改期和完成。有原话才显示跳转入口，右侧空间交给事件名称。',scene(
    nav('活动时间轴','download'),d('bperiod brw',fill(t('bdisplay','1 月 11–17 日')) + tabs(['日','周','月'],1)),
    d('brw bbetween',icon('chevron-left',18)+meta('新建 2　完成 2　改期 1')+icon('chevron-right',18)),
    row(button('全部分类 '+down,'bsoft'),button('全部活动 '+down,'bsoft')),group('1 月 14 日　周四'),
    event('09:30','check','完成 · 编辑','确认跨页插图'),event('09:10','calendar-clock','改期 · 印制','看校样改到周五 10:00','看原话'),
    event('08:55','plus','新建 · 生活','去邮局取包裹','看会话'),group('1 月 13 日　周三'),
    event('17:40','plus','新建 · 印制','寄出封面纸样'),event('15:00','check','完成 · 编辑','补齐插图署名'),dock('搜索标题、备注或原话')));
  const months = d('bmonths',['1/25','2/25','3/25','4/25','5/25','6/25'].map((m,i)=>d(i ? '' : 'bpicked',
    m + d('bdot') + t('',i ? '待到期' : '下次'))).join(''));
  add('routines','沿一条线看未来六期','收起时只显示名称与下一次日期，点开查看六期进度。跳过只影响本期，暂停和编辑另列，避免误触。',scene(
    nav('每月固定事项','plus'),group('工作　2'),
    d('broutine',row(fill(bold('整理印刷对账单')),icon('chevron-up',18)) +
      d('bbigdate','1 月 25 日'+ t('bmeta','周一 · 下次'))+meta('每月 25 日　·　逐期补记　·　提前 14 天显示') +
      months + d('brw bopts',button('跳过本期','bsoft')+fill('')+button('暂停')+button('编辑'))),
    cell('repeat-2','归档最终稿','1 月 31 日'),group('生活　2'),cell('repeat-2','交房租','2 月 1 日'),cell('pause','整理旧照片','已暂停'),
    d('bfoot',meta('日期按各项设置的时区显示'))));
  const branch = (i, name, stats, child = false) => d('bbranch brw' + (child?' bsub':''),icon(i,19)+fill(name)+meta(stats)+icon('grip-vertical',18));
  add('categories','拖动时看得见归属','排序时为子项画出缩进和连线，拖动中的整行抬起，落点显示横线。点完成后手柄换回操作菜单。',scene(
    d('bnav brw',tools('arrow-left')+fill('分类排序')+button('完成','binvert')),group('分类名称','未完成 · 完成率'),
    branch('book-open','春季特刊 '+down,'6 项　25%'),branch('pen-line','编辑','2 项　50%',true),
    d('bguide',branch('printer','印制','4 项　0%',true)),d('bdrop'),
    branch('house','生活 '+down,'5 项　50%'),branch('leaf','园艺','2 项　33%',true),branch('box','收纳','3 项　57%',true),
    branch('headphones','学习','2 项　80%'),d('bfoot',meta('按住右侧手柄，拖动调整顺序'))));

  const days = [...'一二三四五六日'].map(x=>d('bweekday',x)).join('') + '<div></div>'.repeat(4) +
    Array.from({length:31}, (_,i) => d(i === 13 ? 'btoday' : '',t('bdate',i+1) +
      d('bdots',d('bdot').repeat(({2:1,5:2,11:2,12:1,13:1,14:3,15:1,21:1,25:2,29:1,31:1})[i+1] || 0)))).join('');
  add('schedule','让选中的日期带出议程','用墨色圆片标记选中日期，日号下的小点显示忙闲。点日期更新下方议程，右下加号带入当天。',scene(
    nav('日程','list-filter','calendar-days'),d('bmonth brw',fill(t('bdisplay','2027 年 1 月'))+tabs(['月','周'])+icon('chevron-left',18)+turn),
    d('bcalendar',days),d('bagenda brw',fill('1 月 14 日　周四')+meta('3 项')),
    todo('核对打样清单','14:00','','春季特刊'),todo('去邮局取包裹','16:00','','生活'),todo('确认跨页插图','09:30','done'),
    dock('搜索日程','plus')));

  const strip = (labels,selected = 0) => d('bstrip',labels.map((v,i)=>d(i === selected?'bon':'',v)).join(''));
  const table = (i,name,n,fields,time) => d('btable brw',d('bbook',icon(i,19))+
    fill(bold(name) + meta(`${fields} 个字段　·　${time}`))+t('bnumeric',n+' 行')+turn);
  add('data','像翻目录一样找表','把双页图标写明为模板，表名和行数排在同一行。点表名打开，长按管理，类型栏末尾可新建分类。',scene(
    d('bnav brw',tools('arrow-left')+fill('核心数据')+button(icon('copy',16)+'模板','bface')),
    row(fill(strip(['全部 5','项目 3','生活 2'])),icon('folder-plus',19)),group('最近更新','记录数'),
    table('receipt','春季特刊预算',4,5,'刚刚'),table('book-open','文章进度',16,6,'昨天'),
    table('library','家庭藏书',128,4,'周一'),table('printer','打样清单',9,4,'1 月 5 日'),
    table('leaf','阳台种植记录',12,5,'1 月 3 日'),dock('搜索数据表','plus')));
  const ledger = (title, total, kind, state, time) => d('bledger',row(fill(bold(title)),t('bamount','¥'+total)) +
    row(fill(meta(kind+'　·　'+state)),meta(time)));
  add('data-detail','按金额读一张预算表','把重复的字段名收成一行表头，金额按小数点对齐。切换来源、筛选和排序后，记录数紧跟结果。',scene(
    nav('春季特刊预算','ellipsis','camera','plus'),
    d('bbarrow brw',button('全部来源 '+down,'bsoft')+fill('')+icon('list-filter',17)+'筛选'+icon('arrow-down-up',17)+'排序'),
    group('项目　·　4 行','金额（元）'),
    ledger('封面纸张','1,280.00','印制','待付款','刚刚'),ledger('样书快递','68.00','寄送','已付','昨天'),
    ledger('内页打样','420.00','印制','已付','1 月 11 日'),ledger('插图授权','2,100.00','版权','已付','1 月 8 日'),
    dock('搜索行')));
  const amountEntry = d('beditprice',row(fill(meta('金额（元）')),accent(icon('pencil',16))) +
    d('bprice','¥ 1,280.00'+t('bcaret','')));
  add('data-row','在原字段上调整金额','点中金额后直接展开数字编辑区，其他字段保留上下文。保存前能核对名称与状态，历史记录仍在右上。',scene(
    nav('封面纸张','history'),group('春季特刊预算','更新于刚刚'),cell('type','名称 *','封面纸张'),
    amountEntry,cell('tag','类别','印制'),cell('circle-dashed','状态','待付款'),cell('calendar-days','日期','1 月 14 日'),
    d('bfoot brw',button('取消','bsoft')+button('保存金额','binvert bfill'))));

  const report = (type,period,rate,summary,state) => d('breport',row(meta(type),fill(''),meta(state))+
    row(fill(t('bdisplay',period)),t('bnumeric',rate+'%')) + bar(rate) + meta(summary));
  add('reports','沿完成率浏览往期报告','周期旁标出到期完成率，用细线对照每期比例。报告状态和总结状态分开，点整行打开，右上加号选周期。',scene(
    nav('报告','plus'),group('到期完成率','按设备时区统计'),
    report('本周 · 进行中','1 月 11 日至 17 日',75,'到期完成 6/8　·　新增 9　完成 7　结转 2','待总结'),
    report('周报 · 已定稿','1 月 4 日至 10 日',90,'到期完成 9/10　·　新增 12　完成 11　结转 1','已总结'),
    report('月报 · 已定稿','2026 年 12 月',80,'到期完成 20/25　·　新增 31　完成 24　结转 5','已总结'),
    report('周报 · 已定稿','12 月 21 日至 27 日',60,'到期完成 3/5　·　新增 8　完成 6　结转 2','待总结')));
  const stat = (number,label) => d('',d('bdisplay',number)+meta(label));
  const distribution = (title,n,m) => d('bdist brw',t('bcategory',title)+fill(bar(n*100/9))+t('bcompare',`${n}　 /　 ${m}`));
  add('report-detail','用一条分段线解释分母','八段细线对应八项到期任务，结转事项紧随统计。点开口径查算法，生成总结和本地导出分开。',scene(
    nav('周报','ellipsis'),d('bperiod brw',fill(t('bdisplay','1 月 11 日至 17 日'))+meta('进行中')),
    meta('2027 年　·　Asia/Shanghai'),d('bratebox',row(fill('到期完成率'),meta('统计口径 '+down))+
      row(t('bgigantic','75%'),t('bmeta','到期 8 项，完成 6 项'))+d('bmarks','<i></i>'.repeat(8))),
    d('bstats',stat('9','新增')+stat('7','完成')+stat('2','结转')+stat('3','未完成')),
    group('分类分布','新增 / 完成'),distribution('春季特刊',6,5),distribution('生活',3,2),
    group('结转待办　2',down), ...['寄出封面纸样','整理印刷发票'].map(item=>d('brw bcarry',fill(item)+button('顺延','bsoft')+button('放弃'))),
    d('bfoot brw',button(icon('file-down',17)+'导出','bsoft')+button(icon('sparkles',17)+'生成总结','binvert bfill'))));

  const inboxRow = d('binbox brw',icon('inbox',20)+fill('收件箱')+accent('2 条待确认')+turn);
  const memory = (title, source) => d('bmemory brw',fill(d('bnote',title)+meta(source))+turn);
  add('memory','把待确认移出类型列表','收件箱独占一行，待确认数量始终可见。已保存内容按类型排成短札，点正文查看来源或修订。',scene(
    nav('记忆库','brain','ellipsis'),inboxRow,strip(['全部 4','事实 2','偏好 1','事件 1','画像 0']),
    group('事实　2',down), d('bset',memory('春季特刊的开本是 170 × 240 毫米。','手动添加　·　今天')+
    memory('印厂周五上午可以看纸样。','来自对话　·　昨天')),group('偏好　1',down),
    d('bset',memory('校对清单按页码排，先列错字，再列版式。','手动添加　·　周二')),group('事件　1',down),
    d('bset',memory('1 月 8 日已收到第一版样书。','来自对话　·　1 月 8 日')), dock('搜索记忆','plus')));

  const profile = d('bidentity brw',d('bavatar','本') + fill(bold('本地用户') + meta('个人资料')) + badge + turn);

  const pack = (...lines) => d('bset',lines.join(''));
  const settings = scene(nav('设置'),profile,group('AI 助手'),
    pack(cell('sparkles','模型与额度','Kimi Code'),cell('sliders-horizontal','助手偏好','3 个常用词')),
    group('隐私与权限'),pack(cell('pen-line','AI 写入权限','智能确认'),cell('shield-off','免记忆模式',toggle(),false)),
    group('输入与唤醒'),pack(cell('zap','快捷唤醒','未设为默认'),cell('audio-lines','语音识别检测'),cell('mic','默认输入方式','语音')),dock('搜索设置'));
  add('settings','用控件说明点按结果','单独呈现个人资料和会员入口。开关直接变更状态，前往下一层的行才显示箭头，底部搜索固定。',settings);
  const swatch = (variant,name,art) => d('bswatch '+variant,d('bsample',art)+name);
  add('settings-appearance','从一段真实大小的对话选字号','让皮肤缩略图只展示材质，用一段对话预览实际字号。切换主题时同步更新气泡、正文和输入控件。',scene(
    nav('外观'),cell('languages','语言','简体中文'),group('主题'),
    d('bthemes',['浅色','深色','跟随系统'].map((v,i)=>d('btheme'+i,d('bmini','<i></i>')+v)).join('')),
    group('字号'),tabs(['小','标准','大'],1),d('bpreview',user('明天几点去印厂？')+
      answer('上午十点。记得带上封面纸样。')+row(circle('plus','bsoft'),fill(t('bmuted','尽管问…')),circle('audio-lines','binvert'))),group('皮肤'),
    d('bskins',swatch('bpicked','暖白底色',mark(27)+circle('check','binvert',12))+
      swatch('bwinter','冬日暖绒','<img src="asset:winter" alt="">'+mark(27))+swatch('bsurf','夏日浪花',mark(27)))));
  const field = (label,value,side = '') => d('bfield',meta(label)+row(fill(value),side));
  const save = circle('check','binvert');
  add('settings-profile','先看称呼，再保存','输入昵称时首字头像和问候即时预览，只有右上勾选才保存到本机，关闭仍保留放弃编辑确认。',modal(settings,'个人资料',
    d('bnick brw',d('bavatar','小') + fill(d('bdisplay','早上好，小编')+meta('首页问候预览'))) +
    field('昵称','小编'+t('bcaret',''),icon('circle-x',16)),save));

  const quota = (name, n) => d('bquota',row(fill(name),meta(`剩余 ${n}%`))+bar(n));
  const accounts = scene(nav('模型与额度','plus'),group('按优先级排列','2 个账户'),
    d('baccount',row(kimi,fill(bold('Kimi Code')),accent(icon('check',15)+' 当前'),icon('refresh-cw',17),more)+
      d('bmodelid','Kimi K2.8')+quota('5 小时额度',72)+quota('每周额度',48)),
    d('baccount',row(icon('plug',23),fill(bold('编辑室')),more)+d('bmodelid','editor-chat')+meta('自定义 API　·　前往服务商控制台查询')),
    cell('arrow-left-right','额度用尽时自动换用',toggle(),false),meta('遇到额度用尽、限流或密钥失效时，按优先级切换到可用账户。'));
  add('settings-models','把额度读成剩余量','用两条实线分别表示短期与每周剩余额度。勾号只指当前账户，点更多可选用、调序或删除。',accounts);
  add('settings-model-editor','把测试连接和保存分清','服务商决定区域与可选模型。测试结果紧跟输入区，明确提示尚未保存，取回模型清单另设文字按钮。',modal(accounts,'添加模型账户',
    pack(cell('','服务商',kimi+' Kimi Code'),cell('','服务区域','中国'))+
    field('API Key','••••••••••••',button('测试连接','bsoft'))+cell('','模型','Kimi K2.8')+
    d('btest brw',icon('list-restart',16)+'获取模型列表')+
    d('bresult brw',icon('circle-check',18)+'连接成功 · 216 ms，尚未保存'),save));
  add('settings-model-edit','让敏感字段保持收起','凭据行只展示保存状态和更换入口。更改服务商、地区或接口地址后提示重填，模型图标仍可单独修改。',modal(accounts,'编辑模型账户',
    cell('','服务商','自定义 API')+field('供应商名称','编辑室')+field('接口地址','https://api.example.org/v1')+
    cell('key-round','密钥已保存','更换')+field('模型 ID',row(icon('plug',17),down,'editor-chat'+t('bcaret','')),icon('list-restart',19))+
    d('brecbar brw',button('测试连接','bsoft')+button('获取模型列表','bsoft bfill')),save));
  const instruction = '回复先说结论。涉及校样修改时，请按页码列出原文和改法。';
  const term = title => button(title+icon('x',13),'bsoft');
  add('settings-assistant','把常用词变成可移除的词条','长期说明独占写作区，字数跟随标题。词库逐个添加或移除，每轮会发给模型的内容单独列出。',scene(
    d('bnav brw',tools('arrow-left')+fill('助手偏好')+button('保存','binvert')),
    group('长期说明',instruction.length+' / 2000'),d('btextarea',instruction+t('bcaret','')),
    group('常用词','3 / 200'),d('baddterm brw',fill(t('bmuted','人名、项目名或产品名'))+circle('plus','bsoft')),
    d('bterms brw',term('校样')+term('骑马订')+term('锁线胶装')),
    d('bdisclosure',row(icon('send',17),bold('每轮发送给模型'))+d('bnote','时间、称呼、长期说明和常用词。')+
      meta('开启 Agent 后，还会发送分类及最多 12 条进行中待办的标题与截止时间。'))));
  add('settings-quick-assist','先试用，再决定怎样唤醒','将试用入口写成明确动词，系统设置和桌面快捷方式保留跳转箭头，手动配置说明按入口展开。',scene(
    nav('快捷唤醒'),d('btry',mark(29)+t('bdisplay','试试快问')+circle('play','binvert',17)),
    group('默认助手'),cell('sparkles','设为默认助手','未设置'),meta('设好后可用系统助手手势唤醒。电源键操作由系统保留。'),
    group('桌面快捷方式'),pack(cell('square-plus','添加「快问」'),cell('mic','添加「语音快问」')),
    group('其他入口'),cell('layout-grid','控制中心',icon('chevron-up',16),false),d('binset',meta('编辑快捷开关，添加「快问」。')),
    cell('type','选中文字或分享',down,false),cell('zap','华为智控键双触',down,false)));


  // 已有方案和当前预选分开，节省金额由同一组月价与年价换算。
  const monthPrice = 38, yearPrice = 380;
  const price = year => d('boption'+(year?' bon':''),
    row(d('bradio'),fill(''),year ? t('bdiscount',`省 ¥${monthPrice*12-yearPrice}`) : '') +
    d('bfigure','¥' + (year ? (yearPrice/12).toFixed(2) : monthPrice) + t('',' / 月')) +
    t('',year?`按年付 ¥${yearPrice}`:`按月付 ¥${monthPrice}`));
  const plan = d('bplan',row(fill(t('bdisplay','Sonata')),t('bpro','Pro')) +
    meta('当前方案为 Note') +
    d('bbenefits',row(icon('check',17),'每月可用 3,000 点积分')+row(icon('check',17),'比 Note 每月多 2,900 点')+
      row(icon('check',17),'年付相当于 10 个月的月费')) +
    d('bpricepair',price(false)+price(true)));
  add('membership','先选档位，再对照月均价','左右滑动或点分段切换方案，以月均价比较两种周期，次行列出周期总价。底部可保留当前 Note。',d('bplans',
    tools('x')+d('btitle','选择会员方案')+tabs(['Note','Prelude','Sonata','Symphony'],2)+plan+
    d('bfoot',button('切换为 Sonata　·　¥380 / 年','binvert bapply')+button('保留当前 Note','bface bapply'))));
  const prior = (v,day,summary) => d('brelease brw',fill(bold(v)+meta(summary))+meta(day)+down);
  add('settings-update','把更新日志排成版本年表','版本号旁直接显示检查结果。展开当前版本的改动，旧版按时间倒序保留一行摘要，刷新只更新状态。',scene(
    nav('检查更新','refresh-cw'),d('bversion brw',d('blogo',mark(26))+fill(bold('ToWork')+meta('1.3.2（28）'))+t('bstatus',icon('check',16)+' 已是最新版')),
    group('当前版本','2026 年 12 月 28 日'),d('bdisplay','单行输入栏和更轻的首页'),
    d('bchanges',answer('手机上，输入、语音和发送放在同一行。点加号添加附件，长按可切换模型。')+
      answer('长文会自动展开，最多显示四行。录音中断时，已识别的文字会保留在草稿里。')),
    group('版本历史'),prior('1.3.0','12 月 27 日','自定义供应商名称和模型图标'),prior('1.2.1 P3','11 月 20 日','打开今日待办总览'),
    prior('1.2.1 P2','11 月 20 日','选好选项后直接显示答案')));

  const ask = user('明早去印厂，帮我把要带的东西记下来。');
  const proposal = (title,category) => d('bproposal brw',icon('square-check',18)+fill(title+meta(category)));
  const approval = d('bapproval',row(fill(bold('待确认 · 新增 2 项')),more)+
    proposal('带上纸样和色卡','明天 09:00　·　印制')+proposal('带上标注过的样书','明天 09:00　·　编辑')+
    row(button('拒绝','bsoft'),button('确认 2 项','binvert bfill')));
  add('conversation','在答复中核对写入内容','正文直接排在纸面上，审批区才浮起。逐项勾选后按钮同步数量，提交成功后原位换成可撤销的回执。',scene(
    chatHead(true),ask,answer('建议把纸样和样书分开带，现场能分别核对颜色和版式。'),
    answer('我拆成了两条待办，都安排在明早九点。确认后再写入。'),approval,textBar));
  const models = ['Kimi K2.8','Kimi K2.8 高速','Kimi K3.1 Pro'];
  const menu = pack(...models.map((name,i)=>cell('',name,i===0?accent(icon('check',18)):'',false)));
  const draft = d('bcompose',d('btyping','整理这次打样记录，按页码列出需要修改的地方。'+t('bcaret',''))+chatTools(true));
  add('composer','切换模型时留住草稿','模型名直接打开底页，服务商和模型分两级。点返回查看其他服务商，勾号标出当前选择，草稿留在原处。',modal(
    scene(chatHead(true),user('样书已经取回来了。'),answer('收到。可以先把标记过的页面整理成校对清单。'),draft),'选择模型',
    d('bprovider brw',kimi + fill('Kimi Code')+meta('当前服务商')) + menu +
    d('bspaced',pack(cell('brain','深度思考',toggle(),false))) + meta('切换模型会保留当前输入和附件。'),circle('x','bface'), 'bpickermodel'));
  const entry = (type,date,note,quote,selected) => d('bentry'+(selected?' bon':''),
    row(icon(selected?'square-check':'square',18),fill(type),meta(date),icon('pencil',16))+
    d('bnote',note)+d('bquote',quote)+row(fill(meta('查看原话 '+icon('arrow-up-right',13))),button('丢弃'),button('确认','bsoft')));
  add('memory-inbox','把建议和原话放在一起','每条建议下方保留可追溯的原话。勾选后底部显示本次处理数量，选择仅限当前可见结果，暂停时禁用确认。',scene(
    nav('待确认记忆','search'),meta('确认后，搜索和对话才能使用这条记忆。'),group('收件箱　2','全选'),
    entry('偏好','今天 09:20','尽量把校对工作安排在上午。','“上午看稿比较专心，尽量帮我放上午。”',true),
    entry('事实','昨天 16:40','印厂每周五接收新一批样稿。','“印厂说每周五统一收稿。”',false),
    d('bfoot brw',fill('已选 1 条'),button('丢弃','bsoft'),button('确认 1 条','binvert'))));
  return `
.vB .bdoc,.vB .bplans,.vB .bside{display:flex;flex-direction:column;min-height:714px;padding:7px 18px 11px;font-size:15px;line-height:1.46;letter-spacing:0;font-variant-numeric:tabular-nums;color:var(--ink);background:var(--paper)}
.vB .bdoc,.vB .bplans,.vB .bsheet,.vB .bside{--bb:color-mix(in srgb,#1b6fc9 72%,var(--ink));--bl:color-mix(in srgb,#4b87cd 15%,var(--face));--bs:0 4px 17px #241c1110,0 1px 3px #241c1106}
.vB .brw{display:flex;gap:10px;align-items:center}.vB .bfill{flex:1;min-width:0}.vB .bbold{font-weight:570}
.vB .bdoc svg,.vB .bside svg,.vB .bsheet svg,.vB .bplans svg{flex:none;vertical-align:middle}
.vB .bmuted,.vB .bmeta,.vB .bvalue,.vB .bgroup,.vB .btime{color:var(--muted);font-weight:400}
.vB .bmeta,.vB .bgroup,.vB .btime,.vB .bcompare{font-size:13px;line-height:19px}.vB .bvalue{font-size:14px;display:flex;align-items:center;gap:6px}
.vB .baccent{color:var(--clay)}.vB .btitle,.vB .bdisplay,.vB .bwordmark{font:500 22px/1.35 var(--serif);letter-spacing:-.4px}
.vB .btitle{font-size:26px}.vB .bcenter{text-align:center}.vB .bgroup{min-height:43px;padding:14px 3px 8px}
.vB .bnav,.vB .bsheetbar{position:relative;height:52px;justify-content:space-between;font-size:16px;font-weight:600;margin:0 -3px 9px}
.vB .bnav>.bfill,.vB .bsheetbar>.bfill{position:absolute;left:50%;transform:translateX(-50%);white-space:nowrap;min-width:max-content;flex:none}
.vB .bicon,.vB .bcircle,.vB .bavatar,.vB .bbtn,.vB .btools,.vB .bbadge,.vB .blogo{display:inline-flex;align-items:center;justify-content:center;gap:6px;flex:none;border-radius:99px;white-space:nowrap}
.vB .btools{gap:0;width:max-content;box-shadow:var(--bs);background:var(--face)}.vB .bicon,.vB .bcircle,.vB .bavatar{width:38px;height:38px}
.vB .bbtn{padding:0 15px;height:38px;font-size:14px;font-weight:500}.vB .bbtn.bfill{flex:1}.vB .bsoft{background:var(--soft)}
.vB .bface{background:var(--face);box-shadow:var(--bs)}.vB .binvert{background:var(--ink);color:var(--reverse)}
.vB .bcell{min-height:50px;gap:9px}.vB .bcell>svg{color:var(--muted)}.vB .bcell+.bcell,.vB .bmemory+.bmemory{border-top:1px solid var(--line)}
.vB .bset{border-radius:19px;background:var(--soft);padding:0 14px}.vB .bset .bcell{min-height:49px}
.vB .bdock,.vB .bfoot{margin-top:auto;padding-top:12px}.vB .bfoot>.bmeta{text-align:center}.vB .bdock{margin-inline:-3px}
.vB .bsearch{height:46px;padding:0 16px;box-shadow:var(--bs);border-radius:28px;background:var(--face);color:var(--muted);font-size:14px}
.vB .bdock .bcircle{width:46px;height:46px}.vB .bsearch>svg{color:var(--ink)}
.vB .btabs,.vB .bfilters{display:flex;background:var(--soft);border-radius:30px;padding:3px;font-size:14px;align-items:center}
.vB .btabs>span,.vB .bfilters>div{display:flex;flex:1;min-width:0;align-items:center;justify-content:center;border-radius:24px;gap:6px;height:34px}
.vB .bsel,.vB .bselected{background:var(--face);box-shadow:0 1px 5px #30211319;font-weight:600}
.vB .blayers{height:714px;position:relative;overflow:hidden}.vB .bdim{position:absolute;inset:0;background:#17161442}
.vB .bsheet{position:absolute;bottom:3px;left:6px;right:6px;background:var(--paper);border-radius:29px;padding:6px 16px 18px;box-shadow:0 -2px 18px #241c1107}
.vB .bgrab{height:4px;width:40px;border-radius:3px;background:var(--muted);opacity:.35;margin-inline:auto}.vB .bsheetbar{margin-bottom:6px}
.vB .bfoot .bbtn,.vB .brecbar .bbtn{height:43px}.vB .bkimi{display:inline-block;object-fit:contain;width:20px;height:20px;vertical-align:middle}
.vB .bcompose{margin:auto -5px 0;background:var(--face);box-shadow:0 4px 24px #35251212,0 0 0 1px #31271808;border-radius:23px;padding:10px}
.vB .btyping{font:inherit;font-size:16px;line-height:23px;padding:5px 5px 17px}.vB .bcompose>.brw{gap:7px}
.vB .bchip{font-size:13px;gap:5px;padding:0 11px}.vB .bchip img{height:15px;width:15px}
.vB .bgreeting{margin:auto 0 0;display:grid;justify-items:center;gap:13px;padding-bottom:12px}.vB .bgreeting svg{color:var(--clay)}
.vB .bpush{position:absolute;width:360px;left:275px;top:0;border-radius:34px 0 0 34px;overflow:hidden;box-shadow:-3px 0 16px #15130f0c}
.vB .bside{width:100%;padding:13px 102px 11px 19px;background:var(--soft)}.vB .bwordmark{font-weight:600;font-size:24px}
.vB .bmodel{margin:15px 0 8px;background:var(--face);padding:9px 12px;border-radius:20px;font-size:14px}
.vB .bapps>.brw{min-height:39px}.vB .bside .bgroup{padding:15px 0 10px;gap:17px}.vB .bhistory{padding:8px 0}
.vB .bcurrent{margin:0 -9px;padding:9px;border-radius:11px;background:color-mix(in srgb,var(--ink) 7%,transparent)}
.vB .bavatar{font-weight:500;background:var(--face);box-shadow:var(--bs)}.vB .bbadge{font-size:12px;background:var(--soft);padding:4px 9px;gap:4px}

.vB .bplans{padding:12px 16px 8px;overflow:hidden;background:linear-gradient(to bottom,var(--paper) 54%,var(--wash))}
.vB .bplans>.btitle{text-align:center;margin:14px 0 18px;font-size:27px}.vB .bplans>.btabs{align-self:center;padding:3px;font-size:13px}
.vB .bplans>.btabs>span{flex:none;min-width:60px;padding:0 10px}
.vB .bplan,.vB .bplan:before,.vB .bplan:after{background:var(--face);border:1px solid var(--line);border-radius:21px;box-shadow:0 2px 5px #2719100c}
.vB .bplan{margin:19px 6px 12px;position:relative;padding:22px 17px;min-height:373px}
.vB .bplan:before,.vB .bplan:after{content:"";position:absolute;top:-1px;bottom:-1px;width:90px}.vB .bplan:before{right:calc(100% + 9px)}.vB .bplan:after{left:calc(100% + 9px)}
.vB .bplan .bdisplay{font-size:25px;font-weight:560}.vB .bpro,.vB .bdiscount{font-size:12px;line-height:19px;background:var(--bl);color:var(--bb);border-radius:7px;padding:1px 7px}
.vB .bbenefits{padding:16px 0}.vB .bbenefits .brw{min-height:33px;font-size:14px}.vB .bbenefits svg{color:var(--muted)}
.vB .bpricepair{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:7px}.vB .boption{padding:12px;border:1px solid var(--line);border-radius:14px;font-size:13px}
.vB .boption.bon{background:var(--bl);border-color:color-mix(in srgb,var(--bb) 39%,transparent)}.vB .bdiscount{background:color-mix(in srgb,var(--bb) 10%,transparent);padding:1px 5px}
.vB .bradio{width:17px;height:17px;border-radius:50%;background:var(--face);border:1px solid var(--line)}.vB .bon .bradio{border:5px solid var(--bb)}
.vB .boption>.brw{height:21px;gap:0}.vB .bfigure{font-size:20px;font-weight:600;margin:16px 0 1px;letter-spacing:-.4px}.vB .bfigure span{font-size:14px;font-weight:400}
.vB .bplans .bapply{display:flex;height:43px;font-size:15px;margin-top:8px}.vB .bapply.bface{box-shadow:none;border:1px solid var(--line);background:var(--paper)}
.vB .bfilters{border-radius:18px;margin:3px 0 8px}.vB .bfilters>div{height:47px;border-radius:15px;flex-direction:column;gap:1px;font-size:14px;line-height:19px}
.vB .bfilters span{font-size:12px;font-weight:400}.vB .bfilters>div:nth-child(n+5){flex:1.17}
.vB .breview,.vB .bpath,.vB .binbox{padding:11px 13px;margin:8px 0;background:var(--soft);border-radius:17px}
.vB .breview .bbtn{height:32px;font-size:13px;padding:0 12px}.vB .bpath{margin:1px 0 12px}.vB .btodo{min-height:54px;padding:9px 0;gap:11px}
.vB .btodo+.btodo{border-top:1px solid var(--line)}.vB .btodo .bmeta{margin-top:2px}.vB .btodo .bfill{font-size:16px}
.vB .bcheck,.vB .bdot{border:1.4px solid var(--muted);border-radius:50%;width:20px;height:20px;display:grid;place-items:center}
.vB .bcheck.bdone{background:var(--ink);color:var(--reverse);border-color:transparent}.vB .bstrike{text-decoration:line-through;color:var(--muted)}
.vB .bmic{height:78px;position:relative;display:grid;place-items:center}.vB .bmic:before{content:"";width:45px;height:44px;background:var(--clay);opacity:.84;position:absolute;top:4px;border-radius:47% 57% 50% 45%;transform:rotate(-12deg)}.vB .bmic svg{position:relative}
.vB .btrans{font:500 21px/1.58 var(--serif);padding:24px 7px}.vB .bcaret{display:inline-block;height:1.13em;width:1.5px;vertical-align:-.18em;background:var(--bb)}
.vB .bwave{height:51px;display:flex;justify-content:center;gap:3px;align-items:center}.vB .bwave i{background:var(--ink);width:3px;border-radius:3px}
.vB .blistening{margin:8px 0 24px;text-align:center;font-size:14px}.vB .brecbar{gap:7px;margin-top:16px}.vB .brecbar .bbtn{padding:0 12px}
.vB .bperiod{margin:8px 0}.vB .bperiod .btabs{width:125px}.vB .bbetween{justify-content:space-between;margin:6px 0 15px}
.vB .bevent{display:grid;grid-template-columns:44px 26px 1fr;gap:9px;min-height:65px;position:relative;padding-top:5px}
.vB .beventtime{font-size:13px;color:var(--muted);padding-top:3px}.vB .bpin{display:grid;place-items:center;border-radius:50%;background:var(--soft);height:26px;position:relative}
.vB .bevent:has(+.bevent):before{content:"";position:absolute;width:1px;top:17px;height:100%;left:66px;background:var(--line)}
.vB .bsource{color:var(--muted);font-size:12px}.vB .bcontent>.brw{margin:2px 0 4px}.vB .bsource svg{margin-left:3px}
.vB .broutine{border-radius:20px;padding:17px 13px 13px;background:var(--face);border:1px solid var(--line);margin-bottom:10px}
.vB .bbigdate{font:500 26px/1.4 var(--serif);margin:14px 0 3px}.vB .bbigdate span{font-family:system-ui;margin-left:12px}
.vB .bmonths{display:flex;align-items:center;margin:24px -5px;position:relative}.vB .bmonths:before{content:"";position:absolute;top:50%;left:8%;right:8%;height:1px;background:var(--line)}
.vB .bmonths>div{display:grid;justify-items:center;gap:6px;flex:1;position:relative;font-size:12px;color:var(--muted)}.vB .bmonths .bpicked{color:var(--clay);font-weight:600}
.vB .bdot{width:6px;height:6px;background:currentColor;border:none}.vB .bmonths .bdot{outline:3px solid var(--face)}.vB .bmonths .bpicked .bdot{box-shadow:0 0 0 3px var(--wash);outline:none}
.vB .bopts .bbtn{padding:0 12px}.vB .bbranch{min-height:61px;padding:0 4px}.vB .bbranch>svg:last-child{color:var(--muted)}
.vB .bbranch.bsub{margin-left:32px;position:relative}.vB .bsub:before{content:"";border-left:1px solid var(--line);border-bottom:1px solid var(--line);border-bottom-left-radius:8px;position:absolute;left:-19px;bottom:50%;height:46px;width:12px}
.vB .bguide{margin:1px 0 15px 25px;transform:rotate(-1.4deg);background:var(--face);box-shadow:0 6px 20px #25201a19;border-radius:16px;position:relative}
.vB .bguide .bbranch{margin:0;padding:0 9px}.vB .bguide .bsub:before{display:none}.vB .bdrop{height:2px;background:var(--bb);margin:0 5px 4px 30px}
.vB .bdrop:before{content:"";display:block;background:inherit;width:8px;height:8px;border-radius:50%;transform:translate(-3px,-3px)}

.vB .bmonth{margin:6px 0 10px}.vB .bmonth .btabs{width:84px}.vB .bmonth .btabs span{height:30px}
.vB .bcalendar{display:grid;grid-template-columns:repeat(7,minmax(0,1fr));align-items:center;row-gap:3px}
.vB .bcalendar>div{display:grid;justify-items:center;align-content:start;height:39px;font-size:15px}.vB .bcalendar>.bweekday{font-size:13px;color:var(--muted);height:23px}
.vB .bdate{width:32px;height:32px;display:grid;place-items:center;border-radius:50%}.vB .btoday .bdate{background:var(--ink);color:var(--reverse)}
.vB .bdots{display:flex;gap:2px;margin-top:2px;color:var(--clay)}.vB .bdots .bdot{width:4px;height:4px}
.vB .bagenda{margin:18px 0 4px;border-top:1px solid var(--line);padding:15px 0 6px;font-size:17px;font-weight:600}
.vB .bstrip{display:flex;min-height:41px;align-items:center;justify-content:space-between;gap:8px;font-size:14px;color:var(--muted)}
.vB .bstrip>div{padding:9px 1px;border-bottom:2px solid transparent}.vB .bstrip>.bon{color:var(--ink);font-weight:600;border-bottom-color:currentColor}
.vB .btable{border-top:1px solid var(--line);padding:17px 0;gap:11px}.vB .btable>.bfill,.vB .bledger .bbold{font-size:16px}
.vB .btable .bmeta,.vB .bmemory .bmeta,.vB .brelease .bmeta{margin-top:4px}.vB .btable>svg,.vB .bmemory>svg{color:var(--muted)}
.vB .bbook{width:38px;height:43px;border-radius:6px 10px 10px 6px;background:var(--soft);display:grid;place-items:center;border-left:3px solid var(--line)}
.vB .btable:first-of-type .bbook,.vB .bgroup+.btable .bbook{color:var(--clay);background:var(--wash);border-left-color:currentColor}
.vB .bnumeric{font-weight:550;font-size:14px}.vB .bbarrow{gap:8px;font-size:14px;margin:4px 0 9px}.vB .bledger{padding:20px 0;border-top:1px solid var(--line)}
.vB .bledger>.brw+.brw{margin-top:7px}.vB .bamount{font-size:17px;letter-spacing:-.25px;font-weight:500}
.vB .beditprice{background:var(--face);border:1.3px solid var(--bb);padding:16px;border-radius:17px;margin:7px 0 12px}.vB .bprice{font-size:32px;letter-spacing:-.6px;margin-top:15px}
.vB .bbar{height:4px;border-radius:9px;background:var(--line);overflow:hidden}.vB .bbar>i{display:block;background:var(--ink);height:100%;border-radius:9px}
.vB .breport{border-top:1px solid var(--line);padding:15px 0}.vB .breport>.brw+.brw{margin:3px 0 10px}.vB .breport>.bmeta{margin-top:10px}
.vB .breport .bdisplay{font-size:20px}.vB .breport .bnumeric{font-size:18px}.vB .bgroup+.breport i{background:var(--clay)}
.vB .bratebox{margin:21px 0 17px;padding:15px 16px 19px;background:var(--face);border-radius:19px}.vB .bratebox>.brw+.brw{align-items:baseline;margin:8px 0 12px}
.vB .bgigantic{font:500 41px/1.1 var(--serif);letter-spacing:-1px}.vB .bmarks{display:flex;gap:4px}.vB .bmarks i{border-radius:3px;background:var(--ink);flex:1;height:7px}
.vB .bmarks i:nth-child(n+7){background:var(--line)}.vB .bstats{display:grid;grid-template-columns:repeat(4,1fr);text-align:center}
.vB .bstats>div+div{border-left:1px solid var(--line)}.vB .bstats .bdisplay{font-size:25px}
.vB .bdist{padding:9px 3px}.vB .bcategory{width:70px}.vB .bdist i{background:var(--muted)}.vB .bcompare{text-align:right;width:76px}
.vB .bmemory{padding:12px 0}.vB .bnote{font:500 16px/1.55 var(--serif)}.vB .binbox{margin:0 0 8px;min-height:47px}
.vB .bidentity{background:var(--face);padding:15px;border-radius:20px}.vB .bidentity .bavatar{background:var(--soft);box-shadow:none}
.vB .bswitch{width:42px;height:25px;background:color-mix(in srgb,var(--muted) 48%,var(--line));border-radius:16px;padding:2px}
.vB .bswitch:before{content:"";display:block;width:21px;height:21px;border-radius:50%;background:white;box-shadow:0 1px 4px #29252122}
.vB .bswitch.bon{background:var(--bb)}.vB .bswitch.bon:before{margin-left:auto}
.vB .bthemes,.vB .bskins{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px;font-size:13px;text-align:center}
.vB .bmini,.vB .bsample{height:65px;background:#fbfaf7;border-radius:10px;position:relative;overflow:hidden;box-shadow:0 0 0 1px var(--line);margin-bottom:7px}
.vB .bmini:before,.vB .bmini:after{content:"";width:40px;height:3px;border-radius:2px;background:#736d67;position:absolute;top:11px;left:10px}
.vB .bmini:after{top:19px;width:26px}.vB .bmini i{width:10px;height:10px;border-radius:50%;background:#c46243;position:absolute;right:10px;bottom:10px}
.vB .btheme1 .bmini{background:#242321}.vB .btheme1 .bmini:before,.vB .btheme1 .bmini:after{background:#b7b2a9}
.vB .btheme2 .bmini{background:linear-gradient(145deg,#faf9f6 50%,#242321 50%)}.vB .btheme0 .bmini,.vB .bpicked .bsample{outline:2px solid var(--bb);outline-offset:2px}
.vB .btheme0,.vB .bswatch.bpicked{color:var(--bb)}.vB .bpreview{margin-top:13px;border-radius:20px;padding:12px 15px;background:var(--face);display:flex;flex-direction:column}
.vB .bpreview .bcircle{width:30px;height:30px}.vB .bpreview .breply{margin:9px 0 12px;font-size:16px}.vB .bsample{display:grid;place-items:center;height:72px}
.vB .bsample>svg{position:relative;color:#bb5c37}.vB .bsample img{width:100%;height:100%;object-fit:cover;position:absolute}
.vB .bsample .bcircle{position:absolute;bottom:5px;right:5px;width:18px;height:18px;background:var(--bb);color:#fff}
.vB .bsurf .bsample{background:radial-gradient(100px 32px at 60% 105%,#b1dedc 65%,#f5ffff 66% 81%,#d5f3f4 82% 92%,#eefafb 93%)}
.vB .bnick{gap:16px;padding:12px 4px;margin-bottom:9px}.vB .bnick .bavatar{width:49px;height:49px;font-size:21px;background:var(--wash);color:var(--clay);box-shadow:none}
.vB .bfield{background:var(--face);border:1px solid var(--line);border-radius:16px;padding:11px 14px;margin:9px 0}.vB .bfield>.brw{margin-top:4px}
.vB .bfield:has(.bcaret){border-color:var(--bb)}.vB .bfield .bbtn{height:32px;font-size:13px}.vB .bsheet .bfield:last-child{margin-bottom:0}
.vB .baccount{margin-bottom:14px;padding:16px;background:var(--soft);border-radius:18px}.vB .baccount .baccent{color:var(--bb);font-size:13px}
.vB .bmodelid{margin:8px 0 12px;font-size:15px}.vB .bquota{font-size:13px;margin-top:17px}.vB .bquota .bbar{margin-top:7px;background:var(--line)}
.vB .bquota i{background:var(--bb)}.vB .btest{color:var(--bb);font-size:14px;min-height:43px}
.vB .bresult{border-top:1px solid var(--line);padding:14px 0 0;margin-top:10px;font-size:14px}

.vB .btextarea,.vB .baddterm{background:var(--face);border-radius:18px;padding:15px;border:1px solid var(--line)}
.vB .btextarea{font-size:16px;line-height:1.62;min-height:148px;border-color:var(--bb)}.vB .baddterm{padding:7px 8px 7px 14px}
.vB .bterms{padding:11px 0;gap:6px}.vB .bterms .bbtn{height:34px;padding:0 10px;font-size:13px}.vB .bdisclosure{margin-top:22px;padding:17px;background:var(--soft);border-radius:19px}
.vB .bdisclosure .bnote{margin:9px 0 6px}.vB .btry{display:flex;align-items:center;gap:12px;border-radius:20px;background:var(--face);padding:18px 15px;box-shadow:var(--bs)}
.vB .btry .bdisplay{flex:1}.vB .binset{padding:0 0 11px 27px}.vB .blogo{width:44px;height:44px;background:var(--ink);color:var(--reverse);border-radius:13px}
.vB .bversion{margin:10px 0 9px}.vB .bversion .bbold{font-size:18px}.vB .bstatus{font-size:13px;color:var(--muted)}
.vB .brelease{padding:13px 0;border-top:1px solid var(--line)}.vB .brelease>.bmeta{margin:0}
.vB .bbubble{max-width:78%;align-self:flex-end;font-size:15px;padding:10px 14px;background:var(--soft);border-radius:18px;line-height:1.55}
.vB .breply{font:400 17px/1.56 var(--serif);margin:17px 0 0}.vB .bchanges .breply{font-size:16px}
.vB .bapproval{background:var(--face);margin:18px 0;border:1px solid var(--line);border-radius:20px;padding:14px}
.vB .bapproval>.brw:first-child{margin-bottom:6px}.vB .bproposal{padding:10px 0}.vB .bproposal>svg,.vB .bentry.bon>.brw>svg:first-child{color:var(--bb)}
.vB .bproposal+.bproposal{border-top:1px solid var(--line)}.vB .bapproval>.brw:last-child{margin-top:9px}.vB .bproposal .bmeta{margin-top:1px}
.vB .bsend{background:var(--clay);color:var(--reverse)}.vB .bprovider{padding:15px 6px}.vB .bspaced{margin:13px 0}.vB .bpickermodel .baccent{color:var(--bb)}
.vB .bentry{background:var(--face);padding:15px;border-radius:19px;margin-bottom:12px;border:1px solid var(--line)}
.vB .bentry.bon{border-color:color-mix(in srgb,var(--bb) 50%,transparent)}.vB .bentry .bnote{font-size:17px;margin:12px 0 10px}
.vB .bquote{font-size:14px;color:var(--muted);padding:5px 10px;border-left:2px solid var(--line);margin:10px 0 13px}
.vB .bentry>.brw:first-child{font-size:14px}.vB .bentry>.brw:last-child{gap:2px}.vB .bentry .bbtn{height:34px}
.vB .blayers:has(.bpickermodel) .bdoc{min-height:328px}.vB .bcarry{min-height:44px}
`;
});
