# 智能体系统组件核对记录（Agent Systems）

本页记录 `registry/components/agent_*.k` 系列多智能体协作、监控、路由、状态机与实时引导组件对照 Rust 原版（`1bc549e`）的布局、动效与交互验证证据。所有组件均通过纯 K 回归测试、`verify-copies.sh` 独立安装编译以及 `1280×760` 桌面 / `390×760` 手机双端实机浏览器与点击/输入交互核对。

## agent-checkpoints

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_checkpoints.rs#L1-L1150) · [K 实现](../../registry/components/agent_checkpoints.k) · [回归测试](../../tests/agent_checkpoints_test.k)
- 对齐垂直蓝色检查点时间轨、Slack/GitHub/Notion/Figma 应用瓦片、当前步骤流光标题（`pro_shimmer_text`）、文件数与时间戳，支持动态分支与 `loading`/`empty`。
- 补齐点击历史检查点即时分叉出蓝色贝塞尔 `Attempt 2` 新分支（旧分支置灰标记 `Stopped` 并显示 `Rewind` 按钮）、`pro_rolling_value` 计数与成本滚动及减动效。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Read the brief` 实机分叉至 `5 checkpoints · $0.32 · Switched to Stripe Elements (Attempt 2)` 全部验证通过。

## agent-crew

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_crew.rs#L1-L1680) · [K 实现](../../registry/components/agent_crew.k) · [回归测试](../../tests/agent_crew_test.k)
- 补齐 Lead → Researcher/Coder/Reviewer → 子智能体多层级协作树、弯曲正交连接线与端口环点、Claude/OpenAI 品牌标、`Working`/`Idle` 徽章与移动端缩进单列垂直导轨。
- 补齐 `Send handoff` 实时脉冲传递与到达到光洗、旋转加载弧、`pro_view_transition` 遮罩详情弹窗、`Tools & handoff` 折叠与持久化 `kui::input_line` 消息输入框。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Send handoff`（`4 working`）再点击 `Researcher` 弹出完整指标/工具/暂停停止/消息对话框全部验证通过。

## agent-cursors

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_cursors.rs#L1-L1520) · [K 实现](../../registry/components/agent_cursors.k) · [回归测试](../../tests/agent_cursors_test.k)
- 对齐 `Doc`/`Table` 双视图切换、顶部 4 枚彩色环形头像（Claude/Gemini/Mistral/OpenAI）、`2 suggestions $0.64 Accept all` 操作条、文档删除线/新增建议高亮及代码段流式打字与协作表格。
- 补齐 4 个悬浮暗底彩色底发光指针标签（`Writer`/`Researcher`/`Designer`/`Coder`）平滑轨迹移动、代码行实时打字、点击 `Accept all` 一键采纳及减动效快照。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Table` 切换至协作交付物表格并验证 `Researcher`/`Coder` 指针同步定位全部通过。

## agent-findings

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_findings.rs#L1-L1240) · [K 实现](../../registry/components/agent_findings.k) · [回归测试](../../tests/agent_findings_test.k)
- 对齐 4 位审计/模糊测试/形式化验证/Gas 审查智能体进度行、2×2 严重度矩阵图标、底部 `LATEST FINDINGS` 列表与 `Next check` 步进按钮及移动端精准截断布局。
- 补齐点击 `Next check` 推进全部检查进度与弹簧条动画、`pro_fold` 展开严重度详情面板、重置按钮与 `loading`/`empty` 及减动效。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Next check`（`24 of 64 checks`）并展开 `Reentrancy in withdraw()` 显示 `Critical / Vault.sol:142` 详情全部通过验证。

