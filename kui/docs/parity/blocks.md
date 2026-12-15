# 业务区块逐项核对记录

基准是本机 KUI 仓库 `1bc549e` 编译出的 Rust GPUI Web 版。下文坐标、尺寸均以 CSS 像素为单位，原点在组件预览区左上角。K 版通过网站的实时服务驱动，测试文件还会注入指针、键盘或时间变化。记录只覆盖列出的场景。

## task-board

- [Rust 任务状态及拖动](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/task_board.rs#L856-L1226) · [卡片和抽屉](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/task_board.rs#L1316-L2292) · [K 实现](../../registry/components/task_board.k) · [回归用例](../../tests/task_board_test.k)
- 在 894 宽的深色预览中，两版看板起点均为 (18, 18)，宽 858，高 488。NW-224 的位置为 (34, 96)，Rust 为 194 × 118，K 为 193.75 × 117.9。详情宽 336，左边缘相差约 1。390 宽时核对了 232 宽的列和横向滚动。
- 用可控时钟检查抽屉进入和中途反向关闭。浏览器中在详情里全选并修改标题，在窄屏用回车新增 NW-235，再横向滚动到 Done。测试另覆盖拖动换列、快捷键和删除。
- K 当前每个实例最多 128 个任务，编辑字段使用定长缓冲区。圆角依 KUI 规范保留 8。字体、图标及拖动曲线尚未逐帧量化。

## pricing-plans

- [Rust 计费和卡片](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/pricing_plans.rs#L674-L1214) · [对比表及自适应布局](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/pricing_plans.rs#L1215-L1710) · [K 实现](../../registry/components/pricing_plans.k) · [回归用例](../../tests/pricing_plans_test.k)
- 894 × 870 深色预览中，方案容器均为 (37, 172)，宽 820，高 605。首卡左边缘 42，按钮顶边 308。390 宽时首卡宽 358，左边距 16。两版窄屏测量时计费状态不同，首卡纵坐标相差约 2。
- 在浏览器切换为月付时，K 显示过 29、94、237，随后稳定在 30、99、249。测试检查滚动中途反向及收起详情时的高度变化。按 D、C 核对详情和对比表，再选 Growth 验证演示提示及自动消失。
- 四档、自定义货币、空态通过 K 用例验证。试用仅触发组件事件和本地提示。折叠曲线和文字基线仍可能有小幅差异。

## app-directory

- [Rust 搜索和焦点](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_directory.rs#L1051-L1252) · [分类、卡片和授权](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_directory.rs#L1253-L1899) · [响应式布局](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/app_directory.rs#L1988-L2546) · [K 实现](../../registry/components/app_directory.k) · [回归用例](../../tests/app_directory_test.k)
- 在 390、894、1120 宽的浏览器中对照两版。调整标题行距后，K 首卡依次为 (16, 273) 358 × 164、(36, 239) 405 × 164、(252, 199) 269.3 × 184。560 及以下单列，超过 960 为侧栏加三列。搜索 Google 显示三个结果，最后一行保留空列。修复了过滤后内容整体下移。
- 浏览器中悬停 Slack 后按钮变红并显示 Disconnect。打开 Stripe 后输入虚构文本，切换 OAuth，观察到滑块和权限说明的中间帧。点击遮罩下方的 Slack 只关闭弹窗。K 的 API 弹窗为 (247, 418) 400 × 274，OAuth 为 (247, 405) 400 × 300，与旧版纵向相差约 1 至 2 像素。
- 测试覆盖中英文搜索、斜杠聚焦、清空、筛选交集、目录恢复、遮罩隔离、回车确认、断开、菜单开合与提示悬停暂停。菜单绘制在卡片上方，避免旧 Web 版部分选项被遮住。
- 演示不接入 OAuth 或凭证服务，K 组件仅保留演示掩码，文案已明确提醒不要输入实际密钥。当前上限为 48 个应用和 32 个分类入口。共享提示条按 Rust 的 2.6 秒计时，看板和订阅方案依各自业务逻辑在 2.45 秒清除。

## agent-gallery

- [Rust 选中和输入](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_gallery.rs#L1245-L1441) · [面板及工作区](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_gallery.rs#L1442-L2420) · [轨道几何](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_gallery.rs#L2579-L2962) · [K 实现](../../registry/components/agent_gallery.k) · [回归用例](../../tests/agent_gallery_test.k)
- 390、760、894 宽时，展开面板分别是 278 × 356、624 × 436、496.17 × 468，起点分别为 (56, 111)、(68, 117)、(198.915, 137)。核对了全部 28 组趋势序列。窄屏只显示两项指标，英文使用旧版的 Inter 轮廓，中文竖排。
- 两版浏览器中均观察了 Churn watch 切到 Onboarding coach 时两个工作区同时可见的中间帧。用时钟测试 0.46 秒弹簧的中途反向、总宽守恒和最终居中。还测了首尾循环、四个页签和编辑框方向键。
- 桌面回车提交 Check churn，手机点击提交 Welcome。备注按智能体隔离，新备注排在前面。原版的搜索提示及 All / Rules 仅展示和切换标签。新建智能体只发事件和演示提示。
- K 保留了首屏裁切并允许内部滚动到编辑区和备注，避免窄屏下按钮无法触达。采用 8 像素圆角，限制为 20 个智能体、96 条备注，每条最多 256 字节。高光、抗锯齿和部分换行仍有差异。

## kpi-board

- [Rust 曲线与读数](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kpi_board.rs#L269-L779) · [原始数据](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kpi_board.rs#L780-L1300) · [业务逻辑与布局](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kpi_board.rs#L1490-L2826) · [K 实现](../../registry/components/kpi_board.k) · [回归用例](../../tests/kpi_board_test.k)
- 在 894 宽的两版浏览器里检查了 30 天初值。总交易额 149,350，新增客户 1,319，流失率 1.92%，销量 370。悬停 (320, 487) 读到 Nov 11 当天的 4,980 和 4,120。切换 Pro 分组得到 $86.6k，再切到 7 天得到 $19.7k，End 定位到 Nov 24 PM。
- 根据截图修正了卡片行高。K 在 894 宽时首卡为 (32, 80) 268.67 × 196，下方两卡从 y=288 开始。760 宽时授权卡移至 y=617。390 宽时统计卡改成单列，宽 358，交易额卡移至 y=684。
- 7 天、30 天、90 天、12 个月的实际采样点数为 14、30、26、24。用例覆盖总和、平均、缺失值、零基数、升降方向、单复数、指针读数、键盘、分组、空态和演示事件。用时钟验证 0.56 秒入场、0.30 秒曲线重采样、中途再次切换和减少动态效果。
- 目前自定义数据支持 8 个周期、每条序列 64 个点和 3 个统计卡位。预置 Pro / Team 分组按源码对每天的值分别乘系数后取整。自定义分组曲线、任意数量的卡位仍需补齐。顶部收入图的单点提示依原版保留原始点值和后缀组合。

## metrics-dashboard

- [Rust 销售计算](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/metrics_dashboard.rs#L228-L298) · [趋势与悬停](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/metrics_dashboard.rs#L355-L882) · [演示数据](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/metrics_dashboard.rs#L961-L1052) · [布局与交互](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/metrics_dashboard.rs#L1233-L2487) · [K 实现](../../registry/components/metrics_dashboard.k) · [共享曲线](../../registry/components/pro_series.k) · [回归用例](../../tests/metrics_dashboard_test.k)
- 894 宽时首卡 (22, 81) 205 × 102，主图 (22, 193) 850 × 256，排名两列从 y=459 开始。390 宽时四项指标排两行，主图 (14, 333) 362 × 236，排名在 y=577、779。浏览器已分别核对原版和 K 版。
- 180 条逐日记录按 7、30、90 天汇总，季度图以三天为组，用最后一天作标签。两版默认均为 $292,444、4,438 单、$65.90 和 2.1%。原 Rust 注释写了 4,434 单，以逐日求和、官方测试和实际渲染的 4,438 为准。
- 实测连续切换订单、柱状图、上个周期和季度，看到滚动数字与柱形中间帧。季度 12,642 单，Oct 8 为 368 对 354，第一商品 2,781 单，第一渠道 5,815 单。手机切到周退款率，金额 $69,442，订单 1,052，退款率 2.0%。测试覆盖部分历史数据、自定义币种和指标、键盘及导出提示计时。
- 依原版只发出导出事件和确认提示，未生成 CSV。K 当前支持最近 366 条日记录和每个榜单 24 行。不同单位之间快速切换时柱形短暂触顶，原版曲线也是按原值插值。文字栅格和悬停透明度仍可能略有差异。

## invoice-credit

- [Rust 明细、金额及签发](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/invoice_credit.rs#L456-L879) · [单据内容](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/invoice_credit.rs#L933-L2019) · [纸张切换和断点](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/invoice_credit.rs#L2060-L2379) · [K 实现](../../registry/components/invoice_credit.k) · [回归用例](../../tests/invoice_credit_test.k)
- 894 宽时两版发票均为 (107, 88) 680 × 749，草稿贷项单高 671。390 宽的草稿为 (16, 76) 358 × 680，第三行金额 7736.40 可见。窄屏隐藏单价、税率、原账单金额和 PDF 按钮。中文另检查了 320 宽的布局数据。
- 在浏览器点纸边切换、减第二行为 360、取消第三行、键入首行金额 25.75。两版含税冲抵额 462.90，余额 10896.78。中文复验只勾前两行，冲抵 2076.00 后余额 9283.68。点击 INV-2041 和 CN-0117 双向跳转，撤回后保留勾选。测试覆盖翻页反向、逐行展开、恢复全额、折扣、无效单价、币种和只读状态。
- 切换的参数沿用 0.40 秒，按弹簧进度交换前后页。金额滚动中途的不同读数有瞬时舍入差。保留项目规定的 8 像素圆角，标识仍用 K 版矢量图。每份示例最多 64 行，单据只在实例内签发和撤回，PDF 只触发请求事件和提示。

## client-context

- [Rust 切换、编辑器和报告引用](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/client_context.rs#L1008-L1356) · [面板及时间线](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/client_context.rs#L1645-L2549) · [布局及刷新](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/client_context.rs#L2607-L3226) · [K 实现](../../registry/components/client_context.k) · [回归用例](../../tests/client_context_test.k)
- 两版在 894 宽时首张指标卡均为 (28, 76) 202 × 78，主面板为 (28, 164) 838 × 407，编辑区为 (77, 219) 774 × 76。点击报告按钮后编辑区向下展开 38。报告页首项展开时主面板为 (28, 167) 838 × 330。390 宽时主面板从 (16, 282) 开始，编辑区为 (63, 409) 298 × 76。测试还覆盖 680 与 760 附近的换列和筛选布局。
- 在浏览器输入中文并引用 Unit Economics Deep Dive，用 Ctrl 加回车提交。按中文和文件类型同时筛选，切到 Lumen Studio 后检查空态。快速连续点击附件和编辑区再提交，修复前只有笔记，修复后正文、Q3 Board Pack 引用和 Q4_Forecast_Model.xlsx 同时出现。从引用跳到报告，再点财务页的 Cash，确认对应卡片高亮、其余三张变暗。
- K 用例检查客户间的记录隔离、删除、新建、普通回车换行、开关、报告折叠及 0.26 秒时间线动画的中间状态。同步和附件来自本地示例，未连接邮件、云盘或客户系统。当前每实例最多 8 个客户，每位客户 4 个指标、8 份报告和 24 条记录，笔记输入上限 256 字节。窄屏长文会换行，部分条目比旧版更高。折线端点和图标的细节仍有差异。

## mission-control

- [Rust 筛选、事件与操作](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/mission_control.rs#L659-L1228) · [编队和待办](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/mission_control.rs#L1273-L2344) · [K 实现](../../registry/components/mission_control.k) · [回归用例](../../tests/mission_control_test.k)
- 两版在 894 宽时，复盘区为 (18, 80) 858 × 183，编队为 (18, 277) 540 × 440，队列为 (572, 277) 304 × 403。736 宽时队列移到 (18, 731)。390 宽时子任务缩进至 x=56，首张为 (56, 548) 307 × 95。
- 在浏览器悬停 7:36 峰值，核对 Billing、Support lead 与待处理卡片联动。选择 Needs you 后只留三个峰值，回答第二个选项后变成两个，运行数从 3 变为 4。K 用例另检查点击峰值只改事件标记、审批、拒绝、重试、键盘循环和空态，注入时钟检查过滤曲线和窄屏折叠的中间帧与反向。
- 在 760 宽的旧版中，100 宽的子卡放不下完整状态和快捷按钮。K 在编队卡宽度小于 490 且仍分栏时，用状态点代替状态文字，优先保留名称和快捷按钮。每实例最多 32 个智能体、64 个事件，父子关系按两级编队表达，问答支持两个选项。操作只改变本地示例，不会部署、付款或退款。

## mission-timeline

- [Rust 时间线数据](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/mission_timeline.rs#L652-L955) · [事件处理](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/mission_timeline.rs#L1096-L1306) · [泳道和队列](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/mission_timeline.rs#L1542-L2541) · [K 实现](../../registry/components/mission_timeline.k) · [共用曲线](../../registry/components/pro_recap.k) · [回归用例](../../tests/mission_timeline_test.k)
- 两版在 1152 宽时复盘区为 (24, 74) 1104 × 176，泳道卡为 (24, 264) 798 × 395，队列为 (836, 264) 292 × 435。894 宽时队列顶边 673，390 宽时为 763，名称栏从 154 缩为 46。共享时钟包含 7 条泳道、12 个时间块、4 条交接线与 7 个事件。
- 旧版和 K 版均在浏览器悬停并点击 7:36 峰值，本地模拟重试后失败数从 1 变成 0，运行数从 3 变成 4。K 再打开 Team seat price?，从详情快捷处理，运行数变为 5。切换手机宽度保留详情，Esc 收起。注入时间检查任务条增长、重试延伸、详情高度中间值和交接线亮点，并测试手动勾选只影响选中时间块。
- 两款任务组件共用曲线采样与提示层。时间线的完成点为绿色，指挥台为灰色。当前每实例最多 32 条泳道、96 个时间块、64 条交接线及 64 个事件。内置任务与报告数据使用原文，中文界面保留英文任务名。头像图案、圆角与部分字体仍有细微差异，审批和重试均为本地示例。

## live-session

- [Rust 编辑与回复](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/live_session.rs#L700-L875) · [消息与计划](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/live_session.rs#L1082-L2058) · [上下文与布局](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/live_session.rs#L2059-L2740) · [K 实现](../../registry/components/live_session.k) · [回归用例](../../tests/live_session_test.k)
- 1152 宽时，消息区为 (24, 54) 780 × 392，计划卡为 (820, 20) 308 × 237，上下文为 (820, 269) 308 × 267。894 宽时两版首条研究员气泡均为 (50, 205) 490 × 170，写作成员气泡顶边 385，输入区顶边 454。390 宽时成员换行，计划和上下文顶边为 555 和 804。K 版把气泡限制在可用宽度内，避免发送按钮被截断。
- 在浏览器中展开共享文件、打开 CSV、Esc 关闭、点研究员回复。连续输入 24、左移、插入 0、回车后，引用消息与计划同步显示 204，用量从 68.4k 到 69.6k。移除 9.4k 文件后剩 60.2k，再压缩降至 45.4k。K 用例检查文件列表折叠反转、数字中间帧、减少动态效果、焦点、两次发送和不同预览的滚动隔离。计划标题逐字符扫光周期为 1.65 秒。
- 头像、用户气泡宽度和英文断行仍受字体与图标差异影响。会话和附件预览使用本地数据，每实例上限为 12 个智能体、64 条消息、24 个步骤、16 个文件。每次输入最多 256 个 UTF-8 字节。消息发送后自动滚到底部，旧版未显式指定这一步。

## revenue-chat

- [Rust 样本与应答](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/revenue_chat.rs#L251-L505) · [选区与键盘](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/revenue_chat.rs#L622-L1048) · [三种图表](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/revenue_chat.rs#L1282-L2693) · [周期算法](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/revenue_chat.rs#L3474-L3615) · [K 实现](../../registry/components/revenue_chat.k) · [回归用例](../../tests/revenue_chat_test.k)
- 1152 宽时主图 (252, 255) 680 × 266，输入栏顶边 628，框选后移至 684。390 宽时首张指标卡单独一行，下面两张各宽 179。保留选区缩窄后，图表 (12, 389) 366 × 380，追问摘要与编辑框上下排列，底部输入框顶边 913。
- 两版在浏览器框选 W33 至 W36，合计 $428K，同比 +29.3%。K 版反向拖选后缩窄，直接回车产生带区间引用的问题。继续按地区拆分、切换预测，再选 W40 至 W44 得到 $578K。K 测试另核对 Rust 的 W32 至 W34 基准、北美 $412K 与 33% 份额、键盘锚点、Esc、点赞、剪贴板、周期滚动和 260 至 980 毫秒的流式回答。
- 使用原版预置数据与英文关键词分支。模型、审批、语音只更新演示状态。导出沿用 Rust 的固定五行 CSV 样本。浏览器等待剪贴板确认，K 测试读取内存剪贴板。每实例最多 32 条消息，每图最多 32 个点或 8 组柱条，单次编辑上限为 256 个 UTF-8 字节。小视口优先保留输入栏，历史消息在上方滚动。圆角和字体宽度有少量差异。

## run-inspector

- [Rust 数据与汇总](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/run_inspector.rs#L188-L601) · [时钟、选中与重试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/run_inspector.rs#L776-L877) · [调用详情和树](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/run_inspector.rs#L948-L2410) · [K 实现](../../registry/components/run_inspector.k) · [回归用例](../../tests/run_inspector_test.k)
- 对照 1152 宽的两版页面，汇总条 (206, 72) 740 × 139，编排器 (294, 229) 268 × 170，监督节点 (602, 229) 256 × 168，Coder (724, 435) 276 × 317。390 宽时汇总条顶边 90、高 248，三层起点 356、536 和 714。小于 760 宽时切换为缩进列表。
- 浏览器中选中 Coder，按失败筛选、Shift + 空格暂停、重试。费用 $0.11 → $0.12，全局 $0.48 → $0.49，失败数归零，详情高度减少 51。连续两次 Esc 先收起再清除选中。折叠后缩窄仍可展开并改选第一行。K 测试另核对改变调用顺序后的重试、子树汇总、无效输入、120 秒计时上限和中途反转的折叠高度。
- 横向连线与时间线共享绘制函数，调用条扫光周期 1.35 秒，运行中分支的脉冲周期 1.80 秒。每实例最多 24 个智能体、96 次调用。父节点排在子节点之前，较深或超过三个分支的树用纵向布局。中文沿用 K 版任务和调用译文。重试仅复现 Rust 的本地结账测试反馈。

## integration-flow

- [Rust 轨道和光束](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integration_flow.rs#L295-L337) · [交互与绘制](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integration_flow.rs#L578-L1320) · [K 实现](../../registry/components/integration_flow.k) · [四组测试](../../tests/flow_test.k)
- 在浏览器分别暂停两版，760 × 520 的分析中枢从 x 约 58 开始，Slack 位于 (431, 227)。切到 390 × 520 后，Slack 为 (221, 243)，宽约 107。实测暂停后切换尺寸，无需再移动指针即可看到正确布局。原生 GPU 也检查了中文深色和英文浅色。原生截图在本仓库可用 `k run apps/story/main.k --stdlib ../stdlib -- --screenshot integration-flow /tmp/flow.png --width 390 --height 520 --zh --dark` 生成。
- 2.35 秒一个周期，0.55 秒时中心光束走到一半，1.72 秒时卡片向上移，2.36 秒已轮转一格。暂停固定在 0.45 秒。六个椭圆色层做 16 秒漂移，深色关闭白光。背景在高度的 59% 至 97.5% 之间渐隐。K 使用解析渐变，原版使用 160 × 100 的离屏纹理。字体截断、图标和边缘采样有细微差别。
- 浏览器悬停 Snowflake 后连线点亮，点击保持选中，空格恢复轮播，选中效果跟随品牌移动。测试采样 160 毫秒时亮度大于 0.6。点击中枢同时发三束光，手动光束 0.92 秒结束。减少动态效果时保留选择并停止脉冲。最多 64 个应用及 32 个同时进行的脉冲。可传自定义 SVG、标题、底色和高度，并可切换加载、空状态。

## glow-keyboard

- [Rust 输入时间轴](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/glow_keyboard.rs#L508-L663) · [渐变与波峰](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/glow_keyboard.rs#L749-L1064) · [按键和焦点](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/glow_keyboard.rs#L1394-L1631) · [原版测试](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/glow_keyboard.rs#L2445-L2605) · [K 实现](../../registry/components/glow_keyboard.k) · [六组测试](../../tests/glow_test.k)
- 两版在 960 × 580 时，输入框位于约 (252, 98)，键盘约 (136, 192)，共 78 键。390 × 520 时舞台高 213、顶边约 154，输入框约 (102, 193)，键盘约 (55, 232)。参考页有透明边框，边缘位置相差约 1 到 2 像素。舞台圆角沿用项目的 8 像素，部分键帽符号使用矢量轮廓。
- 浏览器在相同位置连点 Shift、Q、Shift、1 得到 Q!，背光滑到左上方，左侧光波上升。K 版用实体退格键删掉感叹号，按回车清空。切到中文窄屏，输入 Shift+Q、Shift+1、空格、A 得到 Q! a，按 Esc 恢复演示。原生 GPU 另核对了桌面深色画面。两端共用 K 计算的 160 × 92 像素纹理、三轮横纵模糊和最多八道波峰。
- 时钟测试覆盖 480 毫秒首字、922 毫秒 guihua 上屏、1416 毫秒错字、1606 毫秒回删、6115 毫秒首条提交、220 毫秒后清空，以及手动输入后 4.5 秒恢复。测试另核对组合字符和家庭表情的整簇退格、焦点、长按、加载和空态。演示最多 32 条，每条显示文本及手动输入最多 4096 字节。事件按帧读取，提交内容保留最近一条。拼音是演示脚本，实测未覆盖手机系统输入法。

## inspect-agent-card

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/inspect_agent_card.rs#L1-L2031) · [K 实现](../../registry/components/inspect_agent_card.k) · [七组回归测试](../../tests/inspect_agent_card_test.k)
- 补齐 `InspectAgent`（支持 0..4 工具与完整构建器）、`InspectAgentCardEvent`（`PinRow` / `PlayingChanged`）、可配置主/上卡片与 `loading`/`empty`/`mirror`/`flat` 状态，移除冗余演示外框并改为按 `preview_slot` 隔离。
- 使用 `raster_el` 缓存 `504×404` RGBA8 SDF 底板（Bayer 4×4 抖动、8 邻域溢色、前驱卡 `ABOVE_H = 112` 纵向平滑渐隐、二次投影与逐像素 `stage_mask_alpha` 边缘淡出，彻底移除硬编码遮罩条），叠加矢量透明斜线填充（无蓝色实底）、`r=3` 圆角虚线内框、透视倾斜 `5×5` 角柄、动态虚线红间距标尺（7px T 帽）、`pro_swap_label` 与修正后的尺寸胶囊 X 坐标（`cur_fw - 106`）。
- 键盘改为原生 `Up`/`Down`/`Left`/`Right`/`Return`/`Space`/`Escape` 并以焦点门控 + `.tab_index(0)` 焦点环，统一 `disabled_motion() || ui.reduced_motion` 与 RAF 门控；实机浏览器 `1280×760`、`390×760` 与点击固定 `Task •` 均与 Rust 一致。

## inspect-composer

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/inspect_composer.rs#L1-L1941) · [K 实现](../../registry/components/inspect_composer.k) · [回归测试](../../tests/inspect_composer_test.k)
- 补齐 `InspectComposerEvent`（`PinRegion` / `PlayingChanged`）、可配置 `message`/`above`/`mode` 与 `loading`/`empty`/`mirror`/`flat` 状态及全部构建器/域方法。
- 采用缓存 `504×404` RGBA8 SDF 底板 + 透明斜线检视层、透视 `5×5` 角柄、动态虚线红 `14px` 标尺（7px T 帽）、`stage_mask_alpha(ps_x, ...)` 精确边罩、含 `4.19` 描边的文件夹矢量、ClickUp `50:60` 比例及多色 Gmail/Slack 图标，移除冗余演示卡片外框。
- 焦点门控原生键盘导航、`0.08s/0.14s/0.12s` 按压时序、离卡/取消固定时钟复位与减动效门控全部对齐；实机浏览器 `1280×760`、`390×760` 与点击固定 `Message •` 均通过校验。

## ai-answer

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/ai_answer.rs#L1-L1480) · [K 实现](../../registry/components/ai_answer.k) · [十一组回归测试](../../tests/ai_answer_test.k)
- 补齐 `AnswerSource`、`AiAnswerEvent`、`format_plain_answer` 与 `AiAnswer` 完整构建器/域方法；解析器支持连续段落合并、`- `/`• ` 项目符号成组，并静默丢弃越界 `[9]`/`[0]` 引用；真实调用 `kui::clipboard_write` 写入无标记正文加编号文献表。
- 容器实测宽度 `< 480px` 响应断点、展开来源均匀 `flex_wrap` 网格、`loading`/`empty`/`framed: false` 状态，以及 `pro_shimmer_text`、引文悬停/点击浮层与 `Escape` 关闭、`pro_view_transition`、`pro_fold`、跟进滑移箭头、`pro_check_draw` + `pro_swap_label` 与悬浮 `pro_timed_toast` 全部对齐。
- 实机浏览器 `1280×760`、`390×760` 与点击 `+2 more` 展开均匀双行五来源卡片全部通过验证。

## chat-composer

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/chat_composer.rs#L1-L1520) · [K 实现](../../registry/components/chat_composer.k) · [九组回归测试](../../tests/chat_composer_test.k)
- 移除 `render_editor` 内嵌 88px 边框盒，改为无边框 `kui::input_multi` + `edit_input(..., false, true)`（`Return` 直接发送、`Shift+Return` 换行，聚焦高亮外框并关闭打开弹层），补齐 `ChatComposerEvent`、动态附件插入顺序列表（消除 4 位掩码）、`provider == "auto"` 识别及全套构建器。
- 底部应用栏改用 `pro_app_artwork` 五色 Gmail / 四色 Slack / Linear 图标，应用弹层改用无重字单色 `pro_switch_aria`，并补齐 4 个悬浮弹层、`pro_fold`、1.1s 权限握手扫光、`pro_pill_indicator`、`pro_check_draw`、语音听写提交回焦与键盘 `Up`/`Down`/`Home`/`End`/`Return`/`Space`/`Escape`。
- 实机浏览器 `1280×760`、`390×760` 验证无边框输入 `"Ship KUI parity"` 点亮发送按钮并展开上方悬浮 `CONNECTED APPS` 弹层。

## cited-answer

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/cited_answer.rs#L1-L1390) · [K 实现](../../registry/components/cited_answer.k) · [十一组回归测试](../../tests/cited_answer_test.k)
- 补齐 `CitedSource`（`domain_hint` 与动态高亮短语）、`CitedSegment`（字符串引用 ID 与 `seg.paragraph` 动态分段）、`CitedAnswerEvent`、实算 `pages_read` 与 `backed_sentence_counts()`；`compute_quote_runs` 支持显式短语与共享 `>=5` 字母词 / `>=2` 数字词自动回退高亮。
- 正文每个带引句子逐词可悬停与点击，采用 `pr(3.5)` + `pl(2).ml(-2)` 连续高亮带（零横向位移）、顶部 4 叠源徽章切口环、2px 左侧引用条、真实双复制 `kui::clipboard_write`、`pro_fold` + `pro_view_transition`、滑移箭头、悬浮 `pro_timed_toast` 与焦点键盘 `Left`/`Right`/`Up`/`Down`/`Escape`。
- 实机浏览器 `1280×760`、`390×760` 点击 `Tokenwise 1` 联动高亮第 1 段三句并切换引用卡至 `tokenwise.dev`。

## model-picker

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/model_picker.rs#L1-L1240) · [K 实现](../../registry/components/model_picker.k) · [八组回归测试](../../tests/model_picker_test.k)
- 补齐 `PickerModel`、`ThinkingEffort`、实际生效的 `ModelMenuAlign`/`ModelMenuSide`、`ModelPickerEvent` 与动态模型列表（按 `id == "auto"` 判定 Auto 路由），支持 `demo_chrome: false`、`loading`/`empty` 与 `< 350px` 实测断点、`max_w(376)`。
- 补齐 `pro_app_artwork`、圆形手绘 `pro_check_draw(14)`、`0.34s` `pro_spring_bar_keyed`、`0.28s` `pro_rolling_value`、`pro_pill_indicator`（模型行与 Effort 挡位）、`pro_fold` 展开力度条、无重字单色 `pro_switch_aria`、分色 `"~"` 延迟读数与完整键盘导航（`Return`/`Space`/`Up`/`Down`/`Home`/`End`/`Left`/`Right`/`Escape`）。
- 实机浏览器 `1280×760`、`390×760` 开启 `Extended thinking` 单色开关，同帧展开 `Low / Medium / High` 挡位条并滚动延迟与成本（`0.9s -> 2.3s`、`$15/1M -> $20/1M`）。

## thinking-state

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/thinking_state.rs#L1-L1160) · [K 实现](../../registry/components/thinking_state.k) · [十组回归测试](../../tests/thinking_state_test.k)
- 以真实 `ThinkingState`、逐步骤独立 `sources` 与 `expanded_more_steps`、`ThinkingStateEvent` 及 `with_loop(true)` 3.0s 循环重播替换旧全局槽位，移除 `8s` 硬编码与 `120s` 计时上限，并修复减动效下点击来源胶囊不弹提示条的缺陷。
- 标题按钮加 `mx(-10)` 使 3×3 像素徽标与下方连续 `.absolute().left(7.5)` 时间轴完全齐平；补齐 `6px` 步骤到达滑入、`pro_shimmer_text`、`pro_swap_label`、`pro_check_draw`、`pro_fold`、悬停网址浮层与悬浮 `pro_timed_toast`。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Done` 切换至绿色手绘对勾 `Worked for 0:08` + `Replay` + `Finished thinking` 全部通过验证。

## writing-assistant

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/writing_assistant.rs#L1-L1320) · [K 实现](../../registry/components/writing_assistant.k) · [回归测试](../../tests/writing_assistant_test.k)
- 移除 `render_editor` 边框盒，改为无边框 `kui::input_multi`（`min_h(28)`，`Return` 提交、`Shift+Return` 换行、`Escape` 取消听写）；使用 `raster_el` 逐像素光栅化 `96×84` 三叶高斯底辉光（`ny <= 0.36` 上半区严格纯白、三段样条漂移、30Hz 缓存）与线性渐变标题星标。
- 补齐 `SpeechMode`（`Hidden` 隐藏麦克风）、`split_stream_words` 精确保空格分词、双语（日/西）翻译变体、真实 `kui::clipboard_write`、消息区滚动与相对气泡宽（`0.86/0.94`）、麦克风 `1.6s` 脉冲环与 `applied_words` 防每帧覆写，以及 `pro_shimmer_text`/`pro_view_transition`/`pro_fold`/`pro_check_draw`/`pro_swap_label`。
- 实机浏览器 `1280×760`、`390×760` 与点击 `"Polish my email"` 切换至多轮对话流式输出与 `Accept / Discard / Retry / Copy` 操作条全部验证通过。

## command-menu

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/command_menu.rs#L1-L1544) · [K 实现](../../registry/components/command_menu.k) · [八组回归测试](../../tests/command_menu_test.k)
- 修复原生键名 `Up`/`Down`/`Return`/`Tab`/`Home`/`End`/`Escape` 与 `kui::input_line` 搜索框，交互前置处理消除 1 帧滞后；补齐代数 `CommandVisual`、`CommandMenuEvent`、`split_highlight_segments`、动态 `"suggestions"` 组 `Cmd+1..5` 与全部丢失的搜索关键词。
- 恢复全彩 Google Calendar `"31"` 图标与 `#7C5CFF -> #2F9BFF` 渐变 AI 星标瓦片、`.w_full().max_w(600)` 无多余外距、`list_area` `max_h(360)` 滚动、实测 `< 480px` 紧凑断点、`pro_pill_indicator` 滑块、按压回弹与 `0.14s` 执行闪光及 `pro_check_draw`/`pro_swap_label` 底部栏。
- 实机浏览器 `1280×760`、`390×760` 输入 `"linear"` 并按方向下键验证蓝底高亮匹配、AI 回退项与滑块下移。

## integration-picker

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integration_picker.rs#L1-L1789) · [K 实现](../../registry/components/integration_picker.k) · [八组回归测试](../../tests/integration_picker_test.k)
- 补齐 `ConnectionTarget`、`PickerService`（动态能力列表）、`IntegrationPickerEvent` 与动态连接计数（消除写死 10 项数组），修复 `Up`/`Down`/`Left -> Back`/`Return`/`Escape` 原生快捷键及原本失活的 `Back`/`Explore` 按钮。
- 恢复全彩 Google Calendar `"31"` 图标、单色无重字 `pro_switch_aria`、`kui::input_line` 搜索、2.8s 同心圆脉冲实测横幅、`pro_pill_indicator`、`pro_view_transition`、`pro_check_draw`、`pro_swap_label`、前置同帧分区更新与 `< 560px` 堆叠布局。
- 实机浏览器 `1280×760`、`390×760` 点击 `Notion` 并开启 `Workspace` 开关，同帧将其移入 `CONNECTED` 并更新底部为 `4 of 10 connected`。

## billing-schedule

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/billing_schedule.rs#L1-L2999) · [K 实现](../../registry/components/billing_schedule.k) · [回归测试](../../tests/billing_schedule_test.k)
- 补齐 `BillingDate`（`parse_iso`/`to_iso`/月末与闰年 `add_months` 钳位）、`PhaseDuration`/`RepeatCadence`/`BillingTiming`、`BillingScheduleSnapshot`、`BillingScheduleEvent` 与 9 个构建器 / 全套域方法；5 个浮层（日历、236px 纵向周期、重复、结算时机、上方悬浮产品目录）全部改为真实 `.overlay().absolute()` 零位移弹层。
- 全部内联金额/阶段/折扣/优惠码编辑器改用 `kui::input_line`（失焦格式化、非法恢复、`Escape` 还原、优惠码自动大写），按稳定 `line.id` 索引编辑器并无泄漏回收；表头 `PRICE` 右对齐、窄屏 `< 500px` 隐藏重复列与 `justify_between` 汇总行、`pro_rolling_value` 滚动数字与 `pro_fold` 行入退场全部对齐。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Duration` 展开零位移悬浮纵向菜单全部验证通过。

## integration-settings

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/integration_settings.rs#L1-L1451) · [K 实现](../../registry/components/integration_settings.k) · [回归测试](../../tests/integration_settings_test.k)
- 补齐 `IntegrationSettingsEvent`、自定义动态时区列表、9 个构建器与 13 个域方法；保存时正确重新掩码 API Key，站点输入自动剥离前导 `https://`/`http://` 并支持 `Escape` 还原，复制真实调用 `kui::clipboard_write`，仅复制与保存弹出悬浮 `pro_timed_toast`。
- 布局精准对齐 Rust：`40×40 rounded(10)` Shopify 徽标、`rounded(5)` 计数、无重字单色 `pro_switch_aria`、3 段完整 `border_t_1()` 分区、一体化 `h(36)` API Key 条（掩码 `input_line` + 显隐 + Copy + 锁形 Regenerate）、站点输入右侧状态对勾、上方悬浮 `.bottom(58)` 可搜索滚动时区弹层及 `pro_fold` 主开关折叠。
- 实机浏览器 `1280×760`、`390×760` 与点击时区触发器在上方弹出带聚焦光标的悬浮时区列表全部验证通过。

## prompt-library

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/prompt_library.rs#L1-L1634) · [K 实现](../../registry/components/prompt_library.k) · [六组回归测试](../../tests/prompt_library_test.k)
- 补齐 `PromptVariableSpec`（`default_value`/`description`）、动态从正文解析变量与重复 `{var}` 独立编辑器 ID 同步、`PromptLibraryEvent`、16+ 变量与 >1024B 容量、`utf8_char_count` 词元估算、真实 `kui::clipboard_write` 及 `Return` 跳转下一未填变量或直接提交。
- 侧栏对齐 Rust `w(220)` 单行 `h(32)` 列表与 `pro_pill_indicator` 滑块；正文逐词自然折行直接绘制于卡片底面（移除多余外框），动态宽度内联 `input_line` 芯片、带 `pro_check_draw(11.5)` 的快填 `{{var}}` 胶囊、`6×6` 进度方块、外置上方 `"PREVIEW"` 标题与中性未填胶囊、0.85s 二次衰减蓝光与严格减动效零 RAF。
- 实机浏览器 `1280×760`、`390×760` 点击 `{{product}}` 快填胶囊同帧填入 `"KUI"` 并更新 `3 of 4 filled` 与实时预览。

## stepper-form

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/stepper_form.rs#L1-L1936) · [K 实现](../../registry/components/stepper_form.k) · [回归测试](../../tests/stepper_form_test.k)
- 补齐 `StepperPlanOption`、`initial_values` 重置快照、`StepperFormEvent` 与全套构建器/域方法；修复第 3 步原生 `Left`/`Right` 快捷键、多邮箱按逗号/分号/空白拆分、`kui::input_line` 编辑器、第 1 步校验失败自动聚焦错误框、第 3 步套餐存在性校验与完成页真实剪贴板复制。
- 窄屏 `< 420px` 折叠顶部步骤条为 `"STEP N OF 4 · TITLE"`，桌面大写步骤名配合裸 `pro_check_draw(15)` 与动态 `pro_spring_bar_keyed`；补齐 `pro_step_transition` 横滑切换、实测高度变形、`pro_pill_indicator` 套餐滑块、`pro_fold` 与严格受减动效门控的 `0.38s` 阻尼正弦校验抖动。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Continue` 平滑推进至第 2 步 `TEAM`（带完成蓝勾与 `maya@kense.dev` 芯片）全部验证通过。

## dropzone

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/dropzone.rs#L1-L1657) · [K 实现](../../registry/components/dropzone.k) · [回归测试](../../tests/dropzone_test.k)
- 补齐 `accept` 扩展名白名单与 `max_size_bytes` 校验（拒收超限/非法文件并阻止重试）、动态提示文案、顶部插入与含第 5 样本 `fail_at = 0.56` 的 5 项循环、无重复模拟轨道及全套 `Dropzone` 构建器/域方法/事件。
- 以实测尺寸响应式四边圆角虚线边框替换溢出手机的定宽横线，补齐折角 `PDF`/`PNG` 扇形展开插画、扁平 `border_t_1()` 可滚动上传列表（`max_h(320)`）、文件名旁内联 `pro_check_draw(14)`、上传蓝条与失败红条双进度条、真实剩余秒数 ETA、底部扫光状态与严格 `empty == true` 空态门控，且减动效下立即收敛零 RAF。
- 实机浏览器 `1280×760`、`390×760` 与点击 `+ PDF` 顶插 `Contract-Addendum.pdf`（实时更新 `Uploading 3 of 5 · 7.4 MB of 14 MB`）全部验证通过。


## breakdown-chart

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/breakdown_chart.rs#L1-L1320) · [K 实现](../../registry/components/breakdown_chart.k) · [七组回归测试](../../tests/breakdown_chart_test.k)
- 补齐 212 条真实冲刺数据集聚合、全套构建器/事件与三套悬浮维度下拉层（`Measure`/`Slice`/`Segment`，支持 `Escape` 与外部点击关闭、零位移布局），移动端自动切换 2 行选择器与精简 `PRIORITY / TOTAL / SHARE` 占比表。
- 补齐堆叠柱位弹簧过渡（`pro_spring_bar`）、`By segment` / `By slice` 胶囊滑块与矩阵单元格/图例行跨柱双向联动高亮、顶部滚动总计与悬停浮层，支持 `loading`/`empty` 与减动效。
- 实机浏览器 `1280×760`、`390×760` 与点击 `By slice` 切换维度行表及弹出 `Segment` 选择器全部通过验证。

## compact-breakdown

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/compact_breakdown.rs#L1-L780) · [K 实现](../../registry/components/compact_breakdown.k) · [回归测试](../../tests/compact_breakdown_test.k)
- 补齐完整周期数据切换（`7d`/`30d`/`90d`）、分段比例条、行级双向悬停高亮、动态 `Largest` 页脚、`loading`/`empty` 与中英双语和全套构建器/事件载荷。
- 接入 `pro_rolling_value` 滚动总金额与增幅徽章、`pro_pill_indicator` 周期滑块与比例条弹簧过渡，支持键盘导航与减动效快照。
- 实机浏览器 `1280×760`、`390×760` 与切换至 `90d` 并悬停 `Referrals`（`$142,500 · 24.6%`）验证条段聚光与其余行淡出。

## experiment-card

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/experiment_card.rs#L1-L980) · [K 实现](../../registry/components/experiment_card.k) · [回归测试](../../tests/experiment_card_test.k)
- 对齐 `Conversion`/`Revenue`/`Retention` 三指标切换、A/B/C 变体对比卡片、置信度与样本量统计、`Pick winner` 确认交互与 `ExperimentCardEvent` 事件载荷，支持 `loading`/`empty` 与双端无溢出。
- 补齐 `pro_pill_indicator` 指标滑块、变体占比弹簧条、`pro_check_draw` 选中对勾与滚动数字过渡，遵循 `reduced_motion`。
- 实机浏览器 `1280×760`、`390×760` 与切换至 `Conversion` 并选中变体 `B`（`Try it free · 4.7% · +11.9% · 96% confidence`）全部验证通过。

## kpi-chart

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/kpi_chart.rs#L1-L1080) · [K 实现](../../registry/components/kpi_chart.k) · [回归测试](../../tests/kpi_chart_test.k)
- 补齐 5 条渠道 Catmull-Rom 样条折线/面积图切换（`Line`/`Area` 垂直 Gouraud 渐变）、悬停垂线读数、底部 5 渠道图例单选聚光、滚动 KPI 主数值与全套构建器/事件载荷，移动端图例自动折行。
- 接入 `pro_rolling_value`、曲线与面积渐变过渡、悬停标尺淡入、RAF 门控与减动效支持。
- 实机浏览器 `1280×760`、`390×760` 与切换至 `Area` 并点击 `Paid ads`（`$28.8k + $2.4k` 粉红渐变面积填充、其余 4 条淡出）验证通过。

## metering-chart

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/metering_chart.rs#L1-L1150) · [K 实现](../../registry/components/metering_chart.k) · [回归测试](../../tests/metering_chart_test.k)
- 对齐 21 天蓝紫粉垂直渐变柱状图、虚线网格、粉色 `Real-time` 呼吸脉冲徽章、`+320 calls` 实时入账、悬停柱体细分明细浮层与移动端换行布局。
- 补齐真实实时计时递增、`pro_rolling_value` 滚动总金额与事件数、柱高弹簧平滑与 RAF 门控/减动效开关。
- 实机浏览器 `1280×760`、`390×760` 与点击 `+320 calls` 验证总金额/事件数即时跃升（`$52.34k / 62.8k`）与 `Today` 柱条实时弹升。

## model-usage

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/model_usage.rs#L1-L1160) · [K 实现](../../registry/components/model_usage.k) · [八组回归测试](../../tests/model_usage_test.k)
- 补齐 `Tokens`/`Cost`/`Requests` 三指标切换、4 家厂商（Anthropic/OpenAI/Google/DeepSeek）多段堆叠柱与暗色卡片底色混色公式、厂商悬停/聚焦联动过滤下方任务占比条（Search/Analyze/Code/Test），移动端自动单列任务列表与厂商名截断。
- 补齐 `pro_pill_indicator`、`pro_rolling_value`、堆叠柱弹簧形变与跨柱聚光过渡、全套键盘操作与减动效。
- 实机浏览器 `1280×760`、`390×760` 与切换至 `Cost`（`$68.40 +32%`、`$33.84/$20.88/$10.08/$3.60` 及任务占比同步更新）全部通过验证。

## trend-chart

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/trend_chart.rs#L1-L1290) · [K 实现](../../registry/components/trend_chart.k) · [回归测试](../../tests/trend_chart_test.k)
- 补齐 `Line`/`Area`/`Bar` 三形态与 `7D`/`30D` 双周期切换、当期/上期虚线及双柱对比、底部 3 张 KPI 迷你走势卡片（移动端自动切换 2+1 网格）与悬停联动读数。
- 补齐垂直渐变面积填充、`pro_pill_indicator` 双滑块、`pro_rolling_value` 主值滚动与形态平滑过渡，遵循减动效与 RAF 门控。
- 实机浏览器 `1280×760`、`390×760` 与切换至 `Bar + 30D`（`$11.4k + 21.8%` 双蓝对比柱 + `1.08B / 612.4k / $18.65`）验证通过。

## data-table

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/data_table.rs#L1-L1750) · [K 实现](../../registry/components/data_table.k) · [回归测试](../../tests/data_table_test.k)
- 补齐 64 步 `UndoArena` 真实撤销/重做栈、持久化 `kui::input_line` 双击单元格内联编辑、悬浮分类选择器与列头排序、全选/行选复选框、`+ Add row` 动态增行与窄屏自动保留 `Tool` + `Category` 两列。
- 补齐复选框 `pro_check_draw`、行插入/高亮过渡、原生键名导航（`Up`/`Down`/`Return`/`Escape`/`Cmd+Z`/`Cmd+Shift+Z`）与 `loading`/`empty`。
- 实机浏览器 `1280×760`、`390×760` 与点击 `+ Add row` 追加第 6 行并自动聚焦 `Untitled` 内联编辑器且点亮撤销按钮全部通过验证。

## project-card

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/project_card.rs#L1-L860) · [K 实现](../../registry/components/project_card.k) · [回归测试](../../tests/project_card_test.k)
- 对齐分段进度环（含中心完成数）、`On track` 状态胶囊、`M/J/P` 重叠头像栈、水平进度条、5 条可勾选任务行（悬停显露负责人头像与底部 `Assigned to ...`）与 `Open →` 主按钮。
- 补齐分段环与进度条弹簧平滑、`pro_check_draw` 勾选动画、`pro_rolling_value` 计数滚动与减动效支持。
- 实机浏览器 `1280×760`、`390×760` 与勾选第 4 项任务（进度环 `3 → 4`、进度条右推、底部切换为 `Assigned to Mara`）全部通过验证。

## stat-card

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/stat_card.rs#L1-L1020) · [K 实现](../../registry/components/stat_card.k) · [回归测试](../../tests/stat_card_test.k)
- 对齐 `Usage` 顶栏与 `7D`/`30D` 切换、2×2（移动端自动单列堆叠）指标卡（`Spend`/`Tokens`/`Avg. latency`/`Error rate`）、垂直渐变面积折线与 7/12 柱状迷你图及正负向绿红趋势徽章。
- 补齐 `pro_pill_indicator`、`pro_rolling_value` 数值与百分比滚动、图形平滑过渡、悬停读数与减动效支持。
- 实机浏览器 `1280×760`、`390×760` 与切换至 `30D`（`$11.4k`、`1.08B` 12 柱、`1.24s`、`0.29%`）全部通过验证。

## setup-guide

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/setup_guide.rs#L1-L1080) · [K 实现](../../registry/components/setup_guide.k) · [回归测试](../../tests/setup_guide_test.k)
- 对齐三组手风琴式配置清单、顶栏 `Edit`/收起/关闭按钮、总体进度条与 `N of 7 completed`、各组环形进度弧（满分绿环/进行蓝弧）、已完成项删除线及右侧行动按钮（`Manage`/`Connect`/`Generate`）。
- 补齐 `pro_fold` 组内容平滑折叠展开、`pro_check_draw` 手绘对勾、`pro_rolling_value` 与编辑态重排/增删交互及减动效。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Connect`（勾选 Slack 并推进至 `4 of 7 completed`、`2/3` 蓝弧）及展开 `Verify & go live` 全部验证通过。

## toaster

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/toaster.rs#L1-L1320) · [K 实现](../../registry/components/toaster.k) · [回归测试](../../tests/toaster_test.k)
- 对齐 `Q3 Board Report` 触发面板（`Default`/`Success`/`Action / Undo`/`Error`/`Promise (Saving → Saved)`）、`Press F8 or hover stack to fan out · drag to dismiss` 提示及底部三层纵深堆叠吐司卡。
- 补齐真实自动销毁计时与悬停暂停、按稳定 ID 原地由 `Saving` 变形为 `Saved` 的 Promise 吐司、悬停/`F8` 展开堆叠、拖拽右滑关闭与 `Escape` 键盘关闭及 RAF 门控。
- 实机浏览器 `1280×760`、`390×760` 与连续点击 `Success`/`Error` 推入带红叉图标的 `Cloud sync failed` 顶层堆叠吐司全部验证通过。

## comments-panel

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/comments_panel.rs#L1-L1620) · [K 实现](../../registry/components/comments_panel.k) · [十组回归测试](../../tests/comments_panel_test.k)
- 补齐持久化 `kui::input_line` 评论/回复编辑器（支持中段编辑、顶部插入与回车发送）、真实 `/edit` 斜杠命令与 `@mention` 内联蓝色胶囊解析、悬浮 `@` 与 `/edit` 选择弹层（不挤压布局）、`Open`/`Resolved`/`All` 筛选与并发执行/撤销。
- 补齐已解决线程删除线与 `pro_fold` 折出、回复自动重开、`pro_check_draw`、`pro_timed_toast` 提示条、`loading`/`empty` 与 `Escape` 分级关闭。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Run edit` 切换至绿色 `Edit applied + Undo` + `Applied /edit change` 提示条并在底部编辑器实机键入 `"Looks crisp!"` 全部通过验证。
