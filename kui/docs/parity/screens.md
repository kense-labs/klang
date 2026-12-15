# 业务页面逐项核对

## kanban

- [原版看板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kanban.rs#L2630-L3221) · [问题详情](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kanban.rs#L3222-L3657) · [创建弹窗](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kanban.rs#L4525-L5246) · [移动和筛选](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kanban.rs#L5601-L5682)
- [K 看板](../../registry/components/kanban.k) · [共享工作区](../../registry/components/app_shell.k) · [弹层绘制与命中顺序](../../registry/engine/layout.k) · [交互测试](../../tests/kanban_test.k)

### 布局

1152 × 760 时，工作区侧栏宽 272，内容从 (272, 8) 开始。列顶在 y = 95，首卡约 (286, 134)，高 110。看板显示单行标题、两行描述和状态计数。列表显示问题编号、负责人和分组标题。详情内宽超过或等于 860 时，右侧属性宽 288，和正文间隔 40。

390 × 760 时，侧栏收为抽屉。两列从 x = 17 和 201 开始，列宽 176，首卡在 y = 164。属性移到编辑器上方，创建窗口的属性排在输入区下方。窄屏省略创建快捷键提示、缩短面包屑，避免遮挡操作按钮和编号。中文优先级列名随语言切换。保留 K 版 8 像素矩形圆角，字体、图标和侧栏底部卡片间距与原版仍有细微差异。

### 交互和动效

- 桌面浏览器把第一张卡拖到完成列第二位。完成数从 2 变 3，详情显示 Fixed 和移动记录。按下后位移恰为 5 像素仍处在点击状态，超过后显示蓝色插入线和 40% 不透明度。返回未完成列时状态变为进行中。同列调整顺序不会新增跨列活动。
- 预览接口对照组合筛选和排序。待评审筛选有 4 条，继续搜索 Billing 后只剩 NOR-150。用 N 创建中文任务，Ctrl+Enter 提交，用 V 切到列表再进入详情。看板、列表和详情共用一份数据。筛选和排序菜单采用 180 毫秒进入、120 毫秒退出，创建窗口采用 220 和 150 毫秒。
- 手机浏览器在创建窗口输入 qa，打开嵌套的优先级菜单，选择中优先级。提交后 NOR-153 出现在这一列最上方，列计数从 3 变 4。直接输入并提交子任务 ab，勾选后进度由 0/1 变成 1/1。滚动至底部，Ctrl+Enter 添加本地评论 ok，活动记录随即更新。切到列表后可以看到新任务。
- K 测试包含实际指针事件、菜单遮挡、编辑器首帧焦点、进度弹簧中间值、重复创建、删除后编号和关联数据、搜索与空态恢复。附件按原版示例计数并记录活动，没有访问用户文件。

- 另在 1130 × 810 的中文版网站切换到手机预览，打开首张卡片 NOR-142，核对窄屏属性面板位于标题和正文之前。

### 边界

默认数据使用四列、五个负责人、六个标签和四个项目。已测试 with_columns 自定义 1 至 24 列，重新排序后任务跟随列 ID，移除原列的任务转到首列。with_cards 使用当前列下标。每个实例可保存 128 个任务、192 个子任务和最近 384 条活动。每个编辑框最多输入 256 个 UTF-8 字节。预览按会话隔离，重播会重置示例。外部服务持久化不在示例内。

## workflow-builder

- [原版节点与执行路径](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/workflow_builder.rs#L4853-L5077) · [画布](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/workflow_builder.rs#L3608-L4695) · [检查器和抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/workflow_builder.rs#L2271-L3607)
- [K 编排器](../../registry/components/workflow_builder.k) · [K 工作区](../../registry/components/app_shell.k) · [K 测试](../../tests/workflow_test.k)

### 布局

1152 × 760 下两版首个节点约 (675, 85)，256 × 103，缩放 94%。左侧栏宽 272。浮动节点库约 (283, 63)，216 × 678。首帧没有选中节点。点选后，320 宽的检查器覆盖右边画布，不会重新排列节点。390 × 760 下节点库左上角为 (17, 357)，356 × 340。与原版一样，初始视口仍沿用宽画布坐标，大部分节点在右侧屏外。实测关闭节点库、点击适应画布、打开 390 高的底部检查器。适应画布最低 55%，小屏仍需平移查看两侧卡片。

### 动效和交互

- 浏览器中将 Classify customer 改名为 Growth check，选择 GPT-4o，增加 Billing API 工具。关闭面板后拖动约 (−116, 42)，卡片保持新名称和 3 tools，两条曲线同步移动。K 测试覆盖 4 像素拖动阈值、Alt 加方向键、批注解决、搜索插入、中文改名及重新打开。
- 分别查看原版与 K 版抽屉打开时的进度条、运行中标签和完成记录。每 560 毫秒推进一步，入边亮段沿三次贝塞尔曲线移动。首轮显示 Test run #104，5 个步骤合计 932 毫秒、21 个额度。实测在告警中点开 Document upload 并选择 S3 Uploads，唯一告警消失。这里只更新本地样例，不会连接云平台。
- 测试读取 2.799 秒和 2.801 秒的状态。减少动效直接生成记录。禁用 n4 后跳过它但保留后续连线，移除 YES 边后走 NO 路径。循环图只访问每个节点一次。核对 18 个模板、删除后的端点重排、无效连线拒绝、5 个页签切换和重新运行。
- 对照 [Rust 图标算法](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/pro_icons.rs#L655-L683) 修正了 [K 像素头像](../../registry/primitives/pro_icons.k) 的 UTF-16 计算。测试含中文、表情和空名称。运行中头像使用原版的 1.1 秒边框和 1.2 秒点阵周期。

### 边界

每实例最多 64 个节点、128 条连线、32 条批注和最近 12 次运行。编辑框保存 256 个 UTF-8 字节。与原版相同，执行路径最多访问 32 个节点。K 的连线端点使用节点下标。缩小后卡片高度不足 82 像素时隐藏底部表达式，避免文字挤压。插入菜单约束在可见区域。主题、字体、圆角和个别间距仍有细微差别。

## agent-activity

- [Rust 查询与事件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_activity.rs#L267-L335) · [撤销与键盘导航](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_activity.rs#L740-L1022) · [列表](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_activity.rs#L1023-L1505) · [详情](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_activity.rs#L1890-L2517) · [右侧栏](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell.rs#L2638-L2748) · [K 页面](../../registry/components/agent_activity.k) · [五组测试](../../tests/activity_test.k)
- 在两版浏览器里对照 1280 × 760 的内容区域，导航宽 272，列表可用宽 642，详情栏占 360，两个日期条的顶边是 67 和 465，首行顶边是 103。390 宽隐藏两侧栏，列表可用宽 372，第二组的顶边是 516。原版在视口宽度低于 860 时隐藏详情，列表宽度低于 720 时隐藏计数，低于 560 时折行、折叠搜索框。测试覆盖 859 和 860 两侧。右侧拖动从 920 到 846，松手后宽度 434。关闭过渡按 260 毫秒弹簧取样。
- 原版和 K 版手机端均搜索 #482，命中唯一一条记录。K 版浏览器点击撤销、切换已撤销、清除搜索，今天和昨天各保留一条。桌面点击第一行再按 J 和回车打开 Stripe 退款，显示不可撤销原因。选择 Google Drive 后展开原始七行预览，单独滚动详情到底部可见第七行和撤销按钮。鼠标选中、键盘焦点和已展开的预览分别按记录 ID 保存。
- 测试复核筛选计数 9、4、5、1，自动执行下搜索 Billing webhooks 命中 a2、a3、a4。划线用时 520 毫秒，淡化从第 220 毫秒开始，标签从第 320 毫秒开始，900 毫秒清理动画。测试覆盖 200 和 440 毫秒、减少动态效果、重复撤销、宿主回滚、任务与权限事件、替换记录和空状态。默认内容沿用 Rust 的英文样本，界面支持中英切换。K 使用 32 个应用、128 条记录和每条 16 项明细的上限。字体度量、图标和少数说明文字的折行有差异。撤销和导航发出宿主事件，示例没有连接真实第三方服务。

## inbox

- [Rust 待办顺序](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/inbox.rs#L332-L419) · [操作和编辑器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/inbox.rs#L796-L1267) · [决策详情](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/inbox.rs#L1947-L2570) · [折叠动画](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/pro_chrome.rs#L2150-L2208) · [任务与文件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/inbox.rs#L2802-L4052) · [K 实现](../../registry/components/inbox.k) · [七组测试](../../tests/inbox_test.k)
- 对照两版 1440 × 760 的英文深色视图。左侧导航宽 272，列表从 x=273 开始，宽 320。详情从 x=593 开始，首张卡片位于 (629, 273)，为 414 × 280。检查器从 x=1088 开始，内容面板宽 344。初始显示任务、设计文档、压测表格三个标签。390 像素宽时列表与详情分屏，点开追问后选择第一条建议，答复框填入该建议，发送按钮启用。K 在窄屏为侧栏按钮留出标题和返回的间距，避免原版按钮重叠。
- 选项使用同一个 240 毫秒弹簧相向展开与收起。曾观察到展开中连续点击会错过发送按钮，原因是收起用时不同且重复缓动。修正后，初始 146 和 60 像素的两行交换高度。测试在 60 毫秒读取中间帧，每隔 16 毫秒测一次发送按钮，连续 8 帧偏移低于 1 像素。浏览器连续点击 (732, 458) 与 (1017, 584)，收到 SQS 的回执，待处理数从 5 降到 4，下一条展示三种布局。
- 验证键盘选择、推迟、批准和拒绝、回复时屏蔽快捷键、中文输入、Shift+回车换行、空答复拦截、清空后撤回。提交依次发出 Decide、Select。切换任务后原 CSV 仍可打开，点 C2 读到 29ms，数字计数 6，合计 53635。测试覆盖同时打开四个标签、勾选文档清单后返回任务、关闭最后一个标签、排序及不区分大小写过滤文件。示例由本地事件驱动，未发送邮件或接入外部文件服务。
- 上限为 32 条待办、16 个任务、16 个产物和 20 个面板标签。示例正文沿用原始样本，浏览器字体、截断位置和输入框占位文字与 WASM 版存在细微差异。矩形控件沿用 K 版圆角约定。

## agent-inbox

- [Rust 跨列移动](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox.rs#L238-L314) · [默认数据](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox.rs#L338-L511) · [操作与时钟](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox.rs#L640-L850) · [任务卡片](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox.rs#L852-L1379) · [筛选器和分组](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox.rs#L1477-L1945) · [K 实现](../../registry/components/agent_inbox.k) · [三组测试](../../tests/agent_inbox_test.k)
- 分别在原版和 K 版浏览器检查 960 × 760 的深色视图。修正预览容器垂直居中造成的 62 像素偏差，三列左边缘分别在 44、337、631，列顶边为 102，卡片顶边为 144。首张展开卡片底边原版 467，K 版 463。字体度量、步骤换行和末步圆点的颜色仍有差异。默认看板仅在选择全部且可用宽度至少 620 时出现。619 宽退回列表，恢复宽度后保留原视图选择。
- 使用稳定任务键测量卡片相对列容器的坐标，换组后从旧位置滑到新位置，单轴限制在 420 像素内。测试采样 80 毫秒与 410 毫秒，确认 320 毫秒过渡中间位置在两列之间。展开使用 240 毫秒弹簧，计数滚动 280 毫秒。运行中与待确认任务按各自起点计时，重试归零，减少动态效果时按样本基础时长显示。
- 浏览器批准首条演示任务后从 2、2、1 变为 1、3、1，运行中新增批准记录。点完成后变为 1、2、2，切换到 390 × 1200，新增任务后筛选运行中，三项中第一项为 Audit dependency advisories。测试覆盖拒绝、重试、完成、归档与恢复、Esc 收起、连续加入七个任务及第十二项的独立状态。最多保存 64 项和最近 512 步，默认新增轮换使用三套本地样本。宿主读取 event 和 target() 处理操作，示例不连接后台作业系统。

## agent-inbox-board

- [Rust 过滤和状态转移](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox_board.rs#L158-L259) · [新建任务](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox_board.rs#L631-L677) · [键盘和状态动画](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox_board.rs#L768-L974) · [卡片与列表](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox_board.rs#L1375-L1865) · [筛选与弹窗](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox_board.rs#L1867-L2220) · [右栏](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_inbox_board.rs#L2350-L2754) · [K 实现](../../registry/components/agent_inbox_board.k) · [六组测试](../../tests/board_screen_test.k)
- 1280 宽的深色页面中，两版首张任务卡都从 (289, 97) 开始，高 112，右栏从 x=1044 开始。原版请求 220 的面板宽度，经外壳最小值约束实际占 240。390 宽时首张卡在 (21, 135)，宽 348，三组垂直排列。K 版把首个标签右移避开侧栏按钮，原版两者重叠。内容区在 400、520、620 像素处分别切换堆叠、工具栏和卡片布局。列表行高 42。
- 运行环周期 900 毫秒，像素头像的亮度周期 1200 毫秒。筛选和布局变化时向上移动 5 像素，透明度从 0.42 升到 1。测试在 60 和 210 毫秒读取卡片位置，并测量新建弹窗从初始到 100 和 800 毫秒的位移。减少动态效果时直接显示最终状态。
- 浏览器粘贴中英文两行内容，选择 Writer 后启动，首行成为标题，完整两行出现在详情中。切到 Writer 筛选和列表，待处理 0、运行中 2、已完成 2。缩到手机后筛选和任务保留。测试还核对空白输入拦截、超长中文标题、连续新建、命令键加回车提交、Create 和 Select 的顺序、输入期间快捷键隔离、调整筛选后的 J/K 顺序、拒绝后归入已停止、重试后计时改为 1s、步骤追加、收起和重开面板。示例只发出宿主事件。
- 单实例最多 64 个任务、32 个智能体和每项 32 个最近步骤，任务正文 4096 个 UTF-8 字节。新建任务通过 task_id()、task_title()、task_description() 读取。仍有字体、换行、矩形圆角与悬停底色差异。

## agent-memory

- [Rust 样例与分组](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_memory.rs#L325-L590) · [回忆和编辑](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_memory.rs#L848-L977) · [新增、审核、遗忘和恢复](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_memory.rs#L985-L1149) · [键盘](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_memory.rs#L1150-L1266) · [列表与高亮](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_memory.rs#L1507-L2266) · [来源和使用记录](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_memory.rs#L2368-L2970) · [K 实现](../../registry/components/agent_memory.k) · [四组测试](../../tests/memory_screen_test.k)
- 浏览器对照 1280 × 760 深色页面，初始选中 friday，11 条已保存、2 条待审核。个人、Northwind、Platform、Evalkit 四组的起点为 65、327、505、641。补回标题下方 4 像素的外边距，选中行的顶边为 189。内容区低于 720 隐藏来源，低于 560 隐藏次数并使用 52 像素行高，其他尺寸保持 40 像素行高。390 宽时，K 为侧栏按钮保留空间，把新增输入区和项目选择分成两行，避免原版的重叠和输入空间不足。
- 测试按来源文件名 v1-traffic 命中 api-v1-clients，置顶后仅在组内排序。折叠个人组后可见 6 条，Home 选中 priya-signoff。按 R 时使用次数从 6 增加为 7，最近使用变为 now。高亮持续 1600 毫秒，测试分别在 800 和 1610 毫秒读取进度和清理结果。折叠持续 240 毫秒，切换标签使用 200 毫秒过渡，撤销条出现和收起分别用 200 和 160 毫秒。
- 原版 WASM 对照中，右侧首个编辑框没有显示正文。K 初版的实际点击区域也为零，已按排版行数设置编辑高度。测试改为真实点击、全选、输入、回车提交、Esc 放弃修改。浏览器将原文改为中文后，列表正文和右栏标题同步，来源仍显示原引文。新建记忆时在弹层选 Platform，回车后已保存数从 11 变为 12。手机审核第一条后待审核降至 1，撤销后恢复到两条。测试还核对 Keep 后跟 Change、遗忘选中项后自动选择、撤销恢复原下标与选中状态。
- 每个页面最多 64 条记忆、32 个预设项目，每条最多 16 项使用记录。正文和新增时的原文各保存 4096 个 UTF-8 字节。宿主通过 key_of()、value()、quote() 读取当前记录，通过 undo_item 读取被移除项。录入、编辑和撤销均为本地演示，不会写入任何实际账户。K 的搜索占位文字、编辑框高度、个别来源卡片换行和圆角与参考版本仍有差异。

## agent-run-detail

- Rust 参考包括[运行样例](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run_detail.rs#L431-L627)、[运行时钟和筛选](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run_detail.rs#L803-L940)、[时间轴和行](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run_detail.rs#L1070-L2018)和[右栏详情](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run_detail.rs#L2019-L2683)。[K 组件](../../registry/components/agent_run_detail.k)接收运行记录，最多 128 个步骤，每步最多 8 个产物。[六项测试](../../tests/run_detail_test.k)覆盖自定义记录、指标、重跑、键盘、复制与折叠、加载和空状态。
- 在浏览器并排检查了 1280、390 和 320 像素宽度。对照时间轴修正首行多出的 8 像素间距，1280 × 760 下首行位于 (293, 232)，高 32 像素。窄屏保留侧栏按钮的位置，长副标题因此更早截断。示例初始为 43 秒、16 步、1 处失败、46.6K 个词元和 0.76 欧元。
- 点击失败步骤可看到 SQLSTATE 55P03 和回滚信息。停止后时间与已显示步骤冻结。重新运行从 3.5 秒和 2 步开始，按 3.5 倍速推进。测试时钟检查了 7 秒、47.95 秒和跨过 48 秒后的完成状态。实际任务由宿主处理 Stop 与 Rerun 事件。
- 按 J、K、Home、End 在筛选结果中移动，Esc 关闭详情。筛选不改变全局统计。输入、输出和推理摘要按步骤分别记忆展开状态。测试在 240 毫秒过渡中检查了下方控件的位置，复制时核对剪贴板缓冲区、步骤 ID 和字段，1.8 秒后反馈消失。

## agent-permissions

- Rust 参考包括[默认应用和规则](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_permissions.rs#L383-L701)、[预设算法](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_permissions.rs#L703-L768)、[编辑和事件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_permissions.rs#L1060-L1307)、[权限页面](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_permissions.rs#L1518-L2314)和[分组与记录](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_permissions.rs#L2315-L2910)。[K 组件](../../registry/components/agent_permissions.k)支持最多 64 个应用和 128 条规则，每条最多 12 条近期记录。[四项测试](../../tests/permissions_screen_test.k)检查了预设、输入、批量更改、重置、键盘和空状态。
- 示例包含 7 个应用、26 条规则、7 条红线和 12 条近期记录。均衡预设下，允许、询问、禁止的数量依次是 14、6、6。预设切换时统计条过渡 520 毫秒，测试检查中间值和减少动态效果下的终值。浏览器中把 Stripe 风险组改成询问，统计变成 13、8、5，额度行随菜单收起。再批量允许时锁定项保留询问状态。
- 1280 × 760 下对齐了两栏卡片的位置与分组计数，并将 Stripe 字标的缩放和平移写入矢量路径。按 / 后输入 refund 只显示 Stripe。点击额度会全选 50，输入 73 回车后显示 73 欧元，Change 携带规则 ID、下标和新额度。测试还验证了 Esc、零、清空和溢出均保留原值。示例仅修改本地状态。
- 390 × 760 下对照两版，预设纵排，内容可独立滚动，红线菜单只显示询问和禁止。两版选择应用后都不显示桌面右栏。K 版为侧栏按钮留白，账号文字截断点和菜单高度仍有细微差异。空状态测试滚动后点击连接按钮，确认产生 Connect 和前往 Integrations 的导航事件。

## agent-tasks

- Rust 参考包括[任务模型与动态创建](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tasks.rs#L380-L695)、[键盘树导航与事件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tasks.rs#L696-L1080)、[分组列表与新建编辑器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tasks.rs#L1081-L2150)和[右栏检查器与产物页签](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tasks.rs#L2151-L3600)。[K 页面](../../registry/components/agent_tasks.k) 采用正式 `AppShell`（`AppShellPreset::Agent` 9 项侧栏、`Inbox` 计数 `5`、隐藏侧栏推广卡）与 `inspector_panel`，支持最多 24 条任务、12 个项目与 16 份产物。[四组回归测试](../../tests/tasks_screen_test.k) 覆盖动态连续新建、步骤勾选、审批决策、多产物页签、键盘树导航、手机抽屉、加载骨架和空状态。
- 布局核对：1280 × 760 桌面视图并排比对 Rust WASM 与 K 实时预览，左侧 9 项工作区导航、中部按项目分组的 9 条活动任务（`Northwind 4`、`Platform 3`、`Evalkit 2`）与右侧 `340px` 检查器结构完全一致；390 × 760 手机视图隐藏侧栏与桌面右栏，顶部 `+` 按钮贴齐右侧 `12px` 边距，点击任务滑出 `330px`（`max_w 92vw`）检查器抽屉，收起过渡中遮罩不拦截点击。
- 动效核对：页签（`Active/Done`）、分组（`Project/Status`）与检查器子页签使用 `pro_pill_indicator` 滑动指示器；新建输入栏、分组折叠和 `Show agents` 抽屉使用 `pro_fold`；新建任务首帧执行 `420ms` `pro_ease` 入场渐显；任务进度条与四态饼环（虚线 `Planning`、扇形 `Running/Paused`、对勾 `Done`、横杠 `Cancelled`）按原版绘制，减少动效时直达终态。
- 交互核对：浏览器实际点击 `+ New task` 打开真实内联 `kui::Editor`，依次输入 `Audit webhook replay` 与 `Verify invoice idempotency` 并回车提交，列表计数由 `9 -> 10 -> 11`、`Northwind` 由 `4 -> 5 -> 6`，两条独立任务依次插入顶部并自动选中显示于右栏；同时核对空白标题拦截、点击 `Needs you` 徽章阻断行选中并触发决策事件、步骤勾选与审批更新进度、打开文档/表格/代码产物页签及完整键盘操作（`j/k`、方向键、`Home/End`、`c/n`、`Enter/Space`、`Escape`、`Backspace`）。

## agent-tool-calls

- Rust 参考包括[遥测指标与默认工具集](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tool_calls.rs#L1-L960)、[动态重试与审批](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tool_calls.rs#L961-L1492)、[拓扑图与缩放画布](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tool_calls.rs#L1573-L2665)、[可调高度调用日志](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tool_calls.rs#L2700-L3455)和[浮层检查器与连接弹窗](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tool_calls.rs#L3460-L5200)。[K 页面](../../registry/components/agent_tool_calls.k) 支持最多 14 个工具与 32 条调用记录，提供全部 10 个构建器与 9 类事件。[四组回归测试](../../tests/tool_calls_screen_test.k) 覆盖统计汇总、连续多次动态重试、搜索过滤、审批、剪贴板复制、拖动调高、画布平移缩放、键盘导航及加载/空状态。
- 布局核对：1280 × 760 桌面视图并排比对 Rust WASM 与 K，确认 7 项 `Northwind` 侧栏（`Orchestrations`、`Runs 3`、`Agents`、`Traces`、`Tools`、`Knowledge`、`Settings`）、顶部合并 `Ops agent LIVE / Today | 7d | 30d` 胶囊、Claude 日轮模型图标与多色 Chrome/Finder/Google Calendar 图标、7 张工具卡副标题（`⇄ N calls ◷ avg` / `Ask first` / `No calls`）与 `16×16` 右上角状态方块、满幅点阵网格以及 5 行 `34px` 调用表全部对齐；390 × 760 手机视图使用窄屏时间下拉与 `78/116/108/76` 列宽，`TIME/TOOL/STATUS/DURATION` 四列完整展示无裁切，点击调用弹出 `420px` 底部检查表。
- 动效核对：运行中连线沿正交折线驱动流动脉冲（`flow_phase`），`Running` 节点与状态胶囊持续旋转圆弧并实时递增耗时；选中调用或工具时其余节点降低透明度，桌面弹出 `384px` 浮层检查器并弹簧推进右侧 `main-pr-spring` 使拓扑图平滑重排为 3 列；Headers & Metadata 使用 `pro_fold`，4 处分段切换使用 `pro_pill_indicator`，4 处浮层使用 `pro_phase` 且退场遮罩不拦截点击。
- 交互核对：浏览器点击 `Failed 2` 筛选失败记录、点开 `Stripe` 失败调用并点击 `Retry call`，确认动态生成独立记录 `call-retry-1`（`09:41:12 Stripe ✓ Done 410ms`）插入表首并选中，总调用 `15 -> 16`、成功率 `87% -> 88%`、词元 `8.9K -> 9.3K`、Stripe 工具卡均耗更新为 `4 calls 517ms` 且保留原 2 条失败记录；实际拖动顶部 `5px` `run-resize-grip` 从 `y=518` 拖至 `y=390`，底部日志区平滑增高展示 9 行记录；测试同时验证连续重试 2 条不同调用均独立保留、搜索框 `/` 聚焦与过滤、批准 Slack 待审批调用、连接额外工具（Google Calendar 等）、切换 `Org/Compact/Canvas` 布局与 `Alt+方向键`/`+/-` 缩放。

## agents

- Rust 参考包括[模型与智能体数据](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agents.rs#L1-L736)、[页面状态与动态创建](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agents.rs#L737-L1480)、[卡片/列表与新建弹窗](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agents.rs#L1481-L2600)和[右栏检查器与 14 天运行图](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agents.rs#L2601-L3660)。[K 页面](../../registry/components/agents.k) 采用正式 `AppShell`（`Fieldwork` 11 项双组导航、`Inbox 2`）与 `inspector_panel`，支持最多 24 个智能体、6 项事件回调与全量构建器。[六组回归测试](../../tests/agents_screen_test.k) 覆盖默认花名册汇总、模型品牌映射、连续新建、搜索暂停恢复、键盘导航、390px 手机端和减少动效。
- 布局核对：1280 × 760 浅色桌面视图并排比对 Rust WASM 与 K，6 张智能体卡两栏排布（`Builder`、`Reviewer`、`Writer`、`Ops`、`Researcher`、`Support`）、顶部计数标签（`All agents 6 / Working 3 / Idle 2 / Paused 1`）、Grid/List 切换、`+ New agent` 按钮及右栏 `Builder` 详情（`Message`、暂停键、`Status/Model/Reports to`、14 天 `0/5/10` 柱图、`Instructions Show all`、`Skills >`、`Permissions >`）完全一致；390 × 760 深色手机视图自动收起侧栏与右栏，单栏卡片无重叠、顶栏留白清晰。
- 动效核对：筛选页签与 Grid/List 切换采用 `pro_pill_indicator` 滑动胶囊；14 天运行柱图与新建弹窗采用 `pro_spring_f32` 与 `pro_phase`；新建智能体落地触发 `1400ms` 蓝色高亮边框（`fresh_landed`）；工作态绿点脉冲与指令区 `Show all` 折叠遵循 `reduced_motion`。
- 交互核对：浏览器点击 `+ New agent` 打开带自动聚焦输入框的弹窗，输入 `Triage Bot` 并点击 `Create agent`，确认顶部计数由 `All agents 6 / Idle 2` 更新为 `7 / 3`、`Triage Bot` 带蓝色高亮卡插入首位并在右栏即时显示（`Idle · created just now · Sonnet 5.5 · 0 this week · €0.00`）；单元测试同步覆盖连续创建多条独立 ID、搜索 `/` 聚焦过滤、暂停/恢复状态切换、切换 List 模式、点击 `Skills >`/`Permissions >` 导航及键盘上下移选与 `Escape` 关闭弹窗。

## agent-orchestration

- Rust 参考包括[编排节点与拓扑 DFS 布局](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_orchestration.rs#L1-L1164)、[审批推进与运行控制](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_orchestration.rs#L1165-L1950)、[点阵画布与浮层检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_orchestration.rs#L1951-L3200)和[底部瀑布图/成本/事件区](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_orchestration.rs#L3201-L4500)。[K 页面](../../registry/components/agent_orchestration.k) 使用正式 `AppShell`（`Northwind` 7 项导航、`Runs 3`），支持任意父子树的通用 DFS 排布与成本汇总、最多 24 节点与 32 条事件及全部 14 个构建器。[七组回归测试](../../tests/orchestration_screen_test.k) 覆盖树形居中排布、自定义树通用审批、实时计时与暂停/停止/重启、拖动调高、平移缩放、剪贴板复制、键盘快捷键与手机底表。
- 布局核对：1280 × 760 浅色桌面并排比对 Rust 与 K，`Market research / run_8f3a2c LIVE` 与 `Pause run / Stop` 悬浮顶栏、17 节点五列点阵拓扑图、底部 `[◎ | |↔| − 70 % +]` 缩放胶囊、底部 `Trace / Tokens & cost / Events 1` 栏（`10 / 17`、`01:35`、`579.2K`、`$2.17`）及紫/青 LLM 与 Tool 子条瀑布图高度一致；390 × 760 深色手机视图自动收起侧栏并预留汉堡键间距、点击节点上滑 `360px` 底部检查表且窄屏时间刻度自适应防重叠。
- 动效核对：运行中连线驱动 6 段 `1350ms` 流动光脉冲，卡片/检查器/瀑布图同步旋转运行圆弧并持续递增总时长与节点耗时；选中 `Writer` 时其余分支降透并滑出 `388px` 浮层检查器；`Trace` 子跨度展开与底部面板收起使用 `pro_fold`，页签使用 `pro_pill_indicator`，批准后弹出 `2.6s` `pro_timed_toast`。
- 交互核对：浏览器实际点击 `Writer` 卡片打开浮层检查器，点击 `Approve` 后 `Writer` 即刻转为 `Running`、下游 `Section drafter` 由 `Queued` 升为 `Running`、`TASKS · 3 / 3` 进度条拉满并弹出 `Approved Writer — resumed downstream drafter` 提示；实测拖动 `5px` `run-grip` 由 `y=527` 拉高至 `y=395` 并切换 `Tokens & cost` 展示 9 行成本明细；手机端点击 `Researcher` 弹出 `360px` 底表。

## agent-schedules

- Rust 参考包括[定时计划模型与费用格式化](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_schedules.rs#L1-L384)、[多条创建与手动运行计时](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_schedules.rs#L385-L1100)、[活动曲线与单行列表](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_schedules.rs#L1101-L2150)和[右栏频率菜单与新建弹窗](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_schedules.rs#L2151-L3100)。[K 页面](../../registry/components/agent_schedules.k) 绑定 `AppShellPreset::Agent`（`Fieldwork` 9 项导航、`Inbox 5`）与 `inspector_panel`，支持最多 24 条计划与完整事件回调。[八组回归测试](../../tests/schedules_screen_test.k) 覆盖筛选切片、千元简写、连续新建、手动定时执行、跳过划线、频率修改、键盘与手机端。
- 布局核对：1280 × 760 深色桌面并排比对 Rust 与 K，顶栏 `Schedules 6 / 7`、`Around now` 曲线卡（`1 action / 10 min`、蓝线活动波形、橙/紫实心与虚线垂直标记、`Next: Competitor scan · 09:10, in a moment`）、`All | Active | Paused` 与 `+ New`、7 条单行水平计划行（含 `Done/Needs you/Failed` 胶囊与 `30×18` 蓝开关）及右栏 `Competitor scan` 检查器（`Run now`、`Pause`、`€3.10 per run`、`Next runs Skip`、`Last runs`）逐像素对齐；390 × 760 手机端列表切换为紧凑多行卡无裁切。
- 动效核对：点击 `Run now` 在活动曲线上方浮现实时 `Competitor scan N%` 进度胶囊并驱动按钮旋转指示器与实时完成推进（`7% -> 15% -> 100%`）；筛选与弹窗分段采用 `pro_pill_indicator`，弹窗与频率浮层采用 `pro_phase`，减少动效时直达完成态。
- 交互核对：浏览器实际点击 `Run now` 捕获运行中 `7%` 与 `15%` 中间帧（`4 actions / 10 min`、`● Running now: Competitor scan · 7%`），随后点击 `+ New` 打开 `New schedule` 弹窗（`Workflow template`、`Cadence`、描述预览、5 色圆点与 `Create schedule`）；单元测试验证连续创建独立 ID、单行开关独立启停、修改频率浮层、跳过即将执行次序并划线以及键盘快捷键。

## agent-skills

- Rust 参考包括[技能目录与 SKILL.md 解析](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_skills.rs#L1-L635)、[搜索筛选与安装状态机](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_skills.rs#L636-L1520)、[技能卡与四步新建向导](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_skills.rs#L1521-L2650)和[右栏 14 天运行图与 SKILL.md 视图](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_skills.rs#L2651-L3956)。[K 页面](../../registry/components/agent_skills.k) 绑定 `AppShell`（`Fieldwork` 10 项双组导航、`Skills` 高亮）与 `inspector_panel`，采用 `pro_switch_aria` 彻底消除卡片重复标题，支持最多 24 个技能与真实 `SKILL.md` 解析/生成。[七组回归测试](../../tests/skills_screen_test.k) 覆盖分类与范围筛选、`SKILL.md` 往返解析、四步向导连续新建、`Yours/Community/Built-in` 移除语义、安装进度环与键盘导航。
- 布局核对：1280 × 760 深色桌面并排比对 Rust 与 K，顶栏 `Skills` + 搜索框 + `+ New skill`、分类/范围两排标签、技能卡洁净 `26×16` 蓝开关（零重复文案）以及右栏 `Brand voice`（`Yours · v1.4`、`Turn off / Remove`、14 天 `0/5/10` 粉色柱图 `46× this week`、`Steps in when you say`、`What it does / SKILL.md`、`Permissions >`）全部对齐；390 × 760 深色手机端单列卡片、换行分类条与汉堡侧栏图标对齐无遮挡。
- 动效核对：分类/范围/弹窗分类切换采用 `pro_pill_indicator`，网格切换与 `SKILL.md` 切换采用 `pro_view_transition`，14 天柱图采用 `pro_spring_f32`，向导步骤切换采用 `pro_step_transition`（`Describe -> Drafting 650ms -> Form`），社区技能安装依次呈现 `1400ms` 进度环 -> `420ms` 对勾 -> `1400ms` 蓝边高亮。
- 交互核对：浏览器实际点击右栏 `SKILL.md` 切换出完整 YAML Frontmatter 与 `## Triggers` 源码预览，点击 `+ New skill` 打开四选项向导弹窗（`Describe it / Write it yourself / Upload a file / Browse skills`）；单元测试覆盖搜索栏聚焦 `128px -> 220px` 展开与无匹配 `Show all skills` 重置、上传 `SKILL.md` 自动解析填表、连续新建 `custom-16/17`、`Yours` 删除 vs `Community` 卸载回 `Discover` 及 `Permissions >` 导航事件。

## agent-thread

- Rust 参考包括[对话消息与多段内容模型](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_thread.rs#L1-L375)、[发送流式输出与审批队列](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_thread.rs#L376-L1350)、[悬浮输入框与决策 Dock](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_thread.rs#L1351-L2650)和[多页签工作区与手机滑出抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_thread.rs#L2651-L3800)。[K 页面](../../registry/components/agent_thread.k) 绑定 `AppShellPreset::Agent` 与 `inspector_panel`，默认关闭工作区并隐藏底部决策 Dock，内置 3 个真实持久 `kui::Editor`（主输入框、Dock 自定义回答、内联审批编辑）。[六组回归测试](../../tests/thread_screen_test.k) 覆盖多轮流式对话、悬浮菜单、断网入队补发、决策 Dock、内联审批编辑、多页签工作区、语音录音与手机抽屉。
- 布局核对：1280 × 760 深色桌面并排比对 Rust 与 K，顶栏右侧 `○ 9 running · ● 5 need you` 与工作区切换键、初始隐藏右栏与决策 Dock、右对齐用户气泡、Orchestrator 3×3 像素标志、`Ran 3 tools · 2.1s >`、任务卡（`Client dashboard 1/3 Open`、`API migration 1/4 Open`）、产物条（`load-test-results.csv`、`ingest-design.md`）和底部输入框完全一致；390 × 760 手机视图文字自然折行不裁切，点击 `Open` 滑出带遮罩的工作区抽屉（`max_w 92vw`）。
- 动效核对：发送消息后 `880ms` 渐进流式输出配 `2×14` 脉冲光标与 `Stop` 按钮；断网横幅、离开汇总卡、工具调用折叠、内联审批编辑框与决策 Dock 采用 `pro_fold`；工作区多页签采用 `pro_pill_indicator`；步骤进度采用 `pro_spring_bar_keyed`；语音模式驱动 12 条实时正弦波与计时器。
- 交互核对：浏览器在底部 `Ask for anything...` 真实输入 `Ship the EU rollout tonight` 并回车，立即发出新气泡、自动滚底并流式输出带内联 `Deploy ingest-service v0.4.2 to staging` 审批卡的新回复；点击 `5 need you` 展开 `1 of 2` 决策 Dock（`Kafka / AWS SQS + S3 archive / Redis Streams / Something else...`）；在桌面与手机分别点击 `Client dashboard` 的 `Open`，验证桌面右栏多页签与手机滑出抽屉（`Steps 1/3`、`Decide`、`Show in Tasks >`）正常展开。

## agent-usage

- Rust 参考包括[支出汇总与预算预测算法](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_usage.rs#L1-L529)、[内联预算编辑与实时运行事件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_usage.rs#L530-L1200)、[渐变累计曲线与分段明细](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_usage.rs#L1201-L2450)和[右栏每日柱图与高耗任务](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_usage.rs#L2451-L3400)。[K 页面](../../registry/components/agent_usage.k) 绑定 `AppShellPreset::Agent`（`Usage` 激活）与 `inspector_panel`，实现完整多币种格式化、精确预测跨越算法、真实内联预算 `kui::Editor` 与 `record_run` 实时入账。[六组回归测试](../../tests/usage_screen_test.k) 覆盖预算预测与格式化、内联预算输入/清空/取消、3 秒入账闪烁胶囊、Projects/Models 联动、键盘滑动图点与手机端 2×2 KPI 布局。
- 布局核对：1280 × 760 浅色桌面并排比对 Rust 与 K，顶栏 `Usage November` + `7d | 30d | Billing cycle` + `⚡ +€0.42`、主卡 `Spent in November €270.40 of €500 · 54%`、`On track for €427 by Nov 30`、蓝色垂直渐变累计曲线与虚线蓝色预测延伸和 `Budget €500` 水平虚线、4 栏 KPI（`Tasks 186 | Runs 1,284 | Per task €1.45 | Tokens 48.2M`）、`Where it went`（`Projects | Models`）及右栏 `Northwind`（`€118.40 44%`、橙色每日柱图与 `What cost the most`）逐像素对齐；390 × 760 深色手机端 KPI 自动折为 2×2 网格，项目行精简为 `点 + 名称 + 金额 + 涨跌幅 >` 无裁切。
- 动效核对：累计曲线首帧 `0.85s` `pro_ease` 渐显并在 `>= 0.85` 接续虚线预测，今日圆点驱动 `2.2s` 呼吸光晕；入账胶囊通过 `pro_phase` 进出并在 `3.0s` 后自动消失；周期/视角切换使用 `pro_pill_indicator`，预算条与明细条使用 `pro_spring_bar_keyed`，右栏每日柱图使用 `pro_spring_f32`，均尊重 `reduced_motion`。
- 交互核对：浏览器实际点击 `Models` 切换至模型明细（`Claude Sonnet 5.5 €143.22 53% ↑18%` 等）并同步更新右栏检查器；点击 `⚡ +€0.42` 立即入账（`€270.40 -> €270.82`、`Runs 1,284 -> 1,285`、`Per task €1.45 -> €1.46`、`On track for €428`）并弹出蓝色 `+€0.42 · Ingest pipeline` 胶囊；点击 `of €500` 打开真实内联编辑器输入 `750` 回车，预算即时更新为 `of €750 · 36%`、进度条按比例缩短且参考线升至 `Budget €750`。

## app-shell

- Rust 参考包括[外壳预设与状态管理](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell.rs#L179-L660)、[左侧栏折叠与导航未读点](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell.rs#L661-L1480)、[可拖拽左右分割与命令面板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell.rs#L1481-L2450)和[右侧多页签工作区](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell.rs#L2451-L3200)。[K 实现](../../registry/components/app_shell.k) 完整补齐 `ShellNavItem.unread` 6px 蓝点、`AppShell.back_label` 返回栏与 `Back` 事件、持久 `cmd_editor`/`url_editor`、`app_shell_apply_preset`、`<680px` 手机抽屉、`<860px` 中屏收起及左右拖拽调宽与双击复位，并采用 `inset_previews[16]`/`flat_previews[16]` 会话隔离。[六组回归测试](../../tests/app_shell_test.k) 覆盖预设构建器、导航与计数、命令面板、左右拖拽调宽与双击复位、手机抽屉和减少动效。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust WASM 与 K 实时预览，内嵌浅底圆角工作区卡片（`inset`）、`272px` 侧栏、`← Settings` 返回行、`6px` 未读蓝点、`Cmd+K` 命令条、右侧工作区页签（`Browser / Terminal / Files`）与窄屏汉堡抽屉逐项一致。
- 动效核对：导航与页签采用 `pro_pill_indicator` 滑动胶囊，侧栏与右栏展开/收起采用 `pro_fold` 与 `pro_spring_bar_keyed`，命令面板与手机抽屉采用 `pro_phase` 且退场遮罩不拦截点击，内容视图切换采用 `pro_view_transition`，均尊重 `reduced_motion`。
- 交互核对：浏览器实际点击侧栏搜索与按 `⌘K` 打开命令面板并按 `Escape` 关闭，在右侧工作区点击 `Terminal` 页签切换终端预览，并在 390 × 760 手机端点击汉堡图标展开带遮罩的侧栏抽屉；单元测试同步验证左右分割条拖拽调宽与双击复位至默认宽度。

## app-shell-flat

- Rust 参考为[扁平外壳封装](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_shell_flat.rs#L30-L150)，复用于[K 扁平外壳](../../registry/components/app_shell_flat.k) 与[共享工作区测试](../../tests/app_shell_test.k)，补齐 `app_shell_flat_with_preset`、`with_workspace` 与 `.shell` 访问并共享会话隔离 `flat_previews[16]`。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排对照 Rust 与 K，无圆角外框齐边画布（`Flat` 布局）、左侧全高分割线侧栏、顶部工作区工具栏和右侧页签面板与原版完全对齐。
- 动效核对：继承 `AppShell` 的 `pro_pill_indicator`、`pro_fold`、`pro_phase` 与 `pro_view_transition` 曲线，减少动效下直达终态。
- 交互核对：浏览器验证 1280 × 760 与 390 × 760 下的导航切换、工作区切换与手机抽屉开关，并通过 `app_shell_test.k` 核对 `app_shell_flat_with_preset` 及事件透传。

## assistant-home

- Rust 参考包括[主页问候与提示词模型](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_home.rs#L251-L650)、[居中多行输入框与附件浮层](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_home.rs#L651-L1350)和[流式回复切换](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_home.rs#L1351-L2000)。[K 页面](../../registry/components/assistant_home.k) 绑定带未读蓝点的正式 `AppShell` 与持久 `InputMode.InlineMulti` 无框多行编辑器，内置多色 Gmail/Slack/ClickUp 品牌图标与流式对话切换。[回归测试](../../tests/assistant_home_test.k) 覆盖提示词提交、多行编辑、浮层菜单、流式回复和手机布局。
- 布局核对：1280 × 760 浅色桌面并排比对 Rust 与 K，侧栏 `Chats` 蓝点、居中问候语、`4+3` 两行推荐提示词胶囊、底部多行输入卡（附件/模型/麦克风/发送键）与品牌标识完全对齐；390 × 760 深色手机端推荐胶囊自动折为 `2×2` 网格且输入框无裁切。
- 动效核对：提交提示词后通过 `pro_view_transition` 平滑切入实时流式会话，浮层菜单使用 `pro_phase`，光标脉冲与发送状态遵循 `reduced_motion`。
- 交互核对：浏览器实际点击推荐提示词胶囊，验证立即切入对话流并流式生成对应回答，随后在底部真实多行输入框输入并回车续聊；同时验证附件/模型浮层开关与手机抽屉。

## assistant-overview

- Rust 参考包括[三档响应 Bento 网格与 280 天热力图](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_overview.rs#L516-L1320)、[底部流式对话输入](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_overview.rs#L1321-L1980)和[文件工作区与提示条](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/assistant_overview.rs#L1981-L2650)。[K 页面](../../registry/components/assistant_overview.k) 使用正式 `AppShell`（`with_work_area`）、三档 Bento 断点（`<420px` 单列、`420..640px` 中屏、`>=640px` 1:2:1 四列）、可键盘导航的 280 天热力图与持久多行输入框。[五组回归测试](../../tests/assistant_overview_test.k) 覆盖三档断点、热力图键盘导航、文件点击打开工作区、多轮对话及减少动效。
- 布局核对：1280 × 760 浅色桌面并排比对 Rust 与 K，`Usage / Activity / This month / Files` 卡片比例、热力图 40 周方格色阶与底部多行输入栏逐像素对齐；390 × 760 深色手机端通过移除卡片内联 `.h_full()` 修正了首卡撑满整屏的问题，五张卡片按自然高度紧凑纵排并与 Rust 手机版完全一致。
- 动效核对：热力图悬浮提示与文件打开提示条使用 `pro_phase` 与 `pro_timed_toast`，右侧工作区展开采用 `pro_fold`，多轮回答渐进流式显示并支持减少动效直达终态。
- 交互核对：浏览器实际点击 `Files` 卡片中的文件行，确认右侧工作区平滑展开并弹出提示条；同步验证中屏宽度重排、热力图方向键/`Home`/`End` 聚焦移动以及底部真实输入并提交多轮对话。

## agent-run

- Rust 参考包括[审批决策与内联 Diff 模型](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run.rs#L745-L1480)、[逐块接受/拒绝与撤销栈](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run.rs#L1481-L2150)和[多页签产物检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_run.rs#L2151-L3200)。[K 页面](../../registry/components/agent_run.k) 绑定正式 `AppShell` 与内嵌右栏检查器（`Needs your input`、删除线内联 Diff 块、逐块与全部 `Reject/Accept all` + `Undo`、可关闭有序页签与 `q3-revenue.csv`/`churn-chart.png` 文件列表），零额外 `primitives.editor` 依赖，通过独立安装校验。[五组回归测试](../../tests/agent_run_test.k) 覆盖逐块与批量审批、撤销恢复、实时计时、页签管理及双端布局。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，左侧导航、中间运行步骤卡片与内联红绿 Diff 块、右侧 `Files` 与多页签预览（含 CSV 表格与图表）均对齐无重叠。
- 动效核对：步骤展开与 `Needs your input` 面板使用 `pro_fold`，状态切换与页签指示采用 `pro_pill_indicator`，实时运行计时与撤销条过渡均遵循 `reduced_motion`。
- 交互核对：浏览器实际点击 `Accept all` 确认所有待审 Diff 块即时切换为已接受并更新状态统计与运行计时，再点击 `Undo` 完整回退至审批前状态；同步验证逐块 `Reject/Accept` 与有序页签切换/关闭。

## agent-chat

- Rust 参考包括[营销活动简报与右栏配置状态](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat.rs#L361-L1120)、[多智能体协作消息流](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat.rs#L1121-L1890)和[Brief/Assets/Activity 三页签检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat.rs#L1891-L2850)。[K 页面](../../registry/components/agent_chat.k) 绑定正式 `AppShell`、`pro_switch_aria` 渠道开关与持久 `InlineMulti` 多行输入框，完整还原 `Linen Overshirt` 简报单选与信号条、受众胶囊、4 张广告创意素材卡及 `Agents working` 状态条。[六组回归测试](../../tests/agent_chat_test.k) 覆盖三页签切换、卖点单选、受众与渠道开关、多行提交和手机端布局。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排对照 Rust 与 K，中央多智能体对话气泡、`Agents working` 芯片与右侧 `Brief / Assets / Activity` 面板间距、排版与开关样式一致。
- 动效核对：右侧三页签采用 `pro_pill_indicator` 与 `pro_view_transition`，流式续聊与 `Agents working` 脉冲指示遵循 `reduced_motion`。
- 交互核对：浏览器实际点击右侧 `Assets` 页签展示 4 张广告创意卡，在底部真实多行输入框输入并回车提交新问题，验证立即追加用户气泡并流式生成助手回复；同时测试卖点单选、受众胶囊与渠道开关联动。

## agent-chat-rail

- Rust 参考包括[三栏图标导轨与可调宽会话列](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_rail.rs#L360-L1200)、[交互式电子表格与公式栏](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_rail.rs#L1201-L2150)和[来源清单与命令搜索](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_rail.rs#L2151-L3000)。[K 页面](../../registry/components/agent_chat_rail.k) 实现独立三栏结构（`52px` 图标轨 + `226px` 可拖拽会话列 + 中间线程 + `318px` 可拖拽右侧产物栏）、9 行 `fabric-comparison.csv` 电子表格（`A2` 选框、拖拽柄、真实 `kui::input_line` 公式栏、排序/加粗/撤销/重做/插行/清空）、`sources.md` 划线清单、`⌘K` 搜索和 `<820px` 手机双抽屉。[回归测试](../../tests/agent_chat_rail_test.k) 覆盖表格编辑与撤销重做、清单勾选、拖拽调宽、命令搜索与手机抽屉。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，四区比例、表头列宽、`A2` 选中蓝框与公式栏、以及手机端折叠抽屉与原版高度一致。
- 动效核对：产物页签使用 `pro_pill_indicator`，`<820px` 手机抽屉与 `⌘K` 命令面板使用 `pro_phase`，清单勾选划线平滑过渡并遵循 `reduced_motion`。
- 交互核对：浏览器实际切换右侧 `sources.md` 页签并核对划线清单视图，单元测试同步覆盖选中单元格并在 `kui::input_line` 公式栏修改、排序、加粗、撤销/重做及拖拽调整左右栏宽。

## agent-chat-progress

- Rust 参考包括[进度侧栏与早期步骤折叠](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_progress.rs#L364-L1150)、[工具调用 JSON 轨迹与复制](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_progress.rs#L1151-L1980)和[输出卡片与手机抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_chat_progress.rs#L1981-L2700)。[K 页面](../../registry/components/agent_chat_progress.k) 使用 `AppShellLayout.Inset`（无侧栏推广卡与默认工作区）配 `300px` `Progress` 侧栏（`3 earlier steps` 折叠、`Outputs` `Northwind: follow-up`、`Used in this session`）、可展开 `notion.search`/`drive.read_file`/`directory.match_people` JSON 轨迹及剪贴板复制，并在 `<720px` 切换带遮罩抽屉。[七组回归测试](../../tests/agent_chat_progress_test.k) 覆盖步骤与轨迹展开、JSON 复制、对话发送、输出选中和手机抽屉。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，中间对话线程、工具折叠卡和右侧 `300px` `Progress` 面板排版、间距与圆点时间线完全一致。
- 动效核对：`3 earlier steps` 与三条工具 JSON 轨迹采用 `pro_fold`，复制回执使用 `pro_timed_toast`，手机进度抽屉采用 `pro_phase`，均支持减少动效。
- 交互核对：浏览器实际点击展开 `3 earlier steps` 查看早期步骤，再点击 `notion.search` 展开完整参数与返回 JSON 代码块并验证复制操作；同步在 390 × 760 下验证移动端进度抽屉开关。

## ai-chat-revenue

- Rust 参考包括[折叠图标轨与收入面积图](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_revenue.rs#L269-L1120)、[周区间拖拽框选与内联追问](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_revenue.rs#L1121-L1850)和[Split/Forecast 与来源检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_revenue.rs#L1851-L2600)。[K 页面](../../registry/components/ai_chat_revenue.k) 采用 `AppShellLayout.Inset` + `with_sidebar_collapsed(true)`（`48px` 左图标轨、无顶部标题栏）、`-28px` 齐左输出偏移、垂直线性渐变面积画布、`W35` 悬浮气泡、可拖拽周区间框选（`W29–W32 · $358K · +16.6%`）+ 内联 `kui::input_line` 追问以及 `Stripe/HubSpot/Weekly CSV` 右栏检查器。[七组回归测试](../../tests/ai_chat_revenue_test.k) 覆盖四种图表模式、周区间拖拽框选与内联追问、来源检查器、多轮对话及双端布局。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，48px 折叠图标轨、无顶栏直出内容区、齐左收入卡片、面积图纵轴刻度与 `W35` 标注位置逐像素对齐。
- 动效核对：图表模式切换（`Weekly/Monthly/Split/Forecast`）采用 `pro_pill_indicator` 与曲线平滑过渡，拖拽框选高亮与内联追问栏采用 `pro_fold` 与 `pro_phase`，减少动效下直达终态。
- 交互核对：浏览器实际在收入图表画布上拖拽框选周区间，弹出选区统计胶囊与追问输入框，点击 `Stripe` 来源徽标打开右侧来源检查器面板；单元测试同步覆盖 `Split` 与 `Forecast` 视图、选区键盘清除与内联追问提交。

## ai-chat-spend

- Rust 参考包括[折叠图标轨与支出分析对话](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_spend.rs#L351-L1180)、[Providers/Teams 拆分与趋势图](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_spend.rs#L1181-L1950)和[交互式节省滑块与路由规则面板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_chat_spend.rs#L1951-L2800)。[K 页面](../../registry/components/ai_chat_spend.k) 采用 `AppShellLayout.Inset` + `with_sidebar_collapsed(true)`（`48px` 图标轨、无顶栏）与居中 `max_w(760)` 对话流，修正了 `pro_view_transition` 居中对齐及工作区图标显隐（仅打开 `RoutingRules` 产物时显示），支持 `Split (Providers/Teams)` 悬停提示、`Trend` 渐变曲线、`Plan` 卡中真实可拖拽/键盘操作的 `Role.Slider` 节省滑轨及 `Turn into rules` 路由规则检查器。[八组回归测试](../../tests/ai_chat_spend_test.k) 覆盖维度切换、趋势视图、滑块拖拽与键盘微调、规则生成和手机布局。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，48px 左侧图标轨、居中 `760px` 支出对话列、`Split/Trend/Plan` 分段条与无多余右栏图标状态完全一致。
- 动效核对：视角与维度切换使用 `pro_pill_indicator` 与 `pro_view_transition`，滑块数值与柱条宽度使用 `pro_spring_bar_keyed`，悬停提示与规则检查器采用 `pro_phase`，均支持减少动效。
- 交互核对：浏览器实际点击 `Teams` 切换支出分组并聚焦底部真实输入框；单元测试同步覆盖 `Plan` 卡三条 `Role.Slider` 滑轨拖拽/方向键调节实时重算每月节省金额，以及点击 `Turn into rules` 打开右侧 `RoutingRules` 检查器。

## onboarding

- Rust 参考包括[四步引导状态与工具/邀请模型](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding.rs#L51-L820)、[侧栏清单与工具开关](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding.rs#L1080-L1995)、[成员邀请与智能体模板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding.rs#L2070-L2600)和[加载骨架与测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding.rs#L2792-L3227)。[K 页面](../../registry/components/onboarding.k) 采用正式 `AppShell`（含 `Projects` 分组、侧栏推广卡 `New in Acme`/`Getting started 13% done`、`Alex Morgan` 底栏、`standalone` 模式与 `<680px` 手机抽屉），补齐持久 `kui::Editor`、`pro_switch_aria` 单色开关、真实剪贴板 `Copy link` 与全量构建器/事件。[回归测试](../../tests/onboarding_test.k) 覆盖 `workspace_slug`、四步推进、24 项邀请去重与键盘快捷键。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust WASM 与 K 实时预览，顶部无下边框面包屑 `Home / Getting started`、`248px` 左清单栏、`Step 2 of 4 Connect your tools` 6 张多色工具卡、单色黑白开关、`1 app ready for agents: Slack` 与 `< Back / Continue >` 逐像素对齐。
- 动效核对：进度百分比采用 `pro_spring_f32`，进度条采用 `pro_spring_bar_keyed`，步骤切换采用 `pro_step_transition`，清单/人数/角色/模板采用 `pro_pill_indicator`，8 处文案区采用 `pro_view_transition`，4 处提示采用 `pro_fold`，加载骨架采用 `pro_skeleton_bar_shimmer`，底部采用 `pro_timed_toast`，均尊重 `reduced_motion`。
- 交互核对：浏览器实际点击 `Notion` 开关并点击 `Continue >`，确认顶部进度从 `1 of 4 done · 25%` 推进至 `2 of 4 done · 50%`、`Connect your tools` 变为 `✓ 2 connected` 并进入 Step 3 `Invite your team`；单元测试同步验证邀请去重、`Backspace` 删除末项胶囊、真实剪贴板写入、`1/2/3/4`/`[`/`]`/`Esc` 快捷键与导航联动。

## onboarding-website

- Rust 参考包括[域名规范化与校验](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_website.rs#L50-L567)、[右侧实时工作台预览与垂直滑动](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_website.rs#L752-L1815)和[表单与单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_website.rs#L1817-L2786)。[K 页面](../../registry/components/onboarding_website.k) 移除了原 K 版臆造快捷胶囊、修复 1 帧渲染延迟，补齐 253 字节与 `xn--` Punycode 校验、持久 `kui::Editor`、`Inset/Flat` 与完整右侧实时仪表盘（`232px` 侧栏、KPI、Agent 索引卡、`210px` 柱图、6 行 Knowledge 表与测试问答）。[回归测试](../../tests/onboarding_website_test.k) 移植全部 3 项 Rust 单测并覆盖双端与键盘快捷键。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，左侧响应光晕输入胶囊与右侧 `210px` 柱图、6 行 Knowledge 骨架表及 Test chat 位置、比例和渐变淡出完全一致。
- 动效核对：右侧仪表盘入场与新增域名触发 `pro_spring_f32` 垂直滑动（`-548px -> -620px - len*6px`），扫描进度使用 `pro_spring_bar_keyed`，错误提示与提取信息使用 `pro_fold`，标签采用 `pro_pill_indicator`，均支持减少动效。
- 交互核对：浏览器实际在域名输入栏输入 `docs.northwind.com` 并回车，验证立即生成 `docs.northwind.com ×` 胶囊、下方展开 `Scanned 1 source · ~80 pages discovered` 卡片、右侧 Knowledge 表首行实时写入 `● [D] docs.northwind.com [Docs]` 且问答标题同步更新为 `Northwind Assistant`。

## onboarding-brand

- Rust 参考包括[品牌名提取与逗号多条解析](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_brand.rs#L67-L590)、[右侧标本卡与 Accent 调色板](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_brand.rs#L751-L2160)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_brand.rs#L2613-L2675)。[K 页面](../../registry/components/onboarding_brand.k) 移除臆造推荐标签、修复清空全部名称后的骨架占位与草稿实时预览，支持中英文逗号拆分、持久名称与十六进制编辑器、16 项品牌别名及完整右侧仪表盘。[十组回归测试](../../tests/onboarding_brand_test.k) 移植全部 Rust 单测并覆盖全流程。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排对照 Rust 与 K，4 环光晕输入框、`Northwind ×` 胶囊、`[Card | Chat | Email]` 与 `[● Accent v]` 工具条以及右侧 3 KPI 骨架、`168px` `Your assistant` 卡和 `210px` 柱图逐像素一致。
- 动效核对：`Card/Chat/Email` 与预览页签采用 `pro_pill_indicator`，色板与 `#Hex` 面板采用 `pro_fold`/`pro_phase`，视图更新采用 `pro_view_transition`，右侧执行 `420ms` 垂直滑动（`-92px -> -128px`），均尊重 `reduced_motion`。
- 交互核对：浏览器实际输入 `NW` 并回车添加别名胶囊，点击 `Chat` 标本切换右侧预览为实时问答气泡（`Does NW include team SSO?` / `Also answers to NW`），再点击 `Accent` 展开 7 色圆点与 `#Hex` 自定义面板。

## onboarding-tone

- Rust 参考包括[语气/长度/场景 3×3×3 回复矩阵与邮箱校验](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_tone.rs#L132-L871)、[带 10×10 圆钮滑轨的表单与测试对话预览](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_tone.rs#L1113-L2290)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_tone.rs#L2794-L2873)。[K 页面](../../registry/components/onboarding_tone.k) 补齐全部 16 个构建器、持久 `name_ed`/`email_ed`、空格裁剪与非空非法红框校验、带 `10×10` 描边圆形滑块钮的双蓝轴、单色 `32×20` 开关与完整右侧滑移预览。[八组回归测试](../../tests/onboarding_tone_test.k) 移植全部 Rust 单测并覆盖键盘方向键切换。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Tone`/`Reply length` 分段条与蓝色圆钮轴线、单色交接开关及右侧滑移定位的 `Test chat`（`Plan / Refund / Security`）和下方双卡逐像素对齐。
- 动效核对：两条轴线圆钮与输入焦点边框采用 `pro_spring_f32`，3 处分段采用 `pro_pill_indicator`，问答/回复/交接条采用 `pro_view_transition`，交接邮箱采用 `pro_fold`，支持减少动效。
- 交互核对：浏览器实际点击 `Friendly` 与 `Detailed` 观察双轴圆钮平滑移至左右两端，再点击右侧 `Security` 场景标签，验证实时回复更新为对应 `Friendly × Detailed × Security` 完整加密合规回答。

## onboarding-ready

- Rust 参考包括[就绪汇总格式化与步骤跳转路由](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_ready.rs#L122-L624)、[四行可折叠检查清单与实时仪表盘](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_ready.rs#L761-L1985)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/onboarding_ready.rs#L2341-L2420)。[K 页面](../../registry/components/onboarding_ready.k) 补齐全部 16 个构建器、多域名 `+extra` 徽章与 4 行 `pro_fold` 详情、区分步骤的 `Edit` 路由、自主回答（无交接邮箱）分支、真实 `kui::clipboard_write` 与根级 `Enter` 快捷键，且零 `primitives.editor` 依赖。[九组回归测试](../../tests/onboarding_ready_test.k) 覆盖全部 Rust 单测与交互路径。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，绿色 `Launch checklist 4 of 4 verified` 条、四行核对清单、`Starter prompt` 卡片、`Open dashboard ->` 与双复制按钮及右侧 `Overview/Conversations/Knowledge/Settings` 仪表盘完全对齐。
- 动效核对：绿色进度条使用 `pro_spring_bar_keyed`，页签与提示词采用 `pro_pill_indicator`，问候语与仪表盘正文使用 `pro_view_transition`，四行清单采用 `pro_fold`，入场执行 `420ms` 滑移，底部采用 `pro_timed_toast`。
- 交互核对：浏览器实际点击 `Pricing` 提示词同步更新说明与右侧问候语，点击 `Knowledge` 切换右侧仪表盘页签，再点击 `Copy embed` 写入系统剪贴板并弹出右下角深色 `✓ Widget snippet copied to clipboard` 提示条。

## settings-general

- Rust 参考包括[工作区值模型、Slug 清洗与 2000 字上下文校验](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_general.rs#L36-L507)、[加载骨架、表单卡片与危险区删除确认](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_general.rs#L718-L1682)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_general.rs#L1702-L1785)。[K 页面](../../registry/components/settings_general.k) 改用正式 `AppShell`（`AppShellPreset.Settings` 含 `< Settings` 返回栏、`Personal`/`Workspace` 双分组、`Alex Morgan` 底栏与手机抽屉）+ `standalone`，引入 `LongEditor`（4096 字节上限）与 `utf8_char_count` 真实支持 2,000 字符上限与超限红框拦截。[七组回归测试](../../tests/settings_general_test.k) 覆盖全部 Rust 单测、快捷键与双端布局。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，侧栏图标与选中态、`760px` 居中内容列、工作区图标/名称/URL 卡片、`0 / 2,000` 公司上下文与危险区卡片逐像素一致；容器窄于 `600px` 时各行自动垂直堆叠全宽输入框。
- 动效核对：上下文展开高度（`84 <-> 184`）与底部留白采用 `pro_spring_f32`，删除确认抽屉采用 `pro_fold`，未保存浮动保存栏采用 `pro_phase`，加载切换采用 `pro_view_transition` 与 `pro_skeleton_bar_shimmer`，支持减少动效。
- 交互核对：浏览器实际在 `Workspace name` 输入 ` Labs` 变为 `Acme Labs`，立即浮现底部 `Unsaved changes | Discard | Save changes` 悬浮栏；再点击 `Delete workspace` 平滑展开 `Type Acme to confirm / Cancel / Delete Acme` 确认抽屉；单元测试覆盖 `Cmd/Ctrl+S` 保存与页面级 `Escape` 关闭。

## settings-profile

- Rust 参考包括[个人资料模型、首字母与 500 字上下文校验](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_profile.rs#L69-L621)、[定位悬浮下拉框与内联密码抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_profile.rs#L859-L2392)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_profile.rs#L2412-L2495)。[K 页面](../../registry/components/settings_profile.k) 绑定正式 `AppShellPreset.Settings`（保存后实时同步底栏用户名与邮箱）、持久 `Editor`/`LongEditor`（邮箱 `Change` 自动全选、密码掩码与显隐切换、500 字 Unicode 计数）及 `place_flyout` 悬浮浮层下拉框。[六组回归测试](../../tests/settings_profile_test.k) 覆盖全部 Rust 单测、悬浮下拉键盘导航与双端布局。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，信息提示框、`AM` 圆形头像、姓名/角色/邮箱卡片及 `Time preferences` 卡片逐像素一致；手机端自动垂直堆叠全宽控件且无重叠。
- 动效核对：悬浮下拉框与未保存保存栏采用 `pro_phase` + `pro_view_transition`，密码抽屉采用 `pro_fold`，底部留白采用 `pro_spring_f32`，加载态采用 `pro_skeleton_bar_shimmer`。
- 交互核对：浏览器实际点击 `Role` 下拉框，验证 8 项选项菜单通过 `place_flyout` 悬浮展开于卡片上方且零排版抖动；单元测试同步覆盖下拉框 `Down`/`Up`/`Return`/`Escape` 与外部点击关闭、500 字超限拦截、`Cmd/Ctrl+S` 保存与密码更新。

## settings-preferences

- Rust 参考包括[模型过滤、1500 字指令与记忆生命周期](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_preferences.rs#L153-L929)、[5 槽余弦自动模型滚轮与悬浮选择器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_preferences.rs#L1193-L2811)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_preferences.rs#L3378-L3487)。[K 页面](../../registry/components/settings_preferences.k) 绑定 `AppShellPreset.Settings`，实现真实 60fps 时间驱动 5 槽余弦 `Auto Model Wheel`（自动过滤禁用模型）、持久 `LongEditor` 双指令框（真实 1,500 字校验与超限拦截）、`place_flyout` 悬浮选择器（含 6 国旗 SVG）、单色 `pro_switch_aria` 开关与动态 16 项 `SavedMemory`。[六组回归测试](../../tests/settings_preferences_test.k) 覆盖全部 Rust 单测与动效/键盘路径。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Models` 卡（Claude 日轮图标、`Get more out of your plan with Auto` 横幅、GPT Image 2）、`Language`（英国国旗）、`Appearance`（`System | Light | Dark`）、单色开关及 3 列 `Chat tools` 卡逐像素对齐；手机端所有行、Auto 横幅和 3 列工具卡自动纵排。
- 动效核对：Auto 5 槽滚轮按 `2200ms/560ms` 节拍连续平滑滚动并在减少动效下静止，外观分段使用 `pro_pill_indicator`，指令高度与透明度使用 `pro_spring_f32`，记忆关闭提示使用 `pro_fold`，右下角使用 `pro_timed_toast`。
- 交互核对：浏览器实际点击 `Switch to Auto`，立即切换为 `Default model: Auto`、展开实时 5 槽余弦模型滚轮（`Gemini 2.5 Pro / DeepSeek R2 / Claude Sonnet 5.5 / Claude Opus 4.6 / GPT-5.4`）并弹出右下角 `✓ Default model updated` 提示条。

## settings-models

- Rust 参考包括[模型默认回退对账、搜索过滤与 BYOK 掩码](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_models.rs#L302-L813)、[5 槽动态滚轮、自定义模型与访问控制折叠条](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_models.rs#L1043-L3124)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_models.rs#L3191-L3242)。[K 页面](../../registry/components/settings_models.k) 绑定 `AppShellPreset.Settings`（`Sparkles` 图标），实现关闭默认模型自动回退至 `Auto` 的 `reconcile_model_defaults`、动态 16 项真实 BYOK 密钥（掩码/显隐/测试/移除）、多条动态自定义模型、展开式 `pro_fold` 权限分段条、12 星欧盟旗与全彩供应商标识。[九组回归测试](../../tests/settings_models_test.k) 覆盖全部 Rust 单测与全功能交互。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Defaults` 卡（含 `How Auto works` 与 5 槽模型滚轮、`Image model`、`Fallback routing`）、`All/Chat/Image/Custom` 工具条、欧盟托管标识与 `Anthropic 3/3 on` 进度条逐像素一致；手机端自动堆叠并隐藏进度条与日期辅助列。
- 动效核对：9 处折叠面板采用 `pro_fold`，3 处分段切换采用 `pro_pill_indicator`，模型列表切换采用 `pro_view_transition`，供应商进度采用 `pro_spring_bar_keyed`，滚轮平滑滑移，支持减少动效。
- 交互核对：浏览器实际点击 `+ Custom model` 展开 `Add custom model` 内联表单（含模型名/端点持久化输入框与 `Chat | Image` 分段胶囊）；单元测试验证关闭默认模型回退 `Auto`、BYOK 增删测显、权限条、`/` 聚焦搜索与 `Escape` 关闭。

## settings-members

- Rust 参考包括[席位统计、筛选与成员/团队模型](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_members.rs#L230-L584)、[批量操作、行内折叠条与四类空状态](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_members.rs#L661-L2593)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_members.rs#L2655-L2679)。[K 页面](../../registry/components/settings_members.k) 绑定 `AppShellPreset.Settings`，支持动态 32 成员与 16 团队、表头全选/半选复选框、含 `Change role` 的批量条、行内 `Role`/`Plan`/`...`（含 2FA 切换、撤销邀请与自我保护）折叠条、可点击 `Usage & limits` 跳转账单与动态域名自动加入。[九组回归测试](../../tests/settings_members_test.k) 覆盖全部 Rust 单测与交互流程。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，三列统计卡（`6 / 6 of 10 / 2`）、蓝色 `Usage & limits` 提示条、搜索与工具条以及带全选框、`2FA` 徽章、橙色 `81%` 用量条与 `...` 按钮的成员表逐像素一致；窄于 `720px` 时自动堆叠统计卡并隐藏 `Plan`/`Usage` 列。
- 动效核对：页签与邀请角色采用 `pro_pill_indicator`，6 处抽屉/批量/行内菜单采用 `pro_fold`，名册切换采用 `pro_view_transition`，席位与用量条采用 `pro_spring_bar_keyed`，支持减少动效。
- 交互核对：浏览器实际点击 `Invite members` 平滑展开 `Invite people to Acme` 内联表单（含邮箱输入框、`Owner/Admin/Member/Guest` 胶囊、`Enter sends · Esc closes` 提示）；单元测试覆盖多条邀请校验/去重/撤销、全选批量改角色、2FA 切换、多团队创建与 `/`、`Escape` 快捷键。

## settings-subscription

- Rust 参考包括[月付/年付计费与待结账单计算](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_subscription.rs#L105-L501)、[四项用量条、套餐对比与发票历史](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_subscription.rs#L603-L3045)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_subscription.rs#L3078-L3147)。[K 页面](../../registry/components/settings_subscription.k) 绑定 `AppShellPreset.Settings`，补齐持久地址/银行卡独立草稿编辑器（取消回退、4 位数字过滤）、动态存储容量格式化、`>=85%` 橙色告警阈值、16 条动态发票与全部跨页跳转入口（`+`、`Manage members`、BYOK、`Manage workflows`、预览账单眼图标）。[七组回归测试](../../tests/settings_subscription_test.k) 覆盖全部 Rust 单测与交互边界。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Pro plan` 与 `Upcoming bill $294` 概览卡、四项用量条（`Seats 6/10`、`Credits 34,000/50,000`、`Storage 42.6 GB/100 GB`、`Agent runs 2,310/2,500` 橙条）、`Monthly / Yearly -20%` 胶囊与 `Team / Business` 套餐卡逐像素一致；窄于 `760px` 时自动堆叠并折叠账单辅助列。
- 动效核对：4 处折叠明细（账单明细、工作流档位、对比表、新增银行卡）采用 `pro_fold`，计费周期胶囊采用 `pro_pill_indicator`，6 处价格/编辑/历史切换采用 `pro_view_transition`，4 条用量采用 `pro_spring_bar_keyed`。
- 交互核对：浏览器实际点击 `Yearly -20%` 与 `Show details`，验证价格即时切至 `$39 per member / month, billed annually (-20%)`、总账更新为 `$2,808` 并展开 `6 × Pro ($39/mo) $234 / Workflows add-on $0` 明细；单元测试同步验证地址编辑取消回退、卡号 4 位过滤与 `Escape` 关闭。

## settings-notifications

- Rust 参考包括[动态通知矩阵、批量覆写与夜间时段判定](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_notifications.rs#L58-L830)、[悬浮下拉选择器与静音时段表单](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_notifications.rs#L954-L2348)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_notifications.rs#L2376-L2466)。[K 页面](../../registry/components/settings_notifications.k) 绑定 `AppShellPreset.Settings`，使用 `pro_switch_aria` 彻底消除三处开关重复标签，改用动态 16 项通知数组、`time_is_night` 动态日月图标与 `place_flyout` 悬浮下拉选择器，零 `editor`/`clipboard` 依赖。[八组回归测试](../../tests/settings_notifications_test.k) 覆盖全部 Rust 单测与键盘操作。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Digest` 卡（单色开关与 `08:00` 触发器）、`All (8) / Email (7) / Mobile (5) / Inbox only (0)` 筛选条与 8 行事件渠道列表逐像素一致，手机端行与下拉按钮自动垂直全宽堆叠。
- 动效核对：`Send at` 与静音时段 `Schedule` 行采用 `pro_fold`，悬浮下拉框采用 `pro_phase` 淡入位移，筛选条采用 `pro_pill_indicator`，4 处视图切换采用 `pro_view_transition`，底部采用 `pro_timed_toast`。
- 交互核对：浏览器实际点击 `Send at 08:00` 下拉框，验证浮层菜单（`07:00–17:00` 太阳图标、`18:00` 月亮图标与 `08:00 ✓`）悬浮于卡片之上且零布局抖动；单元测试验证下拉框 `Down`/`j`/`Up`/`k`/`Return`/`Escape`、批量覆写与空态恢复默认。

## settings-privacy

- Rust 参考包括[会话保护、共享范围统计与隐私开关](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_privacy.rs#L81-L776)、[Cookie 抽屉、动态访问柱条与危险区](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_privacy.rs#L789-L2733)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_privacy.rs#L2752-L2827)。[K 页面](../../registry/components/settings_privacy.k) 绑定 `AppShellPreset.Settings`，全部 5 个单色开关切换为 `pro_switch_aria` 消除重复文案，改用动态 16 项会话与共享数组、真实 `kui::clipboard_write` + `1.8s` 自动过期、动态最大访问量柱条、悬停显现撤销键与 `Open chats` 空态跳转。[九组回归测试](../../tests/settings_privacy_test.k) 覆盖全部 Rust 单测与交互边界。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Data and cookies`（`2/5` 遥测条）、`Emails` 与 `Active sessions` 卡逐像素一致；手机端自动堆叠按钮、`112px -> 80px` 缩窄遥测条并精简共享链接复制键。
- 动效核对：Cookie 抽屉、导出横幅与删除确认采用 `pro_fold`，`Sign out others` 退场采用 `pro_phase`，共享范围分段采用 `pro_pill_indicator`，3 处区块切换采用 `pro_view_transition`，遥测与访问条采用 `pro_spring_bar_keyed`。
- 交互核对：浏览器实际开启 `Ad measurement` 开关并点击 `Manage cookies`，验证单色开关切换无重复文案、Cookie 抽屉平滑展开（`Essential cookies` / `Functional preferences` / `Performance & crash reports`）、计数升为 `3/5` 且右下角弹出 `✓ Ad measurement enabled` 提示条；单元测试覆盖真实剪贴板 `1.8s` 过期与优先级 `Escape` 关闭链。

## settings-security

- Rust 参考包括[域名与 IPv4/IPv6 CIDR 严格校验](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_security.rs#L38-L318)、[安全态势、SAML SSO 与允许列表](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_security.rs#L489-L3092)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/settings_security.rs#L3117-L3203)。[K 页面](../../registry/components/settings_security.k) 绑定 `AppShellPreset.Settings`，全部 3 个单色开关采用 `pro_switch_aria` 并在无已验证域名时拦截锁定闪烁，支持 16 项动态域名与 16 项带标签 IPv4/IPv6 CIDR（自动补 `/32`、`/128`）、持久自动聚焦编辑器与失焦保存 Metadata、真实剪贴板 `1.8s` 过期及 `place_flyout` 会话时长浮层。[九组回归测试](../../tests/settings_security_test.k) 覆盖全部 Rust 单测与快捷键。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Workspace security posture: 2/4` 卡片、`Email domains`（`acme.com Verified`、`acme.io Pending Verify`、DNS TXT 提示）、`Join by domain` 与 `Sign-in` 区块逐像素对齐；手机端缩窄态势条并垂直堆叠标题、表单、IdP 与危险区。
- 动效核对：6 处面板（新增域名、DNS TXT、2FA 提示、IdP、新增网段、全部登出确认）采用 `pro_fold`，锁定区透明度采用 `pro_spring_f32`，会话下拉采用 `pro_phase`，3 处主体切换采用 `pro_view_transition`，态势条采用 `pro_spring_bar_keyed`。
- 交互核对：浏览器实际点击 `acme.io` 的 `Verify` 按钮，验证徽章转为绿色 `Verified`、DNS TXT 自动收起并弹出 `✓ acme.io verified` 提示条；再点击 `+ Add domain` 平滑展开并自动聚焦 `company.com` 输入框（带实时竖线光标）；单元测试同步覆盖 IPv4/IPv6 CIDR 校验、锁定开关拦截与全局 `Escape` 优先级链。

## analytics

- Rust 参考包括[指标方向判定、非线性周期缩放与事件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/analytics.rs#L42-L611)、[三张实测宽度可悬停刷选曲线图](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/analytics.rs#L801-L1231)和[六档断点、加载骨架与单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/analytics.rs#L1233-L2629)。[K 页面](../../registry/components/analytics.k) 改用正式 `AppShell`（含 `Channels` 分组、侧栏推广卡与重复点击清除筛选）、`pow(0.82)`/`pow(0.85)` 缩放、`parse_metric_magnitude` 动态明细条、7 日刻度悬停提示浮窗与 `standalone` 模式，零 `editor`/`flyout` 依赖。[七组回归测试](../../tests/analytics_test.k) 覆盖全部 Rust 单测与交互/断点。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，4 张 KPI 卡（含微柱图与绿色 `▼ 0.3%` 退款率）、4 曲线 `Revenue by channel`、`Revenue breakdown` 斑马行微折线、`Top products`/`Sessions`/`AOV` 逐像素对齐；手机端 2×2 KPI 卡与堆叠全宽图表无重叠。
- 动效核对：KPI 微柱图使用 `pro_spring_f32`，渠道图例与周期浮层使用 `pro_pill_indicator` 与 `pro_phase`，面板切换使用 `pro_view_transition`，明细/商品条使用 `pro_spring_bar_keyed`，底部采用 `pro_timed_toast`，均支持减少动效。
- 交互核对：浏览器实际悬停 `Revenue by channel` 图表中心，即时绘制垂直参考线、4 个彩色描边圆点与浮窗读数（`Mar 6 | Online store $4.60k | Marketplace $4.80k | Wholesale $1.50k | Subscriptions $2.10k`）；单元测试同步覆盖 3 张图表键盘 `Left`/`Right`/`Escape` 刷选、`1/2/3/4` 切周期与空态 `Connect store`。

## crm

- Rust 参考包括[商机阶段概率、动态公司/活动日志与撤销栈](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/crm.rs#L209-L1146)、[内联单元格编辑、选择器、5 字段新建器与排序](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/crm.rs#L1247-L3285)和[工作区检查器与单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/crm.rs#L3364-L4294)。[K 页面](../../registry/components/crm.k) 绑定正式 `AppShell` + `340px` 可调宽 `inspector_panel`，实现 6 个持久 `kui::Editor`、4 视图内联编辑、`Category`/`Owner`/`Stage` 选择器、32 步真撤销/重做栈、按公司独立的活动日志、动态 `+ Add row`、列排序与四类空状态。[十二组回归测试](../../tests/crm_test.k) 覆盖全部 Rust 单测与全功能交互。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Sales / Head of Sales` 顶栏、4 视图标签、10 家公司多色标识与彩色分类/阶段徽章、`+ Add row` 和底右编辑提示逐像素对齐；手机端预留侧栏按钮间距并按比例排布列宽。
- 动效核对：5 处页签/筛选/阶段采用 `pro_pill_indicator`，Deals KPI/工具栏/新建器采用 `pro_fold`，表/看板与检查器采用 `pro_view_transition`，浮层采用 `pro_phase`，胜率条采用 `pro_spring_bar_keyed`，支持减少动效。
- 交互核对：浏览器实际点击 `+ Add row`，表尾立即插入 `New Company 11` 并自动进入蓝框内联编辑态（带实时竖线光标），顶栏浮现 `Undo / Redo` 图标且右下角弹出 `✓ Added new row` 提示条；单元测试覆盖双击/`Return` 内联编辑、32 步 `Cmd/Ctrl+Z`/`Shift+Z`、三类选择器、排序、半选批量删除与每家公司独立日志。

## evals

- Rust 参考包括[25 条用例评测分布、7 块提示词 Diff 与模型映射](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/evals.rs#L126-L1033)、[实测趋势图、分词划线 Diff 与 1.8 秒跑测动画](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/evals.rs#L1379-L2993)和[浮层菜单与单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/evals.rs#L3045-L3418)。[K 页面](../../registry/components/evals.k) 绑定正式 `AppShell`（`Prompts` 分组）+ `370px` `inspector_panel`，修复闲置导航归零缺陷，补齐 1.8 秒动态跑测、实测宽度交互趋势图、逐词折行红删除线 Diff、筛选态检查器上下条与悬浮版本/模型菜单，零 `editor` 依赖。[八组回归测试](../../tests/evals_test.k) 覆盖全部 Rust 单测与交互。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，4 张指标卡（`92%`、`4.6/5`、`1.2s`、`$1.84`）、`Pass rate by version`（`v1/v7/v12`）、逐词删除线与绿色新增 Diff 卡片及 25 行评测表逐像素一致；手机端 2×2 指标卡与堆叠卡片排版清晰。
- 动效核对：点击 `Run eval` 驱动 `1.8s` 顶栏 2px 进度条与行状态渐进更新（减少动效下即时完成），活动 Diff 审阅条采用 `pro_fold`，筛选/菜单采用 `pro_pill_indicator` 与 `pro_phase`，切换采用 `pro_view_transition`。
- 交互核对：浏览器实际点击右上角 `Run eval`，捕获运行中间帧（顶栏 `Running 7/25...`、`▷ Running...` 按钮与蓝色进度条）；单元测试同步覆盖趋势图悬停/点选版本、`[`/`]`/`y`/`n` 逐块审批与 `Undo`、筛选态检查器切换及悬浮版本/模型菜单外部点击关闭。

## files

- Rust 参考包括[文件夹/模板模型、四列真排序与筛选](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/files.rs#L163-L1096)、[三处持久编辑器、悬浮类型筛选与响应式网格](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/files.rs#L1232-L3425)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/files.rs#L3441-L3496)。[K 页面](../../registry/components/files.k) 绑定 `AppShellPreset.Chat`（移除臆造 Search 项并修复导航归零）+ `348px` Quick Look `inspector_panel`，补齐 3 个持久 `kui::Editor`（文件夹搜索、模板搜索、内联重命名）、四列网格/列表真实排序、动态创建、悬浮 Type 浮层、网格末行补齐占位及 `<620px` 隐藏列表辅列。[十组回归测试](../../tests/files_test.k) 覆盖全部 Rust 单测与键盘操作。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，`Workspace storage 15.0 MB / 25.0 MB`、`FOLDERS 4`、`Search folders...`、`+ Create folder` 与 4 张微缩 PDF/XLS/DOC 模板卡逐像素对齐；手机端自动切为 1 列卡片且无孤卡拉伸。
- 动效核对：`Learn more` 卡片采用 `pro_fold`，标签/网格列表切换/类型菜单采用 `pro_pill_indicator` 与 `pro_phase`，视图与 Quick Look 采用 `pro_view_transition`，存储条采用 `pro_spring_bar_keyed`，支持减少动效。
- 交互核对：浏览器实际点击文件夹卡片确认选中高亮响应；单元测试覆盖搜索/清除、四列真排序、连续新建 0 文件文件夹空预览、内联重命名、悬浮 Type 菜单、Quick Look 及 `j`/`k`/`/`/`v`/`Space`/`Return`/`r`/`Backspace`/`Escape` 全快捷键。

## folder

- Rust 参考包括[预设文件夹、动态上传删除与多轮线程](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/folder.rs#L89-L1014)、[文件预览/指令编辑/悬浮 More 与 Share 浮层](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/folder.rs#L1172-L2600)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/folder.rs#L2674-L2709)。[K 页面](../../registry/components/folder.k) 绑定 `AppShellPreset.Chat`（`Q3 Campaign` 激活）+ 初始关闭的 `364px` `inspector_panel`，补齐 3 个持久编辑器（多轮 `InlineMulti` 对话、`LongEditor` 项目指令、内联文件夹/文件重命名）、任意上传文件删除、悬浮 `More`/`Share` 浮层（零重复开关文案）、可点击返回面包屑与末行占位 4 列网格。[九组回归测试](../../tests/folder_test.k) 覆盖全部 Rust 单测与全功能交互。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，初始右侧检查器关闭，5 张文件卡按 4 列排布且第 5 张 `Results-Q2` 齐整居于第二行首列；手机端切为单列卡片与 `pl(50)` 顶部避让。
- 动效核对：指令编辑器采用 `pro_fold`，检查器与线程页签采用 `pro_pill_indicator`，`More`/`Share` 浮层采用 `pro_phase`，网格/预览/消息采用 `pro_view_transition`，底部采用 `pro_timed_toast`。
- 交互核对：浏览器实际点击 `Campaign-Brief` 卡片，右侧 `364px` 检查器平滑滑出并展示 `Preview | Folder assistant`、微缩文档卡、摘要清单、占比条与 `Work in folder / Rename / Delete`；单元测试同步覆盖多轮问答与 `+` 新线程、指令编辑、重命名、上传并删除上传文件及全快捷键。

## integrations

- Rust 参考包括[22 项集成与每项独立 OAuth 范围模型](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integrations.rs#L133-L790)、[搜索、请求弹窗、无框多色图标与 340px 检查器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integrations.rs#L824-L2024)和[单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integrations.rs#L2037-L2084)。[K 页面](../../registry/components/integrations.k) 绑定 `AppShellPreset.Chat` + `340px` 圆角内嵌 `inspector_panel`，补齐搜索与 `w(276)` 悬浮请求弹窗双持久编辑器、每项独立权限范围开关（`pro_switch_aria` 彻底消除重复标签）、动态 `format_more_label` 及无框多色品牌标识（修复 Figma 38:57 比例与暗色 GitHub/Typeform 描边）。[十组回归测试](../../tests/integrations_test.k) 覆盖全部 Rust 单测与交互。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，2 列 `gap(32)` 集成清单、无框多色 Slack/Notion/Figma/HubSpot/Google 标识、`Stripe, Zapier and 2 more >` 徽标与 `Search integrations... / + Request` 逐像素一致；手机端与开启检查器时平滑折为单列。
- 动效核对：状态筛选采用 `pro_pill_indicator`，请求弹窗与分组展开采用 `pro_fold` + `pro_phase`，列表与检查器采用 `pro_view_transition`，权限计数条采用 `pro_spring_bar_keyed`，支持减少动效。
- 交互核对：浏览器实际点击 `Slack` 行，右侧 `340px` 检查器平滑展开（`Slack ● Connected`、`Workspace connection` 单色无重字开关、`Webhook & sync status Ping`、`Permissions & scopes 3/3` 绿条与 3 项独立范围开关、`× Disconnect Slack`）且主区自动重排为单列；单元测试覆盖搜索/重置、请求表单校验、独立范围切换与全快捷键。

## brand-regions

- Rust 参考包括[175 国多环世界地图几何与射线命中检测](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/brand_regions.rs#L317-L1242)、[质心锚定浮窗、实测位置浮层与分级着色](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/brand_regions.rs#L1345-L2915)和[完整多边形表与单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/brand_regions.rs#L2938-L4048)。[K 页面](../../registry/components/brand_regions.k) 绑定 `Northwind` 5 项 `AppShell`，逐字节移植全部 175 国多环多边形（含阿拉斯加/岛屿与南非内洞）、奇偶射线命中检测、地图画布直接悬停/点击缩放、质心锚定浮窗、精准矢量国旗与 5 处实测边界悬浮菜单，零 `editor`/`flyout` 依赖。[七组回归测试](../../tests/brand_regions_test.k) 覆盖全部 Rust 单测与交互。
- 布局核对：1280 × 760 深色桌面与 390 × 760 深色手机并排比对 Rust 与 K，顶部下划线页签、周期/筛选工具条、带左下角 `Low — 64.1%` 图例的分级世界地图及右侧 16 国排名与矢量国旗完全对齐；窄于 `540px` 时上下堆叠无裁切。
- 动效核对：顶部页签使用 `pro_underline_indicator`，周期与指标使用 `pro_pill_indicator`，地图视口缩放与质心浮窗使用 `pro_spring_f32`，5 处浮层与浮窗使用 `pro_phase`，国家条使用 `pro_spring_bar_keyed`，指标切换使用 `pro_view_transition`。
- 交互核对：浏览器实际悬停右侧 `Mexico` 行，地图上墨西哥即刻亮蓝高亮且质心旁平滑浮出 `Mexico Nov 23 | Visibility 64.1% | Share of voice 51.2% | Positive sentiment 70.4%` 卡片；单元测试覆盖射线命中、点选缩放、5 处实测浮层及 `Left`/`Right`/`Down`/`Up`/`Home`/`End`/`Return`/`Escape` 键盘导航。

## prompt-explorer

- Rust 参考包括[UTF-16 确定性趋势算法、前缀联想排序与模式事件](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/prompt_explorer.rs#L177-L1410)、[160×88 多层流动极光头图与批量自动增高编辑器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/prompt_explorer.rs#L425-L2970)和[悬浮联想与单元测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/prompt_explorer.rs#L2972-L3184)。[K 页面](../../registry/components/prompt_explorer.k) 绑定 `Northwind` 5 项 `AppShell`，逐位复刻 `deterministic_trend`（UTF-16 哈希 + 舍入）、160×88 实时流动极光栅格图、持久 `LongEditor` 批量多行自动增高（支持 24 条、`⌘/Ctrl+Enter` 提交与末行替换）、锚定输入框底部的悬浮联想、提交初始关闭检查器与单色 `Bulk analysis` 开关。[十组回归测试](../../tests/prompt_explorer_test.k) 覆盖全部 3 项 Rust 单测与完整交互。
- 布局核对：1280 × 760 浅色桌面与 390 × 760 深色手机并排比对 Rust 与 K，蓝紫流动极光头图、居中白色悬浮输入卡与底部双栏 `Popular Keywords` / `Trending Keywords`（含微折线与升/降切换）逐像素对齐；手机端堆叠为单栏并隐藏 `<620px` 微折线。
- 动效核对：极光头图在非减少动效时以 30Hz 缓存持续漂移，模式/趋势/联想使用 `pro_pill_indicator`，边框焦点与图标色调使用 `pro_spring_f32`，结果卡与引擎明细使用 `pro_fold`，联想浮层使用 `pro_phase`，趋势切换使用 `pro_view_transition`。
- 交互核对：浏览器实际在输入框键入 `geo`，输入框下方无缝浮现 `Relevant searches`（`geo 133k -2.1k`、`geo vs seo 28.4k +3.3k`）且下方两栏卡片零位移抖动；单元测试同步覆盖 24 条批量分析、末行替换、检查器点击展开与 `/`/`Escape`/`Up`/`Down`/`Return`/`Cmd+Return` 全快捷键。