## agent-fleet

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_fleet.rs#L1-L1480) · [K 实现](../../registry/components/agent_fleet.k) · [回归测试](../../tests/agent_fleet_test.k)
- 对齐左栏 4 位主管智能体与右栏级联子智能体（含嵌套二级 `QA verifier`）的弧形蓝色连接线、成本/耗时指标与移动端内嵌缩进垂直列表。
- 补齐选中主管高亮与非选中主管淡出、子智能体树平滑切换、旋转 `Running` 弧、`Steps`/`Answer` 交互弹层与减动效/RAF 门控。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Support lead` 实机切换右栏 4 个客服子智能体连接树全部验证通过。

## agent-graph

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_graph.rs#L1-L1560) · [K 实现](../../registry/components/agent_graph.k) · [回归测试](../../tests/agent_graph_test.k)
- 对齐中央 `Orchestrator` 径向环境光晕、周边 5 智能体 + 6 工具 + `You` 黑色 Kense 徽标节点拓扑、黄/蓝/绿圆角正交连线与底部图例，移动端自动切换短标签（`Lead`/`Research`/`Search`/`DB`）。
- 补齐 `Send burst` 实时调用脉冲沿着连线穿梭、点击待审批节点弹出带遮罩审批对话框（`Decline`/`Approve`）、`pro_rolling_value` 统计及减动效。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Writer` 节点弹出 `Needs you` 审批弹窗（含 SLA 确认提示与 `Decline`/`Approve` 按钮）全部验证通过。

## agent-lanes

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_lanes.rs#L1-L1821) · [K 实现](../../registry/components/agent_lanes.k) · [回归测试](../../tests/agent_lanes_test.k)
- 对齐 4 条时间轴泳道、`-25m .. now` 虚线网格与蓝线、已完成/运行中（对齐 Rust `.border_1()` + `2px` 蓝色前沿描边）/待确认任务块、跨泳道虚线交接箭头与工具图标，窄屏自动将待确认操作折叠为 `Needs you` 胶囊避免按钮裁切。
- 补齐行内 `Approve`/`Reject` 审批状态实时切换与 `pro_timed_toast` 反馈、任务块悬浮暗色详情浮层（含摘要要点与 `Open run →`）、跨关联任务聚光与 RAF/减动效门控。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Approve`（`3 running` + `Approved · Publish Stripe price IDs` 提示条）再点击 `Enterprise SLA benchmarks` 展开暗色浮层全部通过验证。

## agent-ledger

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_ledger.rs#L1-L1137) · [K 实现](../../registry/components/agent_ledger.k) · [回归测试](../../tests/agent_ledger_test.k)
- 补齐动态 `depends_on` 依赖图、按 `(age_secs, idx)` 最新优先排序、前置值删除线与内缩分割线、不可逆锁标（`Irreversible`）与窄屏 `< 480px` 折行计数及图标化撤销按钮。
- 修复 `compute_undo_blast` 跳过已撤销节点（防止穿过已撤销节点误传播影响面）与前置同帧交互，补齐撤销动态删除线、`pro_rolling_value`、`pro_spring_f32` 影响面高亮与自动消失提示条。
- 实机浏览器 `1280×760`、`390×760` 与悬停并点击第 2 行 `Undo`（出现动态删除线、`1 undone`、`Redo` 按钮与 `Undid mutation` 提示条）全部验证通过。

## agent-metro-map

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_metro_map.rs#L1-L2136) · [K 实现](../../registry/components/agent_metro_map.k) · [回归测试](../../tests/agent_metro_map_test.k)
- 对齐 6 条多色 45° 精确斜率地铁线（`Planner`/`Coder`/`Writer`/`Researcher`/`QA`/`Support`）、动态网格边界、全品牌头像与 `Step trains` 真实推进算法，移除固定写死站点与步进循环。
- 补齐已过站 `pro_check_draw`、等待签收光晕与前方脉冲、真实 `advance_trains()` 滑动（`0.55s`）、线路/站点模态框内点击空白不误关与 `Escape` 关闭及 `loading`/`empty`。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Step trains` 推进列车再点击 `Sign-off` 打开 `QA · GPT-5.5` 线路详情弹窗（含手绘已过站勾与 `Here` 标记）全部验证通过。

