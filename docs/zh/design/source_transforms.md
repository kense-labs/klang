# Cordis 源码转换

<a id="optional-build-driver"></a>
## 可选构建驱动

`k-cordis-source` 在编译前加载项目选定的源码转换提供者。提供者通过 `extensions/cordis/src/source_transform.h` 定义的 C ABI 接收源文件，输出普通 K 模块、构建资源和源码映射。驱动检查清单、锁文件与受追踪输入，然后把生成的入口模块交给 `k check` 或 `k build`。构建成功后才发布产物目录。

独立构建 Cordis 时默认启用这个驱动。集成构建可设置 `K_BUILD_CORDIS_SOURCE=ON`。运行 `k-cordis-source --help` 查看参数。仓库中的 `cordis_source_transform` 测试覆盖多模块输出、诊断映射、输入变更、锁文件和并发发布。 [测试指南](../testing.md#running-the-suite)
