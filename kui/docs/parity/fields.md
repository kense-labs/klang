# 表单组件逐项核对

[原版 Field](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/field.rs#L67-L438) · [原版 Editor](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/primitives/editor.rs#L620-L742) · [示例](https://github.com/kense-labs/KUI/blob/1bc549e/apps/story/src/family_story/fields.rs#L51-L137) · [K 共享编辑器](../../registry/primitives/field.k) · [交互测试](../../tests/fields_test.k)

以下坐标以 390 × 520 英文深色预览为准。K 侧复用 KGPUI 的字素、选区、行布局和撤销记录。单实例保留 4096 字节正文、最多 128 次编辑及 8192 字节历史差量。浏览器通过临时输入区转发文字，已测中英文混合输入和粘贴。没有在手机系统键盘上验证候选词窗口。按词移动使用简化分类。禁用时取消焦点并降至 55% 不透明度。光标按 530 毫秒切换，减少动态效果时保持显示。

## input

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/input.rs) · [K](../../registry/components/input.k)

- 框宽为视口的 86%，最大 538，手机端从 x 约 27 开始。框高 44，文字从 x 约 40 开始。清空后顶部从约 222 上移到约 212。说明仍保留，下面增加红色错误行。
- 浏览器双击 launch 后粘贴中文并撤销，原文和选区一起恢复。测试检查 Home 后插入中文、双击复制、空格校验和撤销。70 毫秒时错误行高度介于 0 和 19 之间。正文与错误透明度由 180 毫秒计时和高度弹簧共同控制。

## textarea

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/textarea.rs) · [K](../../registry/components/textarea.k)

- 初始高度 110，行高 21，内边距横向 12、纵向 10。两版均从 (352, 291) 拖到 (352, 371)，高度增至 190。顶部和底部分别向外移约 40 像素。手柄跟随拖动，松开后保留高度。
- 浏览器粘贴三行中文再从首行拖到末行，选区跨三行。测试覆盖 CRLF 归一化、Shift+上移后复制、拖动和短屏上限 420。长文滚动和光标跟随采用各自的偏移量。

## password-field

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/password_field.rs) · [K](../../registry/components/password_field.k)

- 宽 216，显示按钮占 30 × 30，眼睛图标为 18 像素，斜线随弹簧渐显。浏览器替换为五字符测试值后，点击显示，输入焦点、光标和短值提示都保留。
- 测试以含组合表情的文本区分字符数和字素数。每个字素显示一个圆点。Shift+左移后切换明文，剪切不向剪贴板写入，继续输入替换选区。示例的最短八字符按 Unicode 标量计算。

## search-field

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/search_field.rs) · [K](../../registry/components/search_field.k)

- 框宽 250，搜索图标为 16 像素。空状态保留按钮槽，输入后清除按钮从 80% 放大并淡入，编辑区宽度保持不变。
- 浏览器输入 Atlas 后点击清除，直接输入 a 再按 Escape，恢复占位文字和光标。测试覆盖点击标签聚焦、粘贴换行转空格和两条清除路径。

## password-strength

[原版](https://github.com/kense-labs/KUI/blob/1bc549e/registry/src/components/password_strength.rs#L73-L316) · [K](../../registry/components/password_strength.k) · [字符分类](../../registry/primitives/char_class.k)

- 宽度上限 360，手机端宽 358。四段强度条间距 4，右侧文案占 72。列表行间隔 5，按钮高 44。两版初始四行中心约为 y 252、278、304、330。
- 浏览器空值提交报错。生成示例后依次填满四段，点击保存显示 Saved。改成 Ab1! 后显示 Too short，长度还差 8 个字符，回车后提示先满足四项。保存只更新示例状态。
- 40 毫秒采样失败抖动，80 毫秒采样首段与末段不同进度。四段弹簧参数从 180 毫秒起逐段增加 35 毫秒，文案过渡 190 毫秒。测试覆盖 Unicode 大小写、数字、中文非符号、短值优先级和自定义规则。最多 16 条规则，Custom 判定通过 render_with 传入。