## agent-monitor

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_monitor.rs#L1-L2154) · [K 实现](../../registry/components/agent_monitor.k) · [十组回归测试](../../tests/agent_monitor_test.k)
- 补齐可折叠迷你顶栏（最新步去重、悬停无位移上浮与 `pro_popover_presence` 工具提示）、展开态 406px 卡片、等宽截断命令框、`w_pct` 比例时间条、`mx(-4)` 已完成步骤与无边框四格事实表及 `loading`/`empty`。
- 修复 `format_step_duration` 四舍五入（`1850ms → 1.9s`）与真实暂停累计时钟（暂停冻结不归零、恢复续计 6.5s 自动完结），接入 `pro_shimmer_text`/`pro_fold`/`pro_rolling_value` 与 `Return` 批准/`Escape` 关抽屉或拒绝。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Approve` 从 `Needs you` 实机切换至 `Running`（`$0.059`、流光标题 `Publishing release v3.2.0`、`Pause`/`Cancel`）全部验证通过。

## agent-overlap-map

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_overlap_map.rs#L1-L1843) · [K 实现](../../registry/components/agent_overlap_map.k) · [九组回归测试](../../tests/agent_overlap_map_test.k)
- 补齐动态多方冲突模型、`first_word_name` Emoji 剥离、实测自动宽度冲突胶囊、无边框工具标、18 段虚线低严重度三次贝塞尔连线、`< 580px` 移动端单列排布与全部解决后隐藏筛选栏。
- 补齐 `pro_pill_indicator` 筛选滑块、非相关节点 `0.28`/`0.25` 透明度弹簧淡出、模态框 `.inset_0()` 遮罩关闭与框内防误关、`Escape` 键盘关闭及 `loading`/`empty`。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Needs a decision` 实机过滤为 3 条红色冲突（5 名相关协作者动态收敛）全部验证通过。

## agent-queue

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_queue.rs#L1-L2536) · [K 实现](../../registry/components/agent_queue.k) · [八组回归测试](../../tests/agent_queue_test.k)
- 对齐 6 任务默认队列与实时 `step_simulation()` 引擎（含自动完成、第 11 拍瞬时重试、第 14 拍自动限流倒计时、48 样本滚动深度与背压黄色区间），移动端堆叠排布杜绝重叠。
- 修复 `cancel_job` 不误增 `failed_total`、`+ Urgent` 无上限插队排序、`promote_job` 真正置顶、非激活泳道 `0.46` 弹簧淡出、比例 `w_pct` 工作条与 Gouraud 垂直渐变紫色深度面积图。
- 实机浏览器 `1280×760`、`390×760` 与点击 `+ Urgent`（队首插入 `VIP escalation #503`、`QUEUE 4`）再点击 `Rate limit`（切换琥珀色 `Rate limited · 5s`、`THROUGHPUT 0 /min`）全部通过验证。

## agent-recap

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_recap.rs#L1-L1579) · [K 实现](../../registry/components/agent_recap.k) · [八组回归测试](../../tests/agent_recap_test.k)
- 移除 8 条位掩码上限支持 48 条动态事件与 `Role.Status` 播报区，补齐 `140` 采样高斯峰曲线 + Gouraud 垂直渐变面积、`< 640px` 移动端单列堆叠与 `loading`/`empty`。
- 修复曲线 `0 -> 1` 揭示门控（按 `replay_ms` 推进并隐藏未揭示峰点）、修复图表峰点与下方三栏卡片双向悬停/点击聚光及暗色浮窗提示、方形 `pro_check_draw(18)` 与 `pro_timed_toast`。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Approve`（卡片切换绿勾 `Approved + Undo`、顶栏更新 `4 done · 1 need you`、曲线亮起峰点浮窗与底部确认吐司）全部验证通过。

## agent-router

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_router.rs#L1-L2364) · [K 实现](../../registry/components/agent_router.k) · [十组回归测试](../../tests/agent_router_test.k)
- 对齐无外框透明顶层画布、286px 入口与路由卡、3 专家队列 + 右侧 `Human` 水平橙色升级连线与环点、动态多标签/任意专家数与移动端纵向无连线堆叠。
- 补齐真实 `1.45s` 两段式路由飞行状态机（自动由 `Routing` 落地为 `Routed` 并触发目标专家顶部 `0.95s` 渐变到达光洗）、按稳定请求 ID 重路由防 `simulate_incoming` 下标错位、双向悬停聚光与两步 `Escape`。
- 实机浏览器 `1280×760`、`390×760` 验证 1.45s 自动落地 `Billing` 光洗，并点击 `Refund for order #4821` 打开 4 路置信度评分与 `Reroute` 弹窗全部通过。

