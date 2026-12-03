# Cordis CLI 框架

Cordis 为 K 应用提供可选的静态 CLI 组件。命令树和选项用同一份声明描述，解析、验证、帮助和补全都从这份声明生成。

## 运行示例

在源码仓库或包含 Cordis 的发行目录中执行。

```sh
k run --offline extensions/cordis/examples/cli_demo.k -- \
  --format=json -vv release check app --mode full --label stable

k build --offline -O1 -o cordis-cli-demo extensions/cordis/examples/cli_demo.k
./cordis-cli-demo help release check
./cordis-cli-demo --version
```

使用 `-DK_ENABLE_CORDIS=ON` 构建的编译器可直接写 `import cordis_cli;`，由 Cordis 编译器扩展发现模块。纯内核编译器可用 `import cordis_cli from "/path/to/extensions/cordis/pkg";` 显式选择同一组件。Cordis 发行包和 CMake 的 `cordis` 安装组件包含这些源码，框架通过普通 K 构建链接到应用。

## 声明命令和选项

`cordis_cli::API_VERSION` 当前为 1。`App` 持有 `Command` 和 `Flag` 声明。索引 0 是根命令，其他命令使用 `parent` 指向此前声明的父命令。别名在同一级命令内查找。用 `min_args` 和 `max_args` 限制位置参数数量，`max_args = -1` 表示可变长度，`passthrough` 可在遇到首个位置参数后转发余下参数。

选项默认属于指定命令，设置 `inherit = true` 后对子命令可见。选项类型为 `SWITCH`、`TEXT`、`INTEGER`（有符号 64 位整数）或 `CHOICE`（用竖线分隔候选项）。声明可指定必填、重复和默认值。`get` 读取最后一个值或默认值，传入索引可逐个读取重复值。`count` 统计显式传入的次数，`get_bool` 和 `get_int` 提供类型化访问。

支持 `--name value`、`--name=value`、`-n 5`、`-n5`、`-vv` 短开关组合以及 `--switch=false`。`--` 结束选项解析。文本值以短横线开头时，可以写成 `--filter=-name`。

## 测试和输出

把 `args()[1..]` 交给 `cordis_cli::run`，并通过尾随代码块接收经过校验的调用。应用可直接调用 `parse`，检查 `Invocation` 的命令、位置参数和结构化错误码。已解析的值在本次调用期间借用原始参数或元数据。

`--help`、`help COMMAND...` 和 `--version` 输出到 stdout，参数用法错误写入 stderr 并返回 2，声明有误时返回 1。业务处理器的退出码由框架传递，业务输出格式由应用决定。参数错误会指出对应选项，并省略用户传入的值。

## Shell 补全

```sh
./cordis-cli-demo completion bash
./cordis-cli-demo completion zsh
./cordis-cli-demo completion fish
```

Bash 可以加载生成的脚本。Zsh 可把脚本保存为 `fpath` 中的 `_cordis-cli-demo` 并执行 `compinit`，或在 `compinit` 之后加载脚本。Fish 可将脚本存放到 `~/.config/fish/completions/cordis-cli-demo.fish`。补全候选项来自同一份命令声明，随输入位置、选项和值变化。

在启用了 `-DK_BUILD_CORDIS_TESTS=ON` 的构建中，用 `ctest --test-dir build-cordis -R '^cordis_cli_framework$' --output-on-failure` 验证 JIT 和本机构建两条路径。

[完整 API 示例](../cordis_cli.md) · [CLI 设计指南](https://clig.dev/) · [Cobra 的全局与局部选项](https://cobra.dev/docs/how-to-guides/working-with-flags/) · [clap 的子命令与校验](https://docs.rs/clap/latest/clap/_derive/_tutorial/index.html)
