# 组件核对范围

[逐项核对表](../COMPONENT-PARITY.md) 记录每个组件对应的 Rust 和 K 入口。54 个组件有布局、动效和交互三类记录，342 个仍需逐项验证。基础包另列，不计入组件数量。

## 源码索引

[接口索引](api-index.tsv) 从本地 Rust 仓库的 [1bc549e](https://github.com/kense-labs/KUI/tree/1bc549ecb39af169b0cdc29069a343ab69a14d5b/registry/src) 和本地 K 组件入口提取，按组件 ID 关联。索引包含 396 行。查找时可以先根据目录中的类型名定位 Rust 的直接 impl，再按名称检索 K 文件。

- rust_methods 列出本次检出的公开 with_、set_ 和 on_ 方法。no_same_name_in_k_file 列出 K 入口里没有找到同名函数的部分。343 个 Rust 入口提取到了这些方法，其中 308 个至少有一个名字未匹配。
- rust_event 记录直接实现 EventEmitter 时的事件类型，same_event_name_in_k_file 记录 K 入口中的同名类型。344 个 Rust 入口检出了事件类型，其中 201 个在 K 入口中检出了同名类型。
- 名称匹配不校验参数、返回值和分支行为。跨文件实现、公共 primitives、宏、别名和通过字段设置属性的写法也会造成差异。相同文件内其他类型的同名函数可能被计入。需要结合测试和实际操作判断。

[全屏任务看板](screens.md#agent-inbox-board)、[后台任务组件](screens.md#agent-inbox) 和 [决策收件箱](screens.md#inbox) 是三项独立实现。全屏看板的拒绝操作会停止任务，后台组件的拒绝操作会标记任务失败。两者各自按照 Rust 行为测试。

## 助手执行过程

[五个组件的核对记录](operations.md) 包含运行状态、执行泳道、任务计划、上下文用量和工具调用。原来固定在演示中的数据已分离，组件可由宿主提供数据。记录同时列出了 K 容量上限和仍有差异的绘制细节。

[单次运行详情](screens.md#agent-run-detail)和[权限管理](screens.md#agent-permissions)有独立的状态和交互测试。两个页面都在 320 至 1440 像素之间选取 17 档宽度检查了中英文深色首屏，68 组实时画面的文字布局框均未越出画布。

## 仍需重写的业务页面

以下页面在两种宽度下均能收到点击，但在逐项检查中已发现数据或操作缺失，继续保留待核对标记。

| 业务页面 | Rust 源码规定的行为 | 当前 K 实现及待测用例 |
|---|---|---|
| agent-tasks | [创建时校验非空标题、补充项目、插入列表首项并选中](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tasks.rs#L635-L687) | [三条草稿轮换，共用下标 11](../../registry/components/agent_tasks.k#L1929-L1955)。需要录入任意标题，连续创建后能分别选择两条新任务。 |
| agent-tool-calls | [每次重试生成独立调用记录并选中，事件携带原调用 ID](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/agent_tool_calls.rs#L1297-L1332) | [重试固定选择下标 17](../../registry/components/agent_tool_calls.k#L1199-L1206)。连续重试两次应保留两个独立结果以及原始记录。此页面与工具调用折叠组件 tool-call 分开核对。 |

## 双尺寸交互抽样

[原始记录](interactions.tsv) 由 [纯 K 检查程序](../../tools/interaction-probe/main.k) 生成，每个组件各测两种尺寸，共 792 行。程序直接调用网站和原生端共用的 story host，不触发真实系统操作。

| 画布 | 时间推进后画面变化 | 悬停后画面变化 | 点击命中选定控件 | 点击后画面变化 | Tab 后有键盘焦点 |
|---|---:|---:|---:|---:|---:|
| 1280 × 760 | 108 | 275 | 395 | 314 | 388 |
| 390 × 760 | 100 | 272 | 395 | 302 | 388 |

1. 固定测试时钟，绘制三帧，再前进 1.125 秒，比较绘制指令。时间变化可能来自计时器或仍在进行的布局。
2. 启用减少动态效果，待两帧后，检查控件中心是否在画布内、是否被覆盖。visible_centres 统计有指针手形或 Tab 索引且中心能命中自身的候选。每个页面选一个，优先有按钮语义的控件。
3. 通过 KGPUI 派发悬停、按下和松开。click_delivered 比较实际收到点击的 ID 和候选 ID。click_changed 比较悬停与点击后两帧的绘制指令。点击当前选中项可能没有变化，焦点或反馈也可能单独引起变化。
4. 派发 Tab 和 Escape。tab_stops 统计交互前启用且标记为可聚焦的制表位，tab_focus 记录点击后按 Tab 能否得到键盘焦点。两项在不同时间采样。

avatar 没有符合条件的点击候选。avatar、now-playing、dictation-button、ticket-tear、agent-cursor、social-proof-toast、agent-ledger 和 agent-monitor 没有在这条路径中得到键盘焦点。是否应该聚焦需要按具体交互判断。该抽样不覆盖所有按钮、弹层、拖动路径，也不能判定两版视觉相同。

## 复查命令

在 kui 目录运行。最后一条命令可只检查指定组件。

```sh
./scripts/verify-all.sh
./scripts/verify-copies.sh
k run tools/interaction-probe/main.k
k run tools/interaction-probe/main.k -- agent-inbox
```

## 构建和预览记录

- 权限管理和单次运行详情加入后，186 个 K 测试通过。这两个页面另行安装到空项目并运行通过。此前曾对 396 个组件逐项运行 init、add、doctor 和演示入口。397 个注册表条目校验了 453 份 K 源文件的 SHA-256。
- 上一版网站构建和检查通过，共 880 个 HTML 页面。中英文、明暗主题、桌面和已提供手机预览的样例共 2140 帧。静态导出和本地实时接口分别检查了同一组尺寸、绘制命令、文本坐标有限值和裁剪栈。静态站的帧文件与导出目录逐字节比对。
- 133 个手机预览的 532 帧中，有 58 条文本布局矩形越过画布边界。其中 54 条在内部裁剪区域中，涉及 task-board、workflow-builder、live-session、agent-gallery、app-directory、mission-control 和 client-context。其余 4 条来自 live-session 的 390 × 520 首屏底部，文字行框的下缘超过视口约 3 像素，仍需检查滚动时的显示。计数包含不同语言和主题下的重复项。
- 在浏览器中操作两个收件箱、全屏任务看板和记忆管理。检查收件箱中文文档代码页签，并将全屏任务看板、记忆管理中英文页面复制按钮提供的四份 K 示例分别编译并渲染。详见[业务页面记录](screens.md)。
- [助手执行过程的五个组件](operations.md) 各自安装到空项目并运行。另从构建后的中英文页面提取复制按钮提供的 10 份示例，分别编译和渲染通过。context-window 编译时提示三处可省略的浮点转换。
- 五项演示在 320、354、390、470、500、628、760 七档宽度各检查中英两种语言的深色初始画面。70 组实时绘制指令中没有文本行框超出画布，且所有上下文用量演示都可以看到压缩按钮。

- [思考过程的品牌标志](../../registry/components/reasoning_block.k#L219)按 [Rust 图标容器](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/reasoning_block.rs#L477-L500)使用 18 像素占位和 22 像素图形。K 使用仓库矢量源，预先计算了蓝色斜纹的裁剪轮廓。[图标测试](../../tests/primitives_test.k)检查蓝色区域和主体。浏览器对照时仍可看到首屏状态不同，原版从 Live 开始，K 默认展开 Finished。此组件尚未计入三项核对完成数。
