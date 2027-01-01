// A — 让人打开页面就能继续手头的事。所有文案和数字均为合成样例。
register('A', (add, icon, mark) => {
  const d = (cls, html = '') => `<div class="${cls}">${html}</div>`;
  const s = (cls, html = '') => `<span class="${cls}">${html}</span>`;
  const i = icon, tiny = t => s('caption', t), muted = t => s('muted', t);
  const row = (content, cls = '') => d('flex ' + cls, content);
  const between = (a, b, cls = '') => row(a + b, 'apart ' + cls);
  const group = (...items) => s('inline', items.join(''));
  const page = (content, cls = '') => d('page ' + cls, content);
  const pad = (content, cls = '') => d('pad ' + cls, content);
  const gap = px => `<div style="height:${px}px"></div>`;
  const rule = d('rule'), chevron = muted(i('chevron-right', 16)), down = i('chevron-down', 14);
  const dot = (color = 'var(--clay)') => `<span class="dot" style="background:${color}"></span>`;
  const brand = n => s('signature', mark(n));
  const kimi = '<img class="kimi" src="asset:kimi" alt="Kimi">';
  const circle = (name, cls = '', size = 20) => s('circle ' + cls, i(name, size));
  const button = (label, cls = '') => s('button ' + cls, label);
  const pill = (label, cls = '') => s('pill ' + cls, label);
  const bar = (...icons) => group(...icons.map(k => circle(k, 'clear')));
  const caption = (label, right = '') => between(s('',label), right, 'section');
  const nav = (title, tools = '') => between(circle('chevron-left','lift',21), s('title',title) + tools, 'nav');
  const finder = label => row(i('search',18) + label, 'finder');
  const dock = (term, actions = circle('plus','ink big',23)) => row(finder('搜索' + term) + actions, 'dock');
  const tabs = labels => row(labels.map((t,n) => s(n ? '' : 'on',t)).join(''), 'tabs');
  const switcher = (labels, idx) => d('segments', labels.map((v, n) => s(idx === n ? 'chosen' : '', v)).join(''));
  const toggle = on => s('toggle' + (on ? ' yes' : ''), s('knob'));
  const line = (title, right = chevron, cls = '') => between(s('',title), s('inline', right), 'line ' + cls);
  const next = value => muted(value) + chevron;
  const pop = (base, content, cls = '') => page(d('beneath',base) + d('shade') + d('sheet ' + cls,d('grab') + content));
  const sheetHead = (title, enabled = true) => between(circle('x','lift',19), s('sheetTitle',title) + circle('check',enabled ? 'ink' : 'ink disabled'), 'sheetHead');
  const batch = (items, render) => items.map(item => render(...item)).join('');
  const peach = '#bf7455', sage = '#6c9080', blue = '#708ca8';
  const chatTop = (blank = false) => between(circle('menu','lift'),row(blank ? bar('search','list-checks') : bar('square-pen','ellipsis'),'lift cluster'),'chatNav');
  const waves = s('waves',[3,7,14,20,11,7,4].map(h => `<span style="height:${h}px"></span>`).join(''));
  const toolbar = (sending = false, voice = false) => between(
    group(circle(sending ? 'x' : 'plus','soft',18),button(group(kimi,'Kimi K2.8',down),'slim')),
    group(circle(voice ? 'keyboard' : 'mic','soft',17),circle(sending ? 'arrow-up' : 'audio-lines',sending ? 'accent' : 'ink',19)),'tools');
  const input = voice => d('compose lift',d('draft',voice ? group(waves,'按住说话') : muted('尽管问…')) + toolbar(false,voice));
  const welcome = d('welcome',brand(40) + d('greeting','想先做哪件事？'));
  const home = page(chatTop(true) + welcome + input(true), 'chat');
  add('home', '给一句问候和一次输入留出空间', '空会话顶部只留菜单、搜索和今日总览。双排输入多占一行，语音、键盘和当前模型都能直接找到。', home);

  const history = ['整理下周的拍摄安排','工作室一月预算','周末骑行路线'].map((t,n) => between(s('',t), n === 0 ? i('ellipsis',17) : '', 'session' + (n === 0 ? ' current' : ''))).join('');
  const spaces = batch([['list-checks','待办'],['calendar-days','日程'],['file-text','报告'],['table-2','数据'],['brain','记忆'],['settings-2','设置']], (ic,t) => group(i(ic,17),t));
  const drawer = between(s('display','ToWork'),circle('search','clear',19),'drawerTop') +
    caption('最近会话') + history + gap(12) + rule + caption(group('工作区',down)) + d('workspace',spaces) +
    caption(group('分类',down),group(i('arrow-up-down',16),i('folder-plus',17))) +
    row(dot(blue)+'工作'+tiny('4'),'folderLine') + row(dot(sage)+'生活'+tiny('2'),'folderLine') +
    d('push',line(group(kimi,'Kimi Code'),next('周限剩余 72%'),'compact') + between(group(s('avatar','本'),circle('moon','clear',18)),button(group(i('plus',16),'新会话'),'ink'),'identity'));
  add('sidebar','打开侧栏，先续聊或开新会话','最近会话放在上方，工作区和分类独立收起。底部常驻新会话、模型与账户，少展示一行额度明细。',
    page(d('peek',home) + d('drawer',drawer),'drawerPage'));

  const task = (title, time, late = false, done = false) => row(s('tick' + (done ? ' filled' : ''),done ? i('check',14) : '') +
    d('taskText',s(done ? 'done' : '',title) + (time ? row((late ? i('clock-alert',13) : '') + time, 'meta' + (late ? ' clay' : '')) : '')), 'task');
  const focusTools = bar('columns-3','ellipsis');
  const taskScope = (num,today,week) => tabs(['全部 '+num,'今天 '+today,'本周 '+week,s('clay','逾期 1'),group('更多',down)]);
  const taskBar = dock('待办',circle('mic','lift big') + circle('plus','ink big',22));
  const categoryGroup = (tag,color,n) => caption(group(dot(color),s('strong',tag),tiny(n),down));
  const monthly = between(group(i('book-open',16),'12 月回顾',i('x',13)),group(i('repeat',16),'固定事项 3',i('chevron-right',14)),'monthly');
  const work = task('确认摄影棚档期','已逾期　昨天 18:00',true) + task('整理拍摄清单','今天 10:30') + task('核对印刷报价','今天 15:00') + task('发出样张','周三 12:00');
  const todos = page(nav('待办',focusTools) + pad(taskScope(6,3,4) + monthly + categoryGroup('工作',blue,4) + work +
    categoryGroup('生活',sage,2) + task('取修好的相机','今天 18:30') + task('补充咖啡豆','无截止时间')) + taskBar);
  add('todos','先让六条待办露出来','月报和固定事项并成一行，补齐成功信息收进固定事项。任务保留截止时间，补齐失败时仍就地重试。',todos);
  add('category','把子分类选择放到标题里','把分类范围与时间筛选分开，标题可展开切换范围。少一排重复的「全部」，切换子分类多点一次。',
    page(nav(group(dot(blue),'工作',down),focusTools) + pad(between(group(i('folder-open',16),'全部子分类',down),group(i('folder-plus',16),'新建子分类'),'context') +
      taskScope(4,2,3) + gap(13) + work + caption(group('已完成 2',i('chevron-up',15))) +
      task('选好外景地点','今天 09:24',false,true) + task('整理参考照片','昨天 18:20',false,true)) + taskBar));
  add('quick-capture','把快记写进一张便笺','语音与记下各占一端，文字留在中间整行编辑。录音时在原位置显示停止和取消，保留本机保存说明。',
    pop(todos,between(s('title','离线快记'),circle('x','soft',17)) + row(i('smartphone',14)+'本机保存，不用模型额度。','hint') +
      d('note','明天下午三点去印刷店看样张'+s('caret')) + between(button(group(i('mic',17),'语音快记')),button(group(i('check',17),'记下'),'ink'))));

  const events = [['09:24','完成','选好外景地点','查看原话',sage],['09:12','改期','核对印刷报价','今天 15:00',peach],['08:40','新建','整理拍摄清单','查看会话',blue],['08:32','新建','发出样张','',blue]];
  const event = (time,action,title,detail,color) => row(tiny(time) + d('needle',dot(color)) + d('grow',between(s('',title),
    detail.startsWith('查看') ? s('source',group(detail,i('arrow-up-right',13))) : muted(i('message-square-text',16))) +
    row(tiny(action+'　工作') + (action === '改期' ? s('source',detail) : ''),'eventHint')), 'event');
  const arrows = group(circle('chevron-left','clear',18),circle('chevron-right','clear',18));
  add('activity','像翻日志一样追溯每次变化','点日期可换日、周、月。用连续时间列代替逐项卡片，原话存在时直接给出入口，其余来源仍能查看。',
    page(nav('活动时间轴',bar('download')) + pad(between(s('display',group('2027 年 1 月',down)),arrows,'period') +
      between(tiny('新建 3　完成 2　改期 1'),button(group(i('sliders-horizontal',15),'筛选'),'slim'),'summary') +
      caption('今天　1 月 4 日') + batch(events,event) + caption('昨天　1 月 3 日') +
      event('18:20','完成','整理参考照片','查看会话',sage) + event('16:04','新建','确认摄影棚档期','',blue)) + dock('待办标题、备注或原话','')));

  const months = ['12/31','1/31','2/28','3/31','4/30','5/31'].map((t,k) => d('installment' + (k === 0 ? ' late' : ''), t + s('',k === 0 ? '已逾期' : '待到期'))).join('');
  const repeatRow = (title,date,paused = false) => between(d('',title+d('meta',date)),group(paused ? button('恢复','slim') : down,i('ellipsis',18)),'routine');
  add('routines','先分清本期待办和整组规则','先标本期逾期，再展开六期进度。跳过跟随本期，暂停与编辑归入整组菜单，折叠时只看最近日期。',
    page(nav('每月固定事项',bar('plus')) + pad(caption('工作　2') +
      between(s('headline','整理月末账单'),group(i('chevron-up',16),i('ellipsis',18))) +
      d('hint','每月月末　提前 7 天显示　逐期补记') +
      between(s('clay',group(i('clock-alert',16),'本期逾期　12 月 31 日')),button('跳过本期','slim'),'deadline') +
      caption('近六期') + d('periods',months) + gap(18) + rule +
      repeatRow('备份拍摄素材','每月 5 日　下次 1 月 5 日') + gap(6) + caption('生活　1') +
      repeatRow('更换净水滤芯','已暂停至 3 月 1 日',true))));

  const tree = (name,ic,detail,color,child = false,open = false) => row(s('treeIcon',`<span style="color:${color}">${i(ic,19)}</span>`) +
    d('grow',group(name,open ? down : '') + d('meta',detail)) + muted(i('ellipsis',18)),'branch' + (child ? ' child' : ''));
  add('categories','把分类画成一棵可编辑的目录树','子分类只缩进一层，数字注明待办与完成率。排序时手柄取代统计，点按或拖动都能调整位置。',
    page(nav('分类',group(button('排序','slim'),circle('plus','clear'))) + pad(
      tree('工作','briefcase-business','待办 4　完成率 60%',blue,false,true) + d('tree',
      tree('拍摄','camera','待办 3　完成率 50%',blue,true) + tree('印刷','book-open','待办 1　完成率 75%',blue,true)) +
      tree('生活','house','待办 2　完成率 80%',sage) + tree('学习','graduation-cap','待办 0　完成率 100%',peach) +
      gap(23) + rule + line(group(i('archive',17),'已归档'),next('2')))));

  const week = [...'一二三四五六日'].map((day,k) => d('day' + (!k ? ' selected' : ''),tiny(day)+s('date',4+k)+([0,2,4].includes(k) ? dot() : ''))).join('');
  const agenda = (time,name,tag,done = false) => row(s('at',time) + s('tick' + (done ? ' filled' : ''),done ? i('check',14) : '') +
    d('grow',s(done ? 'done' : '',name) + d('meta',tag)),'agenda');
  add('schedule','一周和当天安排同时看清','默认显示一周，点年月展开月历。为七天平分整行，日期下方留给当天待办，跨月查看多一次展开。',
    page(nav('日程',bar('list-filter','calendar-days')) + pad(between(s('display',group('2027 年 1 月',down)),arrows,'period') + d('week',week) +
      between(s('headline','今天　1 月 4 日'),tiny('4 项'),'today') + agenda('10:30','整理拍摄清单','工作') + agenda('15:00','核对印刷报价','工作') +
      agenda('18:30','取修好的相机','生活') + caption('已完成　1') + agenda('09:24','选好外景地点','工作',true)) + dock('日程')));

  // 表库按最近更新排列。选中的一条记录在三个层级使用同一套字段。
  const tables = [['拍摄账本','7 个字段　18 行','刚刚'],['场地清单','5 个字段　12 行','今天'],['器材借还','6 个字段　9 行','昨天'],['印刷报价','5 个字段　8 行','周五'],['读书笔记','3 个字段　21 行','12 月 30 日']];
  const book = (title,detail,time) => row(circle('table-2','soft',18) + d('grow',title + d('meta',detail)) + tiny(time) + chevron,'ledger');
  const menu = (items, cls = '') => d('popup ' + cls,batch(items,(ic,title) => row(i(ic,18)+title,'option')));
  add('data','一眼找到刚刚更新的表','类型选择与表数并在标题下。加号展开空白表、模板和新类型三个明确选项，新建空表要多点一次。',
    page(nav('核心数据') + pad(between(group('所有类型',down),tiny('最近更新　5 张表'),'context') + batch(tables,book)) +
      menu([['file-plus','新建空白表'],['layout-template','从模板创建'],['folder-plus','新建类型']],'createMenu') +
      dock('数据表',circle('x','ink big'))));
  const records = [['影棚租金','1,280.00','待支付','刚刚'],['样张打样','360.00','已支付','今天 09:10'],['运输费','148.00','已支付','昨天'],['道具租赁','560.00','待支付','1 月 2 日'],['器材保险','820.00','已支付','1 月 1 日'],['背景纸','168.00','已支付','12 月 31 日']];
  const record = (title,amount,state,time) => d('ledgerRecord',between(s('',title),s('amount','¥'+amount)) +
    between(tiny(time),s(state === '待支付' ? 'clay' : '',state),'meta'));
  add('data-detail','把同一列数值纵向对齐','金额、状态跟随主字段，来源、筛选和排序收进视图。导入图片与新增仍直达，其他字段点开记录再看。',
    page(nav('拍摄账本',bar('ellipsis','camera','plus')) + pad(between(tiny('18 行　最近更新'),button(group(i('sliders-horizontal',15),'视图',down),'slim'),'context') + batch(records,record)) + dock('行','')));
  const keyValue = (label,value) => line(muted(label),value + chevron,'datum');
  add('data-row','用可编辑的名称做记录标题','首字段保留必填标记和编辑按钮，其他值逐行排开。历史与更新时间放在一起，长备注独占整行。',
    page(nav('拍摄账本') + pad(caption('名称 *') + between(s('display large','影棚租金'),circle('pencil','soft',17)) +
      gap(14) + between(tiny('更新于刚刚'),group(i('history',15),'修改历史'),'history') + gap(20) + rule +
      keyValue('金额 *',s('amount','¥1,280.00')) + keyValue('状态',s('clay','待支付')) + keyValue('日期','2027 年 1 月 4 日') +
      keyValue('类别','场地') + keyValue('供应商','南岸摄影棚') + caption('备注',i('pencil',15)) + d('prose','含四小时场地和两套灯光。超时部分另计，拍摄前一天确认最终人数。'))));

  const periodRow = (label,range,summary,status) => d('edition',between(s('editionTitle',label),tiny(range)) + between(s('',summary),s('inline',status + chevron),'editionMeta'));
  add('reports','用目录翻看周报和月报','每期给出起止日及完成与结转摘要，周期状态和总结状态分开。详细指标放进正文，生成中仍能停止。',
    page(nav('报告',bar('plus')) + pad(caption('2027 年 1 月') +
      periodRow('本周周报','1 月 4 日 — 10 日','进行中　已完成 1 项','待总结') +
      caption('2026 年 12 月') + periodRow('12 月月报','12 月 1 日 — 31 日','完成 32 项　结转 3 项',s('clay','停止生成')) +
      periodRow('第 5 周周报','12 月 28 日 — 1 月 3 日','完成 7 项　结转 1 项','待总结') +
      periodRow('第 4 周周报','12 月 21 日 — 27 日','完成 9 项　结转 2 项','已总结') +
      periodRow('第 3 周周报','12 月 14 日 — 20 日','完成 6 项　结转 1 项','已总结') + gap(22) + tiny('新报告按设备时区统计。'))));
  const carry = title => between(s('',title),group(button('顺延','slim'),muted('放弃')),'carry');
  add('report-detail','先读进展，再处理结转','只留一处周期标题，先看完成率和分母，再读总结、处理结转。统计口径与分类比较按需展开，导出始终可见。',
    page(nav('周报',bar('download','ellipsis')) + pad(
      d('display large','12 月 21 日 — 27 日') + d('hint','2026 年　Asia/Shanghai　已定稿　第 1 版') +
      row(s('rate','80%') + d('',group('到期完成率',i('info',14)) + d('meta','到期 10 项，完成 8 项')),'stat') +
      d('track',s('progress')) + between(tiny('新增 11 项'), tiny('共完成 9 项　期末未完成 3 项'),'statLabels') +
      caption(group(brand(17),'AI 总结'),i('ellipsis',18)) + d('prose serif','拍摄准备已完成。结转的两项都与印刷有关，先核对色样，再确认交付时间。') +
      caption('结转待办　2') + carry('核对色样') + carry('确认交付时间') + gap(12) +
      line('分类分布与上期比较',down,'compact') + line('数据行',next('本期新增 5 条'),'compact'))));

  const memory = (body,source) => between(d('grow',d('memo',body)+d('meta',source)),chevron,'memory');
  const memNav = nav('记忆库',bar('brain','ellipsis'));
  const memTabs = index => switcher(['已记住 6','待确认 2'],index);
  add('memory','让记忆和待确认各有一页','把收件箱从类型横排移出来。已记住的内容按类型直接阅读，来源紧跟原文，切换类型需要打开筛选。',
    page(memNav + pad(memTabs(0) + caption('偏好　2',group('所有类型',down)) +
      memory('周报先写结论，再列需要协调的事项。','手动添加　今天') + memory('安排外景时，尽量避开正午的强光。','来自会话　昨天') +
      caption('事实　2') + memory('项目例会通常安排在周一上午。','手动添加　12 月 30 日') +
      memory('样张按拍摄日期和场次归档。','来自会话　12 月 27 日') + caption(group('事件　2',i('chevron-right',14)))) + dock('记忆')));

  // 设置以分节清单容纳短值。只有需要输入或做单项选择时才展开表面。
  const setting = (ic,label,value = '') => line(group(i(ic,18),label), typeof value === 'boolean' ? toggle(value) : next(value),'setting');
  const inset = content => d('inset',content);
  const settings = page(nav('设置',bar('search')) + pad(
    inset(line(group(s('avatar','本'),'本地用户'),next('个人资料'),'profile') + setting('music-2','会员方案','Note')) +
    caption('助手与隐私') + inset(setting('sparkles','模型与额度','Kimi Code') + setting('sliders-horizontal','助手偏好') +
    setting('shield-check','AI 写入权限','智能确认') + setting('brain','免记忆模式',false)) +
    caption('日常使用') + inset(setting('palette','外观','跟随系统') + setting('zap','快捷唤醒') +
    setting('mic','默认输入方式','语音') + setting('bell','截止提醒',true))));
  add('settings','用清单把当前设置读完','把搜索移到标题旁，点开才占一行。个人资料和方案分开进入，隐私与常用开关依然可以直接切换。',settings);
  const bubble = text => d('bubble',text);
  const samples = ['暖白底色','冬日暖绒','夏日浪花'].map((name,n) => d('skin',
    d('swatch sw'+n,(n === 1 ? '<img src="asset:winter" alt="">' : '') + brand(19) + (n === 0 ? circle('check','accent',12) : '')) + name)).join('');
  add('settings-appearance','改字号时就能看到真实回复','用一段真实尺寸的问答预览字号与主题。皮肤用局部材质预览来比较，语言改为点开选择，少看一层选项。',
    page(nav('外观') + pad(d('preview',bubble('明天几点去看样张？') + d('prose serif','明天下午三点，去印刷店看样张。') +
      input(false)) + caption('主题') + switcher(['跟随系统','浅色','深色'],0) + caption('字号') + switcher(['小','标准','大'],1) +
      caption('皮肤') + row(samples,'swatches') + gap(22) + rule + setting('globe','语言','简体中文'))));
  add('settings-profile','直接预览首页会怎么称呼你','保留本地名称这一项，编辑时预览首页问候。省去重复的字段标题，关闭、保存和未保存提醒仍在原处。',
    pop(settings,sheetHead('怎么称呼你？') + row(brand(25)+s('display','早上好，小树'),'hello') +
      d('field focus','小树'+s('caret')) + d('hint','名称保存在这台设备上。')));

  const quota = (period,num) => d('grow',between(tiny(period),s('amount',num+'%')) + d('track',`<span class="progress" style="width:${num}%"></span>`));
  const models = page(nav('模型与额度',bar('plus')) + pad(
    caption('当前账户',s('clay',i('check',17))) +
    between(group(kimi,s('headline','Kimi Code'),pill('plan')),i('ellipsis',20)) + d('modelName','Kimi K2.8') +
    gap(17) + between(tiny('剩余额度'),muted(i('refresh-cw',16))) + row(quota('5 小时',84)+quota('周限',72),'quotas') +
    rule + caption('其他账户') + between(group(circle('plug','soft',18),d('','工作室网关'+d('meta','sample-chat'))),group(pill('api'),i('ellipsis',19)),'account') +
    d('hint','额度请在服务商控制台查询。') + gap(25) + rule + gap(6) + line('额度用尽时自动换用',toggle(false),'plain') +
    d('hint','额度用尽、限流或密钥失效时，按优先级切换账户。') + gap(15) + line('账户优先级',next('2 个账户'))));
  add('settings-models','先看使用中的模型和剩余额度','当前账户放在首段，按可用数据展示余额或各周期剩余量。自动换用单列说明，重置时间留在账户菜单。',models);
  const provider = (img,name,type,extra) => line(group(img,name,pill(type)),next(extra),'provider');
  const label = (text,action = '') => between(s('',text),s('inline',action),'formLabel');
  const field = (text,right = '') => between(s('',text),right,'field');
  add('settings-model-editor','把连接测试写成看得懂的动作','选定服务商和地区后收成一行，密钥、连接测试和模型顺序排列。保存固定在顶部，换地区要点开摘要。',
    pop(models,sheetHead('添加模型账户',false) + provider(kimi,'Kimi Code','plan','中国') +
      label('API Key') + d('field focus',s('caret') + muted('输入密钥')) +
      row(i('plug',16) + '测试连接','test disabled') + label('模型',group(i('download',15),'获取模型列表')) + field(group(kimi,'Kimi K2.8'),down)));
  add('settings-model-edit','把换密钥变成明确的选择','显示当前连接与模型，旧密钥保持遮蔽，点更换后才展开输入。显示名和图标放到末尾，编辑连接少受干扰。',
    pop(models,sheetHead('编辑模型账户') + provider(i('plug',18),'工作室网关','api','自定义') +
      label('接口地址') + field('https://api.example.com/v1') + label('模型 ID',group(i('download',15),'获取模型列表')) + field(group(i('plug',16),down,'sample-chat')) +
      line(group(i('key-round',17),'密钥已保存'),button('更换','slim'),'provider') +
      row(i('plug',16)+'测试连接','test') + line('显示名和图标',down,'plain')));

  const instructions = '请用简体中文回复。整理工作计划时，先写最重要的三件事，再列出需要协调的时间。';
  const tags = ['南岸摄影棚','样张','打样'].map(word => button(group(word,i('x',13)),'slim')).join('');
  add('settings-assistant','让长期说明有足够的书写空间','把输入限制放到分节标题，常用词逐个增删。明确显示每轮发送给模型的内容，保留编辑时的隐私提示。',
    page(nav('助手偏好',circle('check','ink')) + pad(
      caption('长期说明',tiny(instructions.length+' / 2000')) + d('field multiline',instructions + s('caret')) +
      caption('常用词',tiny('3 / 200')) + field(muted('添加人名、项目名或产品名'),i('plus',18)) + row(tags,'tags') +
      gap(26) + d('inset explain',group(i('info',16),'发送给模型的内容') +
        d('hint','每轮发送时间、称呼、长期说明和常用词。开启 Agent 后，还会发送分类及最多 12 条进行中待办的标题与截止时间。')))));
  add('settings-quick-assist','先试用，再选唤醒方式','把试用放到默认助手状态旁，桌面快捷方式可以直接添加。其他系统操作按场景展开，不让教程挤走常用入口。',
    page(nav('快捷唤醒') + pad(
      between(d('',s('headline','快问')+d('meta','未设为默认助手')),button(group(i('play',15),'试试快问'),'ink'),'try') +
      inset(setting('sparkles','设为默认助手应用')) + d('hint','可通过助手手势唤起快问。电源键操作由系统保留。') +
      caption('添加到桌面') + inset(line(group(i('message-circle',18),'快问'),i('plus',18)) + line(group(i('mic',18),'语音快问'),i('plus',18))) +
      caption('系统操作说明') + inset(line('快捷功能与控制中心',down) + line('选中文字或分享',down) + line('长按图标与桌面语音快记',down) + line('华为智控键双触',down)))));

  // 四档同屏。价格为周期总价，方案选择仅有现有的本地切换行为。
  const tier = (name,level,info,state = '') => between(d('grow',group(s('tierName',name),tiny(level)) + d('meta',info)),state || chevron,'tier');
  const price = (period,amount,chosen = false) => d('choice' + (chosen ? ' picked' : ''),
    between(s('',period),s('radio')) + d('price','¥'+amount));
  const sonata = d('plan',tier('Sonata','Pro','每月 3,000 点',s('pickedText',group(i('check',15),'已选'))) +
    row(price('按月付',38) + price('按年付',380,true),'prices'));
  add('membership','把当前方案和所选总价放在同一屏','四档纵向比较，展开所选方案的月付和年付总价。当前方案与预选状态分开，切换前不用来回滑动比价。',
    page(circle('x','lift close',19) + d('upgrade','选择会员方案') +
      pad(tier('Note','Free','每月 100 点　自备 API Key',pill('当前方案')) +
        tier('Prelude','Beta','每月 500 点　短上下文') + sonata + tier('Symphony','Max','每月 10,000 点　月付 ¥98　年付 ¥980')) +
      d('total',between(muted('Sonata 年付总额'),s('amount','¥380 / 年')) + button('切换为 Sonata','ink full')),'membership'));
  const old = (version,subject,date) => between(d('',version + d('meta',subject)),group(tiny(date),down),'old');
  add('settings-update','先确认版本，再翻阅更新说明','版本号与检查结果只出现一次。当前版先列主要变化，再按日期浏览历史版本，需要阅读全文时再展开。',
    page(nav('检查更新',bar('refresh-cw')) + pad(
      row(s('appIcon',mark(31)) + d('',s('headline','ToWork 1.3.2') + d('meta','构建 28　已是最新版本')),'appVersion') +
      between(s('display','本次更新'),tiny('2026 年 12 月 28 日'),'changeTitle') +
      d('prose','手机上可以在同一行打字、切换语音或发送消息。点加号添加附件，长按可切换模型。输入多行文字时，输入栏会自动增高。') +
      row('展开全部说明'+down,'unfold') + gap(14) + caption('版本历史') +
      old('1.3.0','给自定义供应商取名、换图标','12 月 27 日') + old('1.2.1 P3','右侧待办总览','11 月 20 日') + old('1.2.1 P2','提问后直接显示答案','11 月 20 日'))));

  const response = text => d('answer',text);
  const review = d('approval',between(s('strong','新增待办'),tiny('待确认 1 项')) +
    row(s('tick') + d('','去印刷店取样张' + d('meta','明天 15:00　工作')),'approvalTask') +
    between(group(i('copy',16),i('ellipsis',17)),group(button('拒绝','clear'),button('确认','ink'))));
  const exchange = bubble('明天去印刷店取样张，要检查什么？') +
    response('先在自然光下对色，再检查这三处。') +
    d('points',response('<b>裁切</b>　看四边留白是否一致。') + response('<b>纸张</b>　摸一下厚度和表面纹理。') + response('<b>装订</b>　翻到跨页图，检查是否对齐。')) +
    row(i('copy',16) + i('ellipsis',17),'actions');
  add('conversation','把确认操作放在正在讨论的事项旁','助手正文直接排在阅读面上，只有待确认操作单独围起。处理后原位显示结果，整轮撤销留在回复末尾。',
    page(chatTop() + pad(exchange + bubble('帮我记一下，明天下午三点去取。') + review,'thread') + input(false),'chat'));
  const draft = d('compose lift',d('draft','把这份清单改成两列，左边是检查项目，右边留给我写现场记录。'+s('caret')) + toolbar(true));
  add('composer','让草稿和输入工具各有一行','文字上移，模型和发送留在同一行。加号就地展开三种附件来源，少露一段上文，换模型时仍能看到草稿。',
    page(chatTop() + pad(exchange,'thread') + d('attachmentStack',
      menu([['camera','拍照'],['image','选择图片'],['file-up','文本文件']],'attach') + draft),'chat'));
  const candidate = (type,title,quote,time) => d('candidate',between(tiny(type+'　'+time),group('查看来源',i('arrow-up-right',14)),'origin') +
    d('prose serif',title) + d('quote',quote) + between(s('', '编辑'),group(button('丢弃','clear'),button('确认','ink')),'decision'));
  add('memory-inbox','先对照原话，再决定是否记住','建议与原话连续排列，编辑、丢弃、确认紧跟各条。点选择后才出现批量操作，给独立审核留出阅读宽度。',
    page(memNav + pad(memTabs(1) + between(tiny('确认后才会成为记忆。'),s('clay','选择'),'reviewMode') +
      candidate('偏好','看样张时，优先在自然光下检查颜色。','“以后看色样都先拿到窗边去对一下。”','今天') +
      candidate('事实','工作室通常在每月月底整理账单。','“我们一般月底一起整理工作室的账。”','昨天')) + dock('记忆','')));

  return `
  .vA .page{position:relative;display:flex;flex-direction:column;min-height:714px;line-height:1.46;font-size:15px;background:var(--paper);color:var(--ink);font-variant-numeric:tabular-nums;letter-spacing:.02px;--float:0 4px 18px #2a231710,0 1px 3px #2a231706;--hair:1px solid var(--line);--blue:#3266a8}
  .vA .page svg,.vA .page img{display:block;flex:none}
  .vA .flex,.vA .inline{display:flex;align-items:center;gap:10px}
  .vA .inline{display:inline-flex;vertical-align:middle;gap:7px}
  .vA .apart{justify-content:space-between}
  .vA .grow,.vA .finder,.vA .taskText{flex:1;min-width:0}
  .vA .push,.vA .dock,.vA .total,.vA .attachmentStack{margin-top:auto}
  .vA .pad{padding-inline:19px}
  .vA .muted,.vA .caption,.vA .meta,.vA .hint,.vA .section,.vA .origin,.vA .history{color:var(--muted)}
  .vA .caption,.vA .meta,.vA .hint,.vA .section,.vA .origin,.vA .history{font-size:12.5px;line-height:1.48}
  .vA .clay,.vA .signature{color:var(--clay)}
  .vA .muted,.vA .signature{display:inline-flex;align-items:center}
  .vA .headline{font-weight:600;font-size:18px;line-height:1.35}
  .vA .strong{color:var(--ink);font-size:15px;font-weight:560}
  .vA .display,.vA .serif,.vA .greeting,.vA .editionTitle,.vA .answer,.vA .tierName,.vA .upgrade,.vA .rate{font-family:var(--serif)}
  .vA .display{font-size:21px;font-weight:500;line-height:1.42;letter-spacing:-.4px}
  .vA .large{font-size:24px;margin-top:8px}
  .vA .rule{height:1px;background:var(--line)}
  .vA .dot{display:inline-block;vertical-align:middle;width:7px;height:7px;flex:none;border-radius:50%}
  .vA .nav,.vA .sheetHead,.vA .chatNav{padding:10px 14px 15px;position:relative;height:67px}
  .vA .nav>.title,.vA .sheetTitle{position:absolute;left:50%;transform:translateX(-50%);font-size:16px;font-weight:600;white-space:nowrap}
  .vA .nav>.inline,.vA .cluster>.inline{gap:0}
  .vA .nav>.inline,.vA .lift,.vA .finder{background:var(--face);box-shadow:var(--float);border-radius:32px}
  .vA .nav>.inline{padding:0 1px}
  .vA .circle,.vA .tick,.vA .avatar,.vA .treeIcon,.vA .appIcon{display:inline-grid;place-items:center;flex:none;border-radius:50%;width:38px;height:38px}
  .vA .button,.vA .pill{display:inline-flex;align-items:center;justify-content:center;background:var(--soft);color:var(--ink);border-radius:99px;height:40px;padding:0 17px;font-weight:500;font-size:14px}
  .vA .button.slim{height:32px;font-size:13px;padding:0 12px}
  .vA .button.full{width:100%;height:46px;margin-top:14px;font-size:16px;font-weight:550}
  .vA .pill{height:21px;font-size:11px;color:var(--muted);padding:0 8px}
  .vA .circle.big{height:46px;width:46px}
  .vA .soft,.vA .avatar,.vA .inset,.vA .quote{background:var(--soft)}
  .vA .clear{background:transparent}
  .vA .ink,.vA .filled{background:var(--ink);color:var(--reverse)}
  .vA .accent{background:#b85331;color:#fff}
  .vA .section{height:43px;padding:12px 1px 5px;font-weight:500}
  .vA .line,.vA .context,.vA .monthly,.vA .taskText,.vA .routine,.vA .ledger,.vA .ledgerRecord,.vA .edition,.vA .carry,.vA .memory,.vA .old,.vA .tier,.vA .candidate{border-bottom:var(--hair)}
  .vA .line{min-height:50px}
  .vA .line>.inline,.vA .context,.vA .monthly{font-size:13.5px}
  .vA .line.compact{min-height:44px}
  .vA .line.plain,.vA .line:last-child,.vA .memory:last-child,.vA .ledger:last-child,.vA .candidate:last-child,.vA .old:last-child{border:0}
  .vA .context{height:48px}
  .vA .hint{margin-top:7px;line-height:1.6}
  .vA .meta{margin-top:3px;gap:5px}
  .vA .finder{height:46px;color:var(--muted);padding:0 15px;font-size:14px}
  .vA .dock{padding:13px 15px 10px;gap:9px}
  .vA .dock .ink{box-shadow:var(--float)}
  .vA .kimi{height:20px;width:20px;object-fit:contain;background:#fbfbf8;padding:2px;border-radius:5px}

  .vA .chatNav{padding:11px 15px 14px}
  .vA .welcome{position:absolute;top:43%;left:0;right:0;transform:translateY(-50%);text-align:center}
  .vA .greeting{font-size:25px;line-height:1.35;letter-spacing:-.6px;margin-top:9px}
  .vA .compose{border-radius:23px;padding:13px 9px 9px;margin:0 10px 8px;box-shadow:0 4px 25px #32291c14,0 1px 5px #342c1b08;border:1px solid #ffffff28}
  .vA .chat>.compose{margin-top:auto}
  .vA .draft{font-size:16px;line-height:1.55;margin:0 6px 14px}
  .vA .draft>.inline{gap:10px}
  .vA .waves{display:inline-flex;align-items:center;gap:2px;color:var(--muted)}
  .vA .waves>span{width:2px;background:currentColor;border-radius:4px}
  .vA .tools .circle{height:34px;width:34px}
  .vA .tools .button{padding:0 9px;height:34px;font-size:12px}
  .vA .tools .kimi{height:16px;width:16px}
  .vA .tools .inline{gap:6px}
  .vA .drawerPage{overflow:hidden;background:var(--soft)}
  .vA .drawer{width:289px;min-height:714px;display:flex;flex-direction:column;padding:8px 14px 9px 16px}
  .vA .drawer .section{padding-inline:7px}
  .vA .drawerTop{height:45px;padding-left:7px}
  .vA .drawerTop .display{font-size:24px;font-weight:600}
  .vA .peek{position:absolute;top:0;left:289px;width:360px;border-radius:30px 0 0 30px;box-shadow:0 0 24px #00000012;overflow:hidden}
  .vA .peek .page>*{opacity:.55}
  .vA .session,.vA .folderLine{min-height:41px;padding:0 9px;font-size:14px}
  .vA .session.current{background:var(--line);border-radius:11px;font-weight:500}
  .vA .workspace{display:grid;grid-template-columns:repeat(2,1fr);padding:0 7px 4px;gap:0 14px}
  .vA .workspace .inline{gap:11px;min-height:43px}
  .vA .folderLine .caption{margin-left:auto}
  .vA .drawer .compact{padding-inline:6px;font-size:14px}
  .vA .drawer .compact .muted{font-size:12px}
  .vA .identity{height:68px;padding:6px}
  .vA .avatar{font-size:14px;background:var(--face);box-shadow:var(--float)}
  .vA .tabs{justify-content:space-between;font-size:13px;gap:1px;height:43px;color:var(--muted);white-space:nowrap}
  .vA .tabs>span{padding:7px 5px;line-height:1.38}
  .vA .tabs .on{background:var(--soft);color:var(--ink);font-weight:600;border-radius:12px;padding-inline:11px}
  .vA .monthly{min-height:46px;color:var(--muted)}
  .vA .monthly>.inline{gap:6px}
  .vA .task{gap:12px}
  .vA .tick{height:19px;width:19px;border:1.35px solid var(--muted)}
  .vA .tick.filled{border-color:transparent}
  .vA .taskText{min-height:62px;display:flex;justify-content:center;flex-direction:column;font-size:15.5px}
  .vA .task:last-child .taskText{border:0}
  .vA .done{color:var(--muted);text-decoration:line-through}
  .vA .beneath,.vA .shade{position:absolute;inset:0;overflow:hidden}
  .vA .shade{background:rgba(24,22,18,.25)}
  .vA .sheet{position:relative;z-index:1;margin:auto 5px 5px;padding:5px 17px 19px;border-radius:26px;background:var(--paper);box-shadow:0 -6px 26px #00000009}
  .vA .grab{margin:0 auto 8px;border-radius:10px;background:var(--muted);height:4px;width:30px;opacity:.48}
  .vA .sheet>.flex>.title{font-size:19px;font-weight:600}
  .vA .sheetHead{padding:1px 0 11px;height:50px}
  .vA .sheet .hint{font-size:13px}
  .vA .note,.vA .field{border:var(--hair);background:var(--face);border-radius:16px}
  .vA .note{padding:17px 13px;margin:17px 0;min-height:100px;line-height:1.6;font-size:17px}
  .vA .caret{display:inline-block;vertical-align:text-bottom;width:1.5px;background:var(--clay);height:1.36em;margin-left:1px}
  .vA .period{height:44px}
  .vA .period>.inline{gap:0}
  .vA .summary{height:46px}
  .vA .event{align-items:start;height:64px}
  .vA .event>.caption{padding-top:2px}
  .vA .needle{position:relative;width:14px;text-align:center;height:100%}
  .vA .needle:after{content:"";position:absolute;top:21px;bottom:-4px;left:50%;width:1px;background:var(--line)}
  .vA .event:last-child .needle:after,.vA .event:has(+.section) .needle:after{display:none}
  .vA .eventHint{margin-top:5px;font-size:12px}
  .vA .source{color:var(--clay);font-size:12.5px}
  .vA .deadline{height:45px;margin-top:9px;font-size:14px}
  .vA .periods{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
  .vA .installment{background:var(--soft);border-radius:13px;padding:9px 12px;font-weight:500}
  .vA .installment span{display:block;color:var(--muted);font-size:12px;font-weight:400}
  .vA .installment.late,.vA .installment.late span{background:var(--wash);color:var(--clay)}
  .vA .routine{min-height:75px}
  .vA .routine>.inline{gap:14px}
  .vA .branch{min-height:72px}
  .vA .treeIcon{background:var(--soft);border-radius:12px}
  .vA .tree{margin-left:18px;padding-left:23px;border-left:1px solid var(--line)}
  .vA .child{min-height:66px;position:relative}
  .vA .child:before{content:"";position:absolute;width:16px;height:1px;background:var(--line);left:-24px;top:50%}
  .vA .week{display:grid;grid-template-columns:repeat(7,1fr);padding:11px 0 21px;border-bottom:var(--hair)}
  .vA .day{display:flex;align-items:center;gap:7px;flex-direction:column}
  .vA .day .dot{width:4px;height:4px}
  .vA .date{width:35px;height:35px;display:grid;place-items:center;font-size:16px}
  .vA .selected .date{border-radius:50%;background:var(--ink);color:var(--reverse)}
  .vA .today{height:65px}
  .vA .at{font-weight:500;width:47px;font-size:14px}
  .vA .agenda{height:66px;gap:12px}
  .vA .agenda .grow{padding:10px 0;border-bottom:var(--hair)}

  .vA .ledger,.vA .ledgerRecord{height:69px;font-size:15.5px}
  .vA .ledgerRecord{height:auto;min-height:78px;padding:14px 0}
  .vA .ledgerRecord .meta{margin-top:7px}
  .vA .amount{font-weight:550}
  .vA .popup{background:var(--face);border:1px solid #ffffff21;padding:7px 10px;box-shadow:0 6px 27px #211b181e,0 0 2px #211b1810;border-radius:20px}
  .vA .option{height:43px;gap:14px;font-size:14px;padding:0 9px}
  .vA .createMenu{position:absolute;right:15px;bottom:70px;width:174px}
  .vA .createMenu .option:last-child{border-top:var(--hair)}
  .vA .history .inline{color:var(--ink)}
  .vA .datum{min-height:57px}
  .vA .datum>.inline{font-size:15px;gap:11px}
  .vA .prose{line-height:1.7;font-size:15px}
  .vA .serif{font-size:16px}
  .vA .edition{padding:12px 0 17px}
  .vA .editionTitle{font-size:19px}
  .vA .editionMeta{font-size:13px;color:var(--muted);margin-top:7px}
  .vA .stat{gap:16px;margin:18px 0 13px;font-size:14px}
  .vA .rate{font-size:40px;letter-spacing:-1.5px;line-height:1.24}
  .vA .track{width:100%;background:var(--line);height:5px;border-radius:5px;overflow:hidden}
  .vA .progress{display:block;height:100%;background:var(--clay);width:80%;border-radius:5px}
  .vA .statLabels{margin-top:9px;padding-bottom:10px}
  .vA .carry{min-height:47px}
  .vA .carry>.inline{font-size:13px;gap:17px}
  .vA .segments{background:var(--soft);display:flex;padding:4px;border-radius:15px;color:var(--muted)}
  .vA .segments span{flex:1;display:grid;place-items:center;text-align:center;padding:7px 0;font-size:14px}
  .vA .segments .chosen{background:var(--face);color:var(--ink);border-radius:11px;box-shadow:0 1px 5px #20190812;font-weight:520}
  .vA .memory{padding:12px 0 13px}
  .vA .memo{font-size:16px;line-height:1.6}
  .vA .memory .meta{margin-top:6px}

  .vA .inset{border-radius:19px;padding:0 14px}
  .vA .inset .line{min-height:49px}
  .vA .inset .profile{min-height:60px}
  .vA .setting .inline,.vA .profile .inline{gap:10px}
  .vA .setting>.inline,.vA .profile>.inline{gap:4px}
  .vA .setting svg{color:var(--muted)}
  .vA .toggle{border-radius:100px;width:42px;height:25px;padding:2px;background:color-mix(in srgb,var(--muted) 45%,var(--soft));display:flex}
  .vA .toggle.yes{justify-content:flex-end;background:var(--blue)}
  .vA .knob{background:#fff;width:21px;height:21px;border-radius:50%;box-shadow:0 1px 4px #1112}
  .vA .preview{border:var(--hair);border-radius:20px;padding:15px 13px;background:var(--paper)}
  .vA .preview .compose{margin:15px 0 0}
  .vA .preview .draft{margin-bottom:10px}
  .vA .swatches{align-items:start}
  .vA .skin{flex:1;text-align:center;font-size:12px}
  .vA .swatch{display:grid;place-items:center;position:relative;height:64px;border-radius:12px;border:var(--hair);margin-bottom:7px;overflow:hidden}
  .vA .sw0{border:1.5px solid var(--clay)}
  .vA .sw0 .circle{position:absolute;bottom:4px;right:4px;height:17px;width:17px}
  .vA .sw1 img{position:absolute;inset:0;width:100%;height:64px;object-fit:cover}
  .vA .sw1 .signature{position:relative;filter:drop-shadow(0 1px 3px #95532d33)}
  .vA .sw2{background:linear-gradient(160deg,#85cace55 0%,#e6faf733 35%,var(--paper) 45% 64%,#91d7da66 80% 90%,#36acc280)}
  .vA .hello{height:110px;justify-content:center}
  .vA .field{padding:13px;min-height:49px;font-size:15px}
  .vA .modelName{font-size:17px;margin-top:10px}
  .vA .quotas{height:69px;gap:23px}
  .vA .quotas .amount{font-size:14px}
  .vA .quotas .track{margin-top:8px}
  .vA .account{height:59px}
  .vA .formLabel{font-size:13px;height:41px;color:var(--muted)}
  .vA .formLabel>.inline,.vA .test{color:var(--ink)}
  .vA .test{justify-content:center;gap:6px;min-height:43px;border-radius:30px;border:var(--hair);margin:12px auto 3px;font-size:14px}
  .vA .provider{min-height:59px}
  .vA .disabled{opacity:.45}
  .vA .multiline{min-height:166px;line-height:1.65}
  .vA .tags{margin-top:13px;gap:7px}
  .vA .tags .slim{padding:0 10px}
  .vA .inset.explain{padding:17px 15px}
  .vA .try{margin:12px 0 22px}
  .vA .membership .close{position:absolute;left:14px;top:10px}
  .vA .upgrade{margin:56px 0 18px;font-size:26px;text-align:center;font-weight:500}
  .vA .tier{min-height:77px;padding:11px 3px}
  .vA .tierName{font-size:20px;letter-spacing:-.3px;font-weight:580}
  .vA .tier .inline{gap:9px}
  .vA .membership .plan{margin:9px -5px 3px;padding:0 14px 15px;border:var(--hair);border-radius:21px;background:var(--face)}
  .vA .plan .tier,.vA .tier:last-child{border:none}
  .vA .choice{flex:1;border:var(--hair);padding:10px 12px;border-radius:14px;font-size:13px}
  .vA .radio{width:16px;height:16px;border-radius:50%;border:1px solid var(--line);background:var(--face)}
  .vA .picked .radio{border:5px solid var(--blue);background:#fff}
  .vA .picked{background:color-mix(in srgb,#5589cf 16%,var(--face));border-color:#6395cb7a}
  .vA .pickedText{color:color-mix(in srgb,#467fd0 50%,var(--ink));font-size:13px;font-weight:600}
  .vA .tier .meta{font-size:13.5px}
  .vA .price{font-size:22px;margin-top:7px;font-weight:560}
  .vA .total{padding:16px 20px 12px;border-top:var(--hair)}
  .vA .appIcon{width:51px;height:51px;border-radius:14px;color:var(--reverse);background:var(--ink)}
  .vA .appVersion{height:104px;gap:15px;border-bottom:var(--hair)}
  .vA .changeTitle{height:70px}
  .vA .unfold{gap:5px;font-size:13px;margin-top:15px;color:var(--muted)}
  .vA .old{height:71px}
  .vA .thread{padding:0 14px}
  .vA .bubble{background:var(--soft);width:fit-content;max-width:84%;padding:10px 13px;border-radius:20px;margin:0 0 16px auto;font-size:15px;line-height:1.52}
  .vA .answer{font-size:16px;line-height:1.64}
  .vA .points{margin:9px 0 0 8px;padding-left:13px}
  .vA .points .answer{display:list-item;list-style:disc;margin:5px 0}
  .vA .actions{height:42px;gap:17px;color:var(--muted);margin-bottom:12px}
  .vA .approval{padding:13px 14px 11px;background:var(--face);border:var(--hair);border-radius:17px}
  .vA .approvalTask{margin:12px 0}
  .vA .approval .button,.vA .decision .button{height:35px;padding:0 16px}
  .vA .attach{width:178px;margin:12px 0 9px 15px}
  .vA .reviewMode{font-size:14px;height:48px}
  .vA .candidate{padding:13px 0 14px}
  .vA .origin{margin-bottom:10px}
  .vA .origin .inline{color:var(--ink)}
  .vA .quote{margin:10px 0;padding:10px 12px;font-size:13px;line-height:1.55;color:var(--muted);border-radius:12px}
  .vA .decision{font-size:14px;padding-top:4px}
  `;
});