## agent-sequence

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_sequence.rs#L1-L2335) · [K 实现](../../registry/components/agent_sequence.k) · [十一组回归测试](../../tests/agent_sequence_test.k)
- 补齐 `compute_sequence_layout`（按最后匹配栏 `rfind` 合并、闭合激活栏最小高度 10px、过滤无效参与者）、`agent_ord` 配色与 `agent_pixel_cells` 像素点阵、末列自调用左翻、圆角 `PAR`/`RETRY` 框与激活栏及移动端紧凑首字母胶囊。
- 修复底层 `registry/engine/path.k` `stroke_into` 正向绕序统一，确保全部实心调用三角箭头零镂空清晰填充；补齐整行点击/悬停、回复消息联动聚光、`0.58s` 重播、完整方向键/Home/End/Return/Escape 导航与等宽多行详情卡。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Find the cause` 聚光 `Lead → Researcher` 并打开等宽多行消息卡片（`Call · PAR · Sent 0:03 · Took 6.6s`）全部验证通过。

## agent-state-machine

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_state_machine.rs#L1-L2200) · [K 实现](../../registry/components/agent_state_machine.k) · [八组回归测试](../../tests/agent_state_machine_test.k)
- 补齐 5 分支正交连线几何（含同行向后底绕 `x1 < x0` 与 `has_spine_under` 动态底部留白）、动态行列尺寸、无多余 `Step` 按钮的纯净顶栏、状态详情弹窗完整 **`tools` 工具芯片行**、`format_count` 与 `loading`/`empty`。
- 以真实停留计时替换 9s 假循环时钟、补齐 10 段弧长渐变彗尾脉冲、通用累计转移/访问次数与耗时更新、统一正向绕序实心三角箭头及弹窗内防误关与 `Escape` 关闭。
- 实机浏览器 `1280×760`、`390×760` 与点击 `Calling tool` 打开完整状态检查器（含 `GitHub`/`Notion` 工具芯片行与 3 条可触发出口转移）全部验证通过。

## agent-steering

- [Rust 实现](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_steering.rs#L1-L1651) · [K 实现](../../registry/components/agent_steering.k) · [回归测试](../../tests/agent_steering_test.k)
- 彻底移除 3 预设点击循环器，改用 `catalog.k` 允许的持久化 `kui::Editor` + `kui::input_line`（`Return` 排队下一步、`Cmd/Ctrl+Return` 立即打断、`Escape` 分级关闭/清空/失焦）与真实键帽提示；补齐 460px 卡片、裸 15px 标题星标、脉冲状态圆点、`1.85 rad` 旋转弧、每步独立持久备注（推进步骤不再清空或瞬移）。
- 补齐暂停保留累计时钟、`7.5s` `auto_tick` 自动推进、空队列与 `Done` 状态 `pro_fold` 折叠、`Chat` 模式下禁用并淡出（`0.42`）策略按钮、上方悬浮 `168px` 纵向 `Policy` 弹层与移动端 `< 400px` 紧凑两行底栏。
- 实机浏览器 `1280×760`、`390×760` 实机键入 `"Keep indexes online"` 回车排入 `QUEUED FOR THE NEXT STEP 2` 并点击 `Ask on risk` 验证上方悬浮策略菜单全部通过。
