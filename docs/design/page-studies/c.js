register('C', (add, icon, mark) => {
  // C uses a continuous reading column. Only an active editor lifts off the page.
  const div = (cls, content = '') => `<div class="${cls}">${content}</div>`;
  const span = (cls, content) => `<span class="${cls}">${content}</span>`;
  const part = value => value && !String(value).startsWith('<') ? span('', value) : value;
  const row = (left, right = '', cls = '') => div(`row ${cls}`, part(left) + part(right));
  const line = (content, cls = '') => div(`inline ${cls}`, content);
  const text = content => div('text', content);
  const note = content => div('note', content);
  const title = content => div('title', content);
  const intro = (heading, context = '') => div('intro', title(heading) + (context ? note(context) : ''));
  const link = content => span('clay', content);
  const glyph = (name, size = 19) => span('glyph', icon(name, size));
  const more = () => glyph('chevron-right', 16);
  const drop = label => line(label + glyph('chevron-down', 15), 'drop');
  const action = (label, muted = false) => div(`action${muted ? ' quiet' : ''}`, label);
  const tools = names => line(names.map(n => glyph(n)).join(''), 'tools');
  const nav = (label, names = []) => row(line(glyph('arrow-left', 20) + label, 'navname'), Array.isArray(names) ? tools(names) : names, 'nav');
  const switcher = (labels, active) => div('switcher', labels.map((label, i) => div(i === active ? 'picked' : '', label)).join(''));
  const sub = (label, right = '') => row(label, right, 'sub');
  const para = value => div('prose', value);
  const find = hint => line(glyph('search', 17) + hint, 'find');
  const round = (name, cls = 'solid') => div(`round ${cls}`, glyph(name, 21));
  const dock = (hint, extras = '') => line(find(hint) + extras, 'dock');
  const stamp = (name, label) => line(glyph(name, 15) + label, 'stamp');
  const root = (body, cls = '') => div(`edition ${cls}`, body);
  const sheet = (back, head, body, cls = '') => root(div('back', back) + div(`sheet ${cls}`, div('grip') + row(head, glyph('x'), 'cap') + body), 'overlay');
  const item = (label, value = '', tail = more(), cls = '') => row(text(label), line((value ? span('muted', value) : '') + tail), `item ${cls}`);
  const check = done => div(done ? 'check checked' : 'check', done ? icon('check', 13) : '');
  const task = (name, detail = '', done = false, right = '') => row(line(check(done) + div('taskcopy', text(name) + (detail ? note(detail) : ''))), right, `task${done ? ' done' : ''}`);
  const chatTop = (active = false) => row(div('orb', glyph('menu', 20)), div('orb', tools(active ? ['search', 'list-checks', 'square-pen', 'ellipsis'] : ['search', 'list-checks', 'square-pen'])), 'chatTop');
  const user = content => div('user', content);
  const compose = (content, last) => row(glyph('plus', 22), div('input', content) + last, 'compose');
  const wave = () => line([4, 8, 14, 9, 20, 12, 5].map(h => `<i style="height:${h}px"></i>`).join(''), 'wave');
  const home = chatTop() + div('hello', mark(50) + title('想先做哪件事？')) + compose(line(wave() + '按住说话' + wave(), 'hold'), glyph('keyboard', 21));

  add('home', '一句问候，一处落笔', '手写 W 独立成行，问候占据纸面中央。底部把声音与键盘放在拇指够得着的位置。', root(home, 'home'));
  const destinations = [['list-checks','待办'],['calendar-days','日程'],['file-chart-column','报告'],['table-2','数据'],['brain','记忆'],['sliders-horizontal','设置']];
  const drawer = row(line(mark(30) + 'ToWork', 'wordmark'), glyph('square-pen', 20), 'drawerhead') + find('搜索')
    + div('destinations', destinations.map(([name, label]) => line(glyph(name, 18) + label)).join(''))
    + sub('分类', tools(['arrow-down-up', 'folder-plus'])) + line(glyph('folder-open', 17) + '春日书展', 'branch') + line(glyph('folder', 17) + '日常工作', 'branch')
    + sub('最近对话') + row('明天的布展顺序', note('今天'), 'recent current') + row('新书陈列的尺寸', note('昨天'), 'recent') + row('印刷费用整理', note('周三'), 'recent')
    + div('profile', row(line(glyph('plug', 17) + '书店网关'), more()) + row(line(div('initial', '本') + '本机用户' + span('muted', 'Note')), glyph('moon')));
  add('sidebar', '目录与最近读到的地方', '六个入口排成两栏，分类和最近对话各自成段。账户固定在页脚，给会话标题留整行。', root(div('back', home) + div('drawer', drawer), 'overlay drawerWrap'));

  const todoTop = nav('待办', ['columns-3','ellipsis']) + div('intro', row(line(title('今天') + glyph('chevron-down')), note('4 月 9 日　周五')) + note('3 项未完成，1 项已逾期'))
    + sub(link('已逾期'), '1 项') + task('确认书展入口海报尺寸', link('09:00') + '　春日书展') + sub('接下来', '2 项')
    + task('核对首批样书的封面颜色', '14:00　春日书展') + task('给书店发上架清单', '17:30　日常工作');
  const addTask = dock('搜索待办', round('mic', 'soft') + round('plus'));
  add('todos', '先读到今天的第一件事', '把期限改成可展开的页标题，未完成事项紧接日期。月报和固定事项收在清单末尾。', root(todoTop
    + item('已完成 2 项', '', more(), 'fold') + row(stamp('calendar-sync','每月固定事项 2'), stamp('book-open','3 月回顾'), 'crosslinks') + addTask));
  add('category', '把分类与期限写清楚', '标题标明当前分类和未完成数量，期限单独筛选。任务按截止日排，添加时沿用当前分类。', root(
    nav('分类待办', ['columns-3','ellipsis']) + div('intro', row(title('春日书展'), glyph('folder-plus')) + note('4 项未完成'))
    + row(drop('全部子分类'), drop('不限期限'), 'filter') + sub('今天', '4 月 9 日') + task('确认书展入口海报尺寸', link('已逾期　09:00') + '　布展')
    + task('核对首批样书的封面颜色', '14:00　印制') + sub('明天', '4 月 10 日') + task('摆好新书展台', '10:30　布展')
    + task('检查展台照明', '16:00　布展') + item('已完成 3 项', '', more(), 'fold') + addTask));
  add('quick-capture', '听写结束，先看原话', '草稿和识别出的事项上下对读，明确本机保存。语音入口仍可用，有文字时突出「记下」。', sheet(todoTop, '离线快记',
    note('本机保存，不用模型额度。') + div('draft', '明天下午两点，去印厂取样书。' + span('cursor','')) + sub('草稿，尚未保存')
    + line(glyph('calendar-days') + div('', text('去印厂取样书') + note('4 月 10 日　周六　14:00')), 'parsed')
    + row(line(glyph('mic') + '点按录音'), action('记下'), 'footactions')));

  const events = [['09:38','完成','核对到货数量','春日书展'], ['09:28','新建','摆好新书展台','布展', '查看原话'], ['09:21','改期','给书店发上架清单','今天 17:30'], ['09:10','完成','整理新书目录','日常工作'], ['08:55','新建','核对首批样书的封面颜色','印制','来源对话']];
  const timeline = events.map(([time,verb,name,info,source]) => line(span('clock', time) + div('event',
    text(span('verb',verb) + name) + row(note(info), source ? link(source + ' ↗') : '')))).join('');
  add('activity', '同一天的事，连起来读', '按发生时间排成一条纵线，动作和事项紧邻。仅在有原话或对话时给出来源入口。', root(
    nav('活动时间轴', ['download']) + switcher(['按日','按周','按月'], 0) + div('intro', row(title('4 月 9 日'), tools(['chevron-left','chevron-right'])) + note('周五　新建 2 项，完成 2 项'))
    + row(drop('全部分类'), drop('全部活动'), 'filter') + div('events', timeline) + dock('搜索标题、备注或原话')));
  const months = ['4 月 30 日','5 月 31 日','6 月 30 日','7 月 31 日','8 月 31 日','9 月 30 日'];
  add('routines', '从下一次日期读懂周期', '下次日期紧贴事项，展开后顺读六期安排。跳过本期与暂停整组规则分成两个明确动作。', root(
    nav('每月固定事项', ['plus']) + sub('工作', '2 项') + div('period', div('serif', '整理本月销售报表') + note('每月月末，提前 7 天显示') + note('逐期补记，永不结束')
      + row(link('下次　4 月 30 日'), line('近六期' + glyph('chevron-up', 16)), 'viewperiod')
      + div('months', months.map(m => div('', text(m) + note('待到期'))).join('')) + row('跳过本期', line('暂停' + span('', '编辑'), 'tools'), 'periodact'))
    + div('period', div('serif','核对场地费用') + note('每月 15 日，提前 3 天显示') + row('下次　4 月 15 日', drop('近六期'), 'viewperiod'))));
  const tree = [['春日书展',4,75],['布展',3,75,true],['印制',1,75,true],['日常工作',2,75],['阅读',2,50],['旅行',1,75]];
  add('categories', '像目录一样展开层级', '父子关系用短引线和缩进表示。给未完成数和完成率各留一列，进入排序后再显示手柄。', root(
    nav('分类管理', ['arrow-down-up','plus']) + intro('分类', '4 个主分类，2 个子分类') + div('tree', line('分类名') + text('未完成') + text('完成率') + span('', ''))
    + tree.map(([name,total,ratio,child], i) => div('tree entry', line((child ? div('twig') : glyph(i ? 'folder' : 'folder-open', 18)) + name, child ? 'child' : '')
      + text(total) + note(ratio + '%') + glyph('ellipsis', 17))).join('') + item('已归档', '1 个分类', more(), 'fold')));

  const agenda = [['09:00','确认书展入口海报尺寸','已逾期'],['14:00','核对首批样书的封面颜色','春日书展'],['17:30','给书店发上架清单','日常工作']];
  const monthGrid = '一二三四五六日'.split('').map(day => div('weekday', day)).join('') + div('blank').repeat(3)
    + Array.from({length: 30}, (_, i) => div('day', span(`${i === 8 ? 'today ' : ''}${[0,1,4,7,8,9,11,12,14,18,20,21,29].includes(i) ? 'busy' : ''}`, i + 1))).join('');
  add('schedule', '月历下方直接读日程', '日期区单独取宽，让七列同时可见。日程把时间单列出来，逾期和分类跟在事项下方。', root(
    nav('日程', ['list-filter','calendar-days']) + row(line(div('serif','2027 年 4 月') + switcher(['月','周'],0)), tools(['chevron-left','chevron-right']), 'calhead')
    + div('calendar', monthGrid) + row(div('serif','4 月 9 日　周五'), note('3 项未完成'),'datehead')
    + agenda.map(([time,name,info], i) => line(span(i ? 'when' : 'when clay', time) + task(name, i ? info : link(info)), 'appointment')).join('')
    + dock('搜索日程', round('plus'))));

  const books = [['印刷与装订','5 个字段　刚刚',5], ['参展书目','6 个字段　今天',32], ['展台物料','4 个字段　昨天',14], ['场地开支','5 个字段　周三',8], ['新书到货','3 个字段　上周',23]];
  const recordRow = (name, hint, amount, cls = '') => row(div('', text(name) + note(hint)), line(span('amount', amount) + more()), `record ${cls}`);
  add('data', '从表名找到账目', '表名按最近更新时间排序，左侧写明字段和日期，记录数靠右，翻阅时能逐行比较。', root(
    nav('核心数据', ['copy']) + div('intro', row(line(title('全部表') + glyph('chevron-down')), glyph('folder-plus')) + note('5 张表'))
    + sub('最近更新', '记录数') + books.map(([name,hint,count]) => recordRow(name, hint, count + ' 行')).join('') + dock('搜索数据表', round('plus'))));
  const ledger = [['首批样书印制','待付款　刚刚','1,280.00'],['书签打样','已付款　今天','165.00'],['展台立牌','已付款　昨天','360.00'],['布面书套','待付款　周三','680.00'],['海报校色','已付款　周二','75.00']];
  add('data-detail', '一张能对齐金额的账页', '将主要字段作为列头，金额按小数位对齐。状态和更新时间留在次行，拍照与新增分开。', root(
    nav('数据表', ['ellipsis','camera','plus']) + intro('印刷与装订','5 行记录') + sub('项目 / 付款状态', '金额（元）')
    + ledger.map(([name,hint,amount]) => recordRow(name, hint, amount, 'money')).join('') + dock('搜索行', tools(['sliders-horizontal','list-filter','arrow-down-up']))));
  add('data-row', '记录标题本身就能编辑', '名称只出现一次，旁边留修改入口。金额单独成行，其余字段像凭单一样逐项核对。', root(
    nav('记录详情', ['history']) + sub('项目名称 *', glyph('pencil', 16)) + title('首批样书印制')
    + div('voucher', note('金额') + row(div('sum','¥1,280.00'), more())) + item('付款状态','待付款') + item('日期','2027 年 4 月 9 日')
    + div('annotation', row(note('备注'), glyph('pencil', 16)) + para('先印 40 本，纸张选米白色。交货时带上封面校样。')) + note('刚刚更新')));

  const issues = [['3 月 29 日 — 4 月 4 日','完成 11 项，结转 2 项','周报'],['3 月','完成 38 项，结转 3 项','月报'],['3 月 22 日 — 28 日','完成 9 项，结转 1 项','周报'],['3 月 15 日 — 21 日','完成 8 项，结转 2 项','周报']];
  add('reports', '最新一期先给出一句结果', '将进行中的周报排在目录最上方，下面按周期列出已定稿的报告，单独标明总结状态。', root(
    nav('报告', ['plus']) + sub('本周　进行中', link('待总结')) + div('issue', title('4 月 5 日 — 11 日') + para('本周新增 8 项，已完成 6 项。')
      + row(note('到期完成率 80%　4 / 5'), more())) + sub('已定稿', '2027 年')
    + issues.map(([name,hint,label]) => recordRow(name,hint,label)).join('') + div('zone', note('新报告按设备时区统计'))));
  const carry = name => row(text(name), line(link('顺延') + span('muted','放弃'), 'choices'), 'item');
  add('report-detail', '让统计口径跟着结论走', '到期数与期末完成数写进同一句话，结转待办紧随其后。其余统计按行展开，保留导出。', root(
    nav('周报', ['share','ellipsis']) + div('issue', sub('3 月 29 日 — 4 月 4 日','已定稿') + title('本周到期 10 项，<br>期末已完成 8 项。')
      + div('strip', div('filled').repeat(8) + div('').repeat(2)) + row(note('到期完成率 80%'), note('Asia/Shanghai')))
    + sub('结转待办', '2 项') + carry('核对书单定价') + carry('确认展架数量') + sub('本期统计', '较上周')
    + item('共完成 11 项', '增加 2 项', '') + item('新增 12 项', '增加 3 项', '') + div('cta', action('生成 AI 总结'))));
  const memory = (body, source) => div('memory', row(para(body), more()) + note(source));
  add('memory', '像读摘录一样浏览记忆', '正文与来源分行，按类型编排。收件箱独立显示未确认的数量，避免与可用的记忆混读。', root(
    nav('记忆库', ['brain','ellipsis']) + div('intro', row(line(title('全部记忆') + glyph('chevron-down')), note('3 条')))
    + row(stamp('inbox','收件箱'), line(link('2 条待确认') + more()), 'inbox') + sub('事实', '1 条')
    + memory('每周一上午开选书会，周五整理下周的候选书目。','手动添加　4 月 7 日') + sub('偏好', '2 条')
    + memory('周报先写结论，再列协作事项。','来自对话　4 月 6 日') + memory('列出印刷费用时，用元作单位，保留两位小数。','手动添加　4 月 2 日') + dock('搜索记忆', round('plus'))));

  const toggle = on => div(on ? 'toggle on' : 'toggle', div('knob'));
  const group = body => div('group', body);
  const setting = (name,label,value,tail) => item(line(glyph(name,17) + label),value,tail);
  const settings = nav('设置') + find('搜索设置') + div('identity', row(line(div('initial', '本') + '本机用户'), line(note('Note 会员') + more())))
    + sub('助手') + group(setting('plug','模型与额度','书店网关') + setting('sliders-horizontal','助手偏好','已设置'))
    + sub('隐私与权限') + group(setting('pen-line','AI 写入权限','智能确认') + setting('brain','免记忆模式','',toggle(false)))
    + sub('应用') + group(setting('palette','外观','浅色') + setting('zap','快捷唤醒','未设置') + setting('mic','默认输入方式','语音') + setting('bell','提醒设置',''));
  add('settings', '设置从查找到改动', '把搜索放到第一行，常用设置按用途分组。当前值与开关保持可见，无需点进二级页面确认。', root(settings, 'settings'));
  const waveArt = `<svg viewBox="0 0 86 48" preserveAspectRatio="none" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M0 28Q12 18 26 30T62 31T90 33V48H0Z" fill="#6eb4c3" opacity=".20"/><path d="M0 37Q25 46 54 34T89 37V48H0Z" fill="#5099ad" opacity=".27"/></svg>`;
  const skin = (name, content, cls = '') => div(`skin ${cls}`, div('swatch', content) + text(name));
  add('settings-appearance', '直接读一段调好字号的文字', '用短对话预览字号，三种皮肤只展示最能辨认的局部。主题、字号和语言都写明当前选择。', root(
    nav('外观') + div('sample', user('明天上午有什么安排？') + para('上午十点半布置新书展台。') + note('对话预览'))
    + sub('字号') + switcher(['小','标准','大'],1) + sub('主题') + switcher(['跟随系统','浅色','深色'],1)
    + sub('皮肤') + row(skin('暖纸墨迹',mark(26),'chosen') + skin('冬日暖绒','<img src="asset:winter" alt="">' + glyph('snowflake',22)), skin('夏日浪花',waveArt),'skins')
    + item('语言','简体中文')));
  const field = (label, value, side = '', cls = '') => div(`field ${cls}`, note(label) + row(text(value),side));
  add('settings-profile', '改称呼时就能看到问候', '短表单只编辑用户名，输入下方用首页问候展示效果。保存和关闭分开，避免误触。', sheet(settings, '个人资料',
    div('salutation', mark(33) + div('serif','早上好，木棉书店')) + field('用户名', '木棉书店' + span('cursor',''), glyph('circle-x',16)) + action('保存')));
  const kimi = '<img class="kimi" src="asset:kimi" alt="">';
  const account = (logo,name,model,state = '') => div('account', row(line(logo + name), glyph('ellipsis')) + div('model',model) + row(note('服务商控制台查询'),link(state)));
  const models = nav('模型与额度',['plus']) + sub('手动选用') + account(glyph('plug',22),'书店网关','sample-chat','当前使用')
    + sub('其他账户') + account(kimi,'Kimi Code','Kimi K2.8') + group(item('额度用尽时自动换用','',toggle(false))
      + note('当账户额度用尽、限流或密钥失效时，按优先级切换账户。'));
  add('settings-models', '先确认下一条消息发给谁', '账户名称与模型标识各占一行，手选状态用文字标明。自动换用的触发条件跟在开关旁。', root(models, 'accounts'));
  const test = line(glyph('plug',16) + '测试连接', 'test');
  add('settings-model-editor', '连接之前看清服务地区', '先核对服务商和地区，再输入密钥。测试连接与选择模型分开，填齐后才可添加。', sheet(models, '添加模型账户',
    group(setting('plug','服务商','Kimi Code') + item('服务区域','中国')) + field('API Key',span('muted','输入密钥'), glyph('key-round',18))
    + test + field('模型',line(kimi + 'Kimi K2.8'), tools(['download','chevron-right'])) + action('添加账户',true), 'editor'));
  add('settings-model-edit', '把连接地址完整留在纸面上', '常用连接信息纵向排列，长地址独占一行。已保存的密钥只交代保留规则，修改后统一保存。', sheet(models, '编辑模型账户',
    group(item('服务商','OpenAI 兼容接口')) + field('供应商名称','书店网关') + field('接口地址','https://model.example.test/v1')
    + field('API Key', span('muted','已保存，留空保留'), glyph('key-round',18)) + test + field('模型 ID',line(glyph('plug',17) + 'sample-chat'),glyph('download'))
    + action('保存更改'), 'editor'));
  const brief = '先列出今天必须做的事，再列本周其余安排。提到日期时，请注明星期。';
  add('settings-assistant', '给助手留一段可反复修改的话', '长期说明像一段手写便笺。常用词另列，明确每轮发送的内容，以及开启 Agent 后新增的范围。', root(
    nav('助手偏好', round('check')) + sub('长期说明',`${brief.length} / 2,000`) + div('brief',para(brief))
    + sub('常用词','语音词库　2 / 200') + group(item('春日书展','', glyph('x',16)) + item('布面书套','',glyph('x',16)) + item(span('muted','添加常用词'),'',glyph('plus')))
    + div('disclosure', text('发送给模型的内容') + note('每轮发送时间、称呼、长期说明和常用词。') + note('开启 Agent 后，另附分类及最多 12 条进行中待办的标题和截止时间。'))));
  add('settings-quick-assist', '先试一次快问，再选唤醒方式', '把试用入口从播放图标改为有文字的动作，按系统手势、桌面和分享分组说明可用方式。', root(
    nav('快捷唤醒') + div('try',mark(36) + action(line(glyph('play',15) + '试用快问'))) + sub('助手手势') + group(item('设为默认助手','未设置'))
    + note('通过系统助手手势唤起快问。电源键由系统保留。') + sub('桌面') + group(setting('message-circle-plus','添加快问') + setting('mic','添加语音快问') + item('语音快记','添加桌面小组件',''))
    + sub('其他入口') + group(item('控制中心','添加快问磁贴','') + item('选中文字或分享','选择「问 ToWork」','') + item('长按应用图标','快问或语音快问','')), 'assist'));

  // Cut lines follow the curve of a lyre. Strings and tuning pegs share one spacing.
  const strings = Array.from({length: 9}, (_, i) => `<path d="M${29 + 5*i} 21L${36 + i*3.25} 76" stroke-width=".75"/><circle cx="${29 + 5*i}" cy="19" r="1.3" fill="currentColor"/>`).join('');
  const arm = `<path d="M35 79C9 75 8 56 16 42S29 21 17 16C6 12 9 26 15 21C9 24 5 17 10 11C17 3 34 12 31 25C30 33 22 45 22 55Q22 69 39 75Z" fill="var(--face)"/>
    <path d="M32 75C10 65 20 47 25 37S32 15 20 11M26 71Q6 62 21 37Q31 22 23 16M14 15Q9 19 15 20" stroke-width=".75"/>`;
  const lyre = `<svg width="84" height="86" viewBox="0 0 94 96" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
    <path d="M22 19Q47 16 72 19L72 22Q47 20 22 22Z" fill="var(--face)"/>${strings}${arm}<g transform="translate(94 0) scale(-1 1)">${arm}</g>
    <path d="M21 71Q47 78 73 71Q69 86 47 85Q25 86 21 71Z" fill="var(--face)"/><path d="M24 75Q47 82 70 75M30 80Q47 85 64 80M32 85H62L65 88H29Z" stroke-width=".9"/></svg>`;
  const plans = [['Note','Free','100','当前'],['Prelude','Beta','500',''],['Sonata','Pro','3,000','已选'],['Symphony','Max','10,000','']];
  const planRows = plans.map(([name,tier,credits,state],i) => row(line(div('planname',name) + note(tier)), line(span('choice',state) + span('credits',credits + ' 点')), 'plan' + (i === 2 ? ' selected' : ''))).join('');
  const rate = (period,amount,chosen = false) => div('rate' + (chosen ? ' rateOn' : ''), row(div('radio'),text(period)) + div('price', `¥${amount}`));
  add('membership', '四档同页，分清当前与预选', '月付和年付并排显示，方案按每月积分对照。当前 Note 与预选 Sonata 各有文字标记。', sheet(settings, 'ToWork 会员',
    div('offer', row(div('',line(title('Sonata') + note('Pro')) + text('每月 3,000 点')),lyre,'sonata') + row(rate('月付',38,true),rate('年付',380),'rates') + action('切换为 Sonata'))
    + sub('方案对照','每月积分') + div('plans',planRows) + div('demo',note('方案切换仅供本次演示，不会扣费。')), 'membership'));
  add('settings-update', '版本号只印一次', '把当前版本与检查结果放在一起，更新内容按改动分段。旧版本按日期折叠，随时可查。', root(
    nav('检查更新',['refresh-cw']) + div('release',line(mark(34) + title('ToWork 1.3.2')) + row(note('构建 28　2026 年 12 月 28 日'),link('已是最新版本')))
    + div('article',div('serif','更轻的首页和输入栏') + para('短消息在一行里写完。写得多了，输入框会自动展开，最多显示四行。')
      + para('点加号添加附件，长按加号直接切换模型。') + div('serif','首页问候') + para('首页只留手写 W 和一句问候，提示随文字收起。'))
    + sub('历史版本') + item('1.3.0','2026 年 12 月 27 日') + item('1.2.1 P3','2026 年 11 月 20 日')));

  const exchange = chatTop(true) + user('明天怎么安排布展？下午两点要去印厂取样书，帮我记一下。')
    + para('先把展台搭好，取回样书就能直接上架。') + div('sequence', [['10:30','摆好新书展台'],['14:00','去印厂取样书'],['16:00','上架后检查照明']].map(([time,event]) => line(span('when',time) + event)).join(''));
  const draftBar = div('longform',text('再把书签和海报分开放，明天上午带上展台用的夹子。' + span('cursor','')) + row(line(glyph('plus',21) + drop('书店网关')), round('arrow-up','send')));
  add('conversation', '正文给建议，提案只做确认', '助手正文直接排进纸面，时间和安排对齐。仅将准备写入的待办单独框出，保留拒绝入口。', root(
    exchange + div('approval',row(note('新增待办'),link('待确认 1 项')) + div('serif','去印厂取样书') + note('4 月 10 日　周六　14:00')
      + row(glyph('copy',16),line('拒绝' + action('确认')),'ask')) + compose(span('muted','继续提问'),round('audio-lines')), 'reader'));
  add('composer', '保留草稿，再选模型或附件', '多行草稿把工具移到下一行。加号展开后，先核对当前模型，再选择拍照、相册或文件。', sheet(
    chatTop(true) + user('明天布展要准备什么？') + para('先备好样书、展架和价签。海报可以卷起来，用纸筒装好。') + draftBar,
    '附件和模型', group(row(line(glyph('plug') + div('',text('书店网关') + note('sample-chat'))), glyph('chevrons-up-down'), 'accountpick'))
    + group(setting('camera','拍照') + setting('image','选择照片') + setting('file-text','文本文件')), 'attachments'));
  const pending = (type,when,content,quote) => div('pending',row(line(glyph('square',16) + type),note(when)) + para(content)
    + div('quote',note(quote) + stamp('message-square','查看来源对话')) + row('编辑',line(span('muted','丢弃') + action('确认'), 'choices'), 'review'));
  add('memory-inbox', '把要记住的话和出处放在一起', '待确认内容下保留原话与来源，确认前写明使用范围。单条编辑、确认和丢弃不与批量选择混用。', root(
    nav('记忆收件箱',link('全选')) + intro('2 条待确认','确认后，搜索和对话才能使用这些记忆。')
    + pending('偏好','今天 09:35','列出布展计划时，按时间先后排序。','“以后把布展的事按时间顺序列给我。”')
    + pending('事实','昨天 16:45','展台的书签放在收银台左侧。','“书签一直放在收银台左边。”') + dock('搜索待确认记忆')));

  return `
/* Shared type and controls */
.vC .edition{--thin:1px solid var(--line);--blue:color-mix(in srgb,#3279c8 78%,var(--ink));--lift:0 4px 16px #1f18110d,0 1px 4px #1f181105;min-height:714px;position:relative;display:flex;flex-direction:column;padding:0 21px 12px;background:var(--paper);color:var(--ink);font:15px/1.5 system-ui,sans-serif;font-variant-numeric:tabular-nums}
.vC .edition *{min-width:0}
.vC .row,.vC .inline{display:flex;align-items:center;gap:9px}
.vC .row{justify-content:space-between}
.vC .tools{gap:21px}
.vC .glyph,.vC .round,.vC .orb,.vC .check,.vC .action,.vC .initial{display:inline-flex;align-items:center;justify-content:center;flex:none}
.vC .glyph{line-height:1}
.vC .nav,.vC .cap{position:relative;justify-content:flex-end;min-height:57px;font-weight:550;font-size:16px}
.vC .navname,.vC .cap{justify-content:center}
.vC .navname{position:absolute;inset:0}
.vC .navname>.glyph,.vC .cap>.glyph,.vC .orb,.vC .nav>.tools:not(:empty){height:37px;min-width:37px;background:var(--face);border-radius:30px;box-shadow:var(--lift)}
.vC .navname>.glyph,.vC .cap>.glyph{position:absolute;left:-5px}
.vC .nav>.tools:not(:empty){padding:0 10px;margin-right:-5px;gap:17px}
.vC .nav>.round{width:36px;height:36px}
.vC .note,.vC .muted,.vC .stamp,.vC .sub,.vC .verb,.vC .clock{font-size:13.5px;font-weight:400;line-height:1.48;color:var(--muted)}
.vC .clay{color:var(--clay)}
.vC .title,.vC .serif,.vC .prose,.vC .model,.vC .wordmark,.vC .sum,.vC .planname{font-family:var(--serif);font-weight:500}
.vC .title{font-size:29px;letter-spacing:-.8px;line-height:1.4}
.vC .serif{font-size:21px;line-height:1.5;letter-spacing:-.25px}
.vC .prose{font-size:17px;line-height:1.68;font-weight:400;text-wrap:pretty;line-break:strict}
.vC .text{font-size:15px;line-height:1.48}
.vC .intro{padding:19px 0 16px}
.vC .intro>.note,.vC .serif+.note,.vC .text+.note{margin-top:4px}
.vC .sub{padding:18px 0 9px;min-height:46px;font-weight:500}
.vC .item{min-height:55px;border-bottom:var(--thin)}
.vC .item>.inline>.glyph,.vC .record>.inline>.glyph,.vC .memory .glyph{color:var(--muted)}
.vC .fold{color:var(--muted);margin-top:11px}
.vC .filter{height:43px;border-bottom:var(--thin);font-size:14px}
.vC .drop{gap:5px}
.vC .drop .glyph{color:var(--muted)}
.vC .switcher{display:flex;align-items:center;gap:2px;padding:3px;background:var(--soft);border-radius:24px;font-size:14px;line-height:33px;color:var(--muted);text-align:center}
.vC .switcher>*{flex:1;border-radius:20px}
.vC .picked{background:var(--face);box-shadow:0 1px 4px #26190b12;color:var(--ink);font-weight:550}
.vC .round,.vC .initial{width:44px;height:44px;border-radius:50%}
.vC .solid,.vC .action,.vC .checked,.vC .today{background:var(--ink);color:var(--reverse)}
.vC .soft,.vC .initial,.vC .quiet{background:var(--soft);color:var(--muted)}
.vC .action{display:flex;min-height:44px;border-radius:25px;padding:7px 23px;font-weight:550;font-size:15px}
.vC .action.quiet{color:var(--muted);background:var(--soft);border:var(--thin)}
.vC .dock{margin:auto -5px 0;padding:11px 0 2px;gap:10px;min-height:61px}
.vC .find{background:var(--face);border:var(--thin);border-radius:25px;box-shadow:var(--lift);padding:0 14px;height:44px;flex:1 0 auto;font-size:14px;color:var(--muted)}
.vC .dock .tools{padding:0 5px 0 7px}
.vC .overlay{padding:0;justify-content:flex-end;isolation:isolate}
.vC .back{position:absolute;inset:0;overflow:hidden;padding:0 21px;z-index:-1}
.vC .back::after{content:"";position:absolute;inset:0;background:#17171340}
.vC .sheet{padding:6px 21px 17px;background:var(--paper);border-radius:28px 28px 0 0;box-shadow:0 -5px 28px #17130e09}
.vC .grip{width:31px;height:4px;background:var(--muted);opacity:.44;border-radius:5px;margin:auto}
.vC .cap{min-height:53px;margin-bottom:9px}
.vC .group{padding:0 14px;border-radius:19px;background:var(--soft)}
.vC .group .item{min-height:48px}
.vC .group .item:last-child{border-bottom:0}
.vC .group>.note:last-child{padding:11px 0 14px}
.vC .group+.note{padding:8px 9px 0}
.vC .toggle{display:flex;align-items:center;width:42px;padding:2px;border-radius:20px;background:color-mix(in srgb,var(--muted) 38%,var(--soft))}
.vC .knob{background:white;border-radius:50%;width:21px;height:21px;box-shadow:0 1px 4px #14140c16}
.vC .on{background:var(--blue);justify-content:flex-end}

/* A cover, a contents page and an open daybook */
.vC .chatTop{height:62px;margin:0 -4px}
.vC .orb{padding:0 10px}
.vC .orb .tools{gap:18px}
.vC .hello{margin:auto;text-align:center;padding-bottom:35px}
.vC .hello .title{font-size:26px;margin-top:10px;letter-spacing:0}
.vC .compose,.vC .longform{background:var(--face);border:var(--thin);box-shadow:0 5px 24px #211c1410;border-radius:25px;padding:8px 15px;margin:0 -6px;min-height:55px;gap:12px}
.vC .compose .input{flex:1}
.vC .hold{justify-content:center;font-weight:550;gap:12px}
.vC .wave{gap:2px;opacity:.56}
.vC .wave i{width:2px;background:var(--muted);border-radius:2px}
.vC .wave:last-child{transform:scaleX(-1)}
.vC .drawer{display:flex;flex-direction:column;min-height:714px;width:303px;background:var(--paper);padding:10px 20px}
.vC .drawerhead{height:52px}
.vC .wordmark{font-size:23px;letter-spacing:-.6px}
.vC .drawer .find,.vC .settings .find{flex:none;margin:6px 0 9px;box-shadow:none;background:var(--soft);border:0}
.vC .destinations{display:grid;grid-template-columns:1fr 1fr;padding:5px 0 12px;border-bottom:var(--thin)}
.vC .destinations>.inline{height:41px;gap:13px}
.vC .branch,.vC .recent{height:39px}
.vC .recent{font-size:14px}
.vC .current{margin:0 -10px;padding:0 10px;background:var(--soft);border-radius:12px}
.vC .profile{margin-top:auto;border-top:var(--thin);font-size:14px;padding-top:4px}
.vC .profile>.row{min-height:45px}
.vC .initial{width:34px;height:34px}
.vC .drawerWrap{overflow:hidden}
.vC .drawerWrap .back{display:flex;flex-direction:column;padding-bottom:12px;left:303px;width:360px;border-radius:28px 0 0 28px;box-shadow:-2px 0 15px #251b1315;z-index:1}
.vC .drawerWrap .back::after{background:color-mix(in srgb,var(--paper) 42%,transparent)}
.vC .check{height:20px;width:20px;border-radius:50%;border:1.4px solid var(--muted)}
.vC .task{min-height:68px;padding:8px 0;border-bottom:var(--thin)}
.vC .task>.inline{gap:14px}
.vC .taskcopy .text{font-size:16px;font-weight:500}
.vC .crosslinks{padding:26px 0}
.vC .draft,.vC .brief{background:var(--face);border:var(--thin);border-radius:16px;margin-top:12px;padding:16px;min-height:108px;font-size:18px;line-height:1.6}
.vC .cursor{display:inline-block;width:1.5px;height:1.1em;vertical-align:-.17em;background:var(--clay)}
.vC .parsed{padding:12px 0 19px;gap:14px}
.vC .footactions{border-top:var(--thin);padding-top:16px}
.vC .footactions .action{min-width:112px}
.vC .events{padding-top:16px}
.vC .events>.inline{align-items:flex-start;gap:14px}
.vC .clock{width:42px;flex:none;padding-top:2px}
.vC .event{position:relative;border-left:var(--thin);min-height:70px;padding:0 0 9px 18px;flex:1}
.vC .event::before{content:"";position:absolute;left:-4.5px;top:8px;width:8px;height:8px;background:var(--muted);border-radius:50%;box-shadow:0 0 0 4px var(--paper)}
.vC .events>.inline:first-child .event::before{background:var(--clay)}
.vC .events>.inline:last-child .event{border-color:transparent}
.vC .event .row{font-size:12px;margin-top:4px}
.vC .verb{margin-right:9px}
.vC .period{padding:15px 0 20px;border-top:var(--thin)}
.vC .viewperiod{padding:22px 0 10px;font-size:14px;font-weight:500}
.vC .months{display:grid;grid-template-columns:repeat(3,1fr);border-radius:15px;overflow:hidden;background:var(--soft);text-align:center;padding:6px}
.vC .months>div{padding:8px 0}
.vC .months .text,.vC .periodact{font-size:14px}
.vC .periodact{padding:20px 1px 5px}
.vC .tree{display:grid;grid-template-columns:minmax(0,1fr) 53px 61px 36px;color:var(--muted);font-size:13px;align-items:center;text-align:right;min-height:40px}
.vC .tree .text{font-size:inherit}
.vC .tree.entry{border-top:var(--thin);font-size:15px;min-height:58px;color:var(--ink)}
.vC .tree>.glyph{justify-self:end}
.vC .child{padding-left:13px}
.vC .twig{height:12px;width:10px;border-left:var(--thin);border-bottom:var(--thin);margin:0 0 8px 0}
.vC .calhead{height:63px}
.vC .calhead .switcher{width:79px;font-size:13px;line-height:27px}
.vC .calendar{margin:0 -10px;display:grid;grid-template-columns:repeat(7,1fr);text-align:center}
.vC .weekday{font-size:12px;color:var(--muted);height:26px}
.vC .day{height:44px}
.vC .day span{display:inline-block;position:relative;width:32px;line-height:32px;border-radius:50%}
.vC .busy::after{position:absolute;content:"";left:14px;bottom:-3px;width:4px;height:4px;background:var(--clay);border-radius:50%}
.vC .day .today::after{bottom:2px;background:var(--reverse)}
.vC .datehead{border-top:var(--thin);margin-top:10px;padding:15px 0 5px}
.vC .appointment{gap:15px}
.vC .when{font-size:14px;width:43px;font-weight:500}
.vC .appointment .task{flex:1;min-height:63px}
.vC .appointment .task>.inline{gap:10px}
.vC .appointment .text{font-size:15px}

/* Aligned ledger values, cover lines and report notes */
.vC .record{border-top:var(--thin);min-height:78px}
.vC .record .text{font-size:16px;font-weight:500}
.vC .amount{font-size:14px}
.vC .money .amount{font-size:17px;font-weight:550;letter-spacing:-.25px}
.vC .voucher{border-block:var(--thin);padding:19px 0 24px;margin-top:29px}
.vC .sum{font-size:39px;line-height:1.34;letter-spacing:-.9px}
.vC .annotation{padding:23px 0 32px}
.vC .annotation .prose{margin-top:10px}
.vC .issue{padding:8px 0 18px;border-bottom:var(--thin)}
.vC .issue .prose{margin:8px 0 12px}
.vC .issue .title{font-size:27px;line-height:1.45;letter-spacing:-.5px}
.vC .zone{margin-top:auto;padding-bottom:8px}
.vC .strip{display:flex;gap:4px;margin:19px 0 13px}
.vC .strip>div{height:6px;flex:1;border-radius:3px;background:var(--line)}
.vC .strip .filled{background:var(--ink)}
.vC .choices{gap:22px;font-size:14px}
.vC .cta{margin-top:auto;padding:20px 0 3px}
.vC .inbox{padding:12px 14px;background:var(--soft);border-radius:15px;font-size:13px}
.vC .inbox .stamp{font-size:15px;color:var(--ink)}
.vC .memory{border-bottom:var(--thin);padding:9px 0 15px}
.vC .memory .note{margin-top:6px}
.vC .memory .prose{max-width:280px}
.vC .pending{padding:15px 0;border-top:var(--thin)}
.vC .pending>.row:first-child{font-size:13px;color:var(--muted)}
.vC .pending .prose{margin:9px 0}
.vC .quote{border-left:2px solid var(--line);padding:2px 0 2px 12px}
.vC .quote .stamp{margin-top:6px;color:var(--ink);gap:6px}
.vC .review,.vC .ask{padding-top:12px;font-size:14px}
.vC .review .action,.vC .ask .action{min-height:36px;padding:6px 20px;font-size:14px}
.vC .pending .choices{gap:16px}

/* Settings and short editors */
.vC .identity{padding:12px 5px;border-bottom:var(--thin)}
.vC .settings>.sub,.vC .assist>.sub{padding-left:10px}
.vC .settings .group .item{min-height:46px}
.vC .sample{margin:16px 0 6px;border:var(--thin);padding:17px 15px;border-radius:18px}
.vC .sample .prose{margin:14px 0 20px}
.vC .sample .note{text-align:center;font-size:12px}
.vC .skins{gap:10px;padding-bottom:22px}
.vC .skin{flex:1;text-align:center}
.vC .skin .text{font-size:13px;margin-top:7px}
.vC .swatch{height:63px;overflow:hidden;position:relative;display:grid;place-items:center;border:var(--thin);border-radius:13px;background:var(--face)}
.vC .swatch img,.vC .swatch>svg[viewBox="0 0 86 48"]{position:absolute;width:100%;height:100%;object-fit:cover;bottom:0}
.vC .swatch .glyph{position:relative;color:#827c73}
.vC .chosen .swatch{outline:1.6px solid var(--clay);outline-offset:1px}
.vC .salutation{display:flex;flex-direction:column;align-items:center;gap:10px;padding:20px 0 32px}
.vC .field{background:var(--face);padding:10px 14px;margin:14px 0;border-radius:16px;border:var(--thin)}
.vC .field .row{margin-top:4px;min-height:25px}
.vC .field .muted{font-size:15px}
.vC .field .glyph{color:var(--muted)}
.vC .test{margin:-1px 2px 2px;justify-content:flex-end;color:var(--clay);font-size:14px}
.vC .editor>.action{margin-top:22px}
.vC .account{padding:18px 0 24px;border-top:var(--thin)}
.vC .account>.row:first-child{font-weight:550}
.vC .account>.row:last-child{font-size:13px}
.vC .model{font-size:24px;line-height:1.5;margin:9px 0 12px;overflow-wrap:anywhere}
.vC .kimi{width:19px;height:19px;object-fit:contain;background:#fff;border-radius:4px}
.vC .accounts .group{margin-top:24px}
.vC .brief{min-height:145px;margin:0;padding:13px 16px}
.vC .disclosure{margin-top:26px;border-top:var(--thin);padding-top:19px}
.vC .disclosure .note{margin-top:8px}
.vC .try{display:flex;flex-direction:column;align-items:center;gap:16px;padding:15px 0 7px}
.vC .try>.action{min-width:166px}
.vC .release{padding:27px 0 23px;border-bottom:var(--thin)}
.vC .release .row{margin-top:13px;font-size:13px}
.vC .article{padding:26px 0 0}
.vC .article .prose{margin:8px 0 12px}
.vC .article .prose+.serif{margin-top:22px}

/* The selected plan remains separate from the active subscription. */
.vC .membership{padding:8px 16px 16px}
.vC .membership .cap{font:500 25px/1.35 var(--serif);height:72px;margin-bottom:7px}
.vC .membership .cap>.glyph{left:1px;top:10px}
.vC .offer{border:var(--thin);border-radius:20px;background:var(--face);padding:13px 15px 16px}
.vC .sonata{padding:0 2px 10px}
.vC .sonata>.inline{gap:12px}
.vC .sonata>svg{color:var(--clay)}
.vC .sonata .title{font-size:34px;line-height:1.32;letter-spacing:-1.1px}
.vC .sonata .note{align-self:flex-start;margin-top:7px}
.vC .sonata .text{font-size:14px}
.vC .rates{gap:9px;margin:4px 0 14px}
.vC .rate{flex:1;border:var(--thin);border-radius:14px;padding:11px 13px}
.vC .rate .text{font-size:13px}
.vC .rateOn{background:color-mix(in srgb,var(--blue) 11%,var(--face));border-color:color-mix(in srgb,var(--blue) 40%,var(--line))}
.vC .radio{width:16px;height:16px;border-radius:50%;border:1px solid color-mix(in srgb,var(--muted) 42%,var(--face));background:var(--face)}
.vC .rateOn .radio{border:5px solid var(--blue)}
.vC .price{font-size:21px;line-height:1.35;font-weight:600;margin-top:6px}
.vC .membership>.sub{margin:3px 8px 1px}
.vC .plan{height:46px;border-bottom:var(--thin);padding:0 9px}
.vC .planname{font-size:17px}
.vC .choice{font-size:12px;color:var(--muted)}
.vC .credits{min-width:80px;text-align:right;font-size:14px}
.vC .plan.selected{background:var(--soft);border-radius:10px;border-bottom-color:transparent}
.vC .plan.selected .choice{color:var(--blue)}
.vC .demo{text-align:center;padding:17px 0 0}
.vC .demo .note{font-size:13px}

/* Conversation and attachment sheet */
.vC .user{padding:10px 14px;width:fit-content;max-width:86%;margin-left:auto;background:var(--soft);border-radius:18px;line-height:1.55}
.vC .chatTop+.user{margin-top:10px;margin-bottom:21px}
.vC .sequence{margin:11px 0 19px}
.vC .sequence>.inline{height:36px;gap:14px;font-size:16px;font-family:var(--serif)}
.vC .sequence .when{font-family:system-ui,sans-serif;font-size:13px;color:var(--muted)}
.vC .approval{border:var(--thin);border-radius:18px;padding:12px 15px 13px;background:var(--face)}
.vC .approval>.row:first-child{font-size:13px}
.vC .approval .serif{margin-top:13px;font-size:19px}
.vC .approval .ask>.inline{gap:23px}
.vC .reader .compose{margin-top:auto;padding:6px 8px 6px 14px}
.vC .compose .muted{font-size:15px}
.vC .compose .round,.vC .longform .round{height:36px;width:36px}
.vC .longform{padding:11px 13px;margin-top:22px}
.vC .longform>.row{margin-top:9px}
.vC .longform .drop{font-size:12px;border-radius:20px;background:var(--soft);padding:5px 10px}
.vC .send{background:var(--clay);color:white}
.vC .attachments .group{margin-top:13px}
.vC .attachments .item{min-height:52px}
.vC .accountpick{padding:12px 0}
`;
});
