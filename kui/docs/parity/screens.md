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
