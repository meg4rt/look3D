# look3D 内存泄漏检测 · 2026-12-07

修复前基线，Apple Silicon，macOS 27.2.1。每个场景在独立测试进程中运行，启用 `MallocStackLogging=1` 并以 `/usr/bin/leaks --noContent --atExit -- …` 在进程退出时扫描。原生探针每次使用生产 `mvLoad` 并销毁场景和任务。窗口探针使用生产 `ApplicationDelegate.open`、`DocumentWindow.close`、`ViewerState` 和真实 Metal 设备。

## 修复前确认的 STL 泄漏

| 样本 | 导入次数 | 泄漏块 | 总泄漏字节 |
|---|---:|---:|---:|
| 二进制，山姆洗脸巾洞洞板挂架.stl | 1 | 1 | 163,840 |
| 同上 | 10 | 10 | 1,638,400 |
| 同上 | 30 | 30 | 4,915,200 |
| 二进制，bambu_lab_printable_blocker.stl | 10 | 10 | 61,440 |
| 单三角形 ASCII STL | 3 | 3 | 23,937,024 |

这几组样本每次导入各留下一个不可达块。主要分配栈为 `readCAD → RWStl::ReadFile → RWStl_Reader::ReadBinary/ReadAscii → Poly_MergeNodesTool::PushLastElement → NCollection_BaseMap::BeginResize → Standard::Allocate`。在随包 OCCT 7.9.3 源码中，`BeginResize` 用独立分配保存桶数组。`MergedNodesMap` 未声明调用 `Destroy` 的析构函数，基类默认析构函数为空。未知面数时 `initialNbBuckets` 取 995329，与小型 ASCII 样本仍出现大额泄漏的观察一致。建议修复此容器的析构清理并重建随包库，用上表同一组样本做归零验收。

## 其他场景

原生无导入对照、STEP 装配体分别重复 1 和 30 次、普通 3MF 重复 30 次、大型 `rose complete.3mf` 重复 3 次均报告 0 个泄漏块。

| 图形侧场景 | 次数 | 扫描结果 | 等待 2 秒后仍存活的被跟踪对象 |
|---|---:|---:|---:|
| 空载对照 | 0 | 0 B | 0 |
| 普通 3MF、STEP 交替打开再关闭窗口 | 2、20，两组 | 0 B | 0 |
| 最大 3MF 完整加载并关闭窗口 | 3 | 0 B | 0 |
| 最大 3MF 加载约 150 ms 后关闭窗口 | 20 | 0 B | 0 |
| 普通 3MF 与大型 3MF 的 Quick Look 控制器交替创建与释放 | 20 | 0 B | 0 |

窗口路径以弱引用检查窗口、窗口控制器、文档状态，以及已完成导入时的场景和首份顶点缓冲区。取消组在采样前额外完成一次小模型导入，将串行队列排空。Quick Look 组检查控制器生命周期，没有测 Finder 宿主或系统扩展进程的长期缓存。

大型 3MF 的三轮窗口测试在关闭后等待 2 秒时，进程 footprint 仍为 1,425 MiB；同一时刻分配器在用堆约 10.3 MiB，Metal 已分配约 0.45 MiB，扫描未检出泄漏。启用内存栈记录会影响 footprint，这次测试没有归因剩余全部内存，也不覆盖数小时运行的可达缓存增长。

逐场景扫描计数和各轮关闭后的弱引用、RSS、footprint、在用堆、Metal 分配量保存在 `leak-results.json`。原始 `leaks` 输出和测试探针保留在本机 `.build/leak-audit/`。

## 修复与复测

已在 OCCT 7.9.3 的 `MergedNodesMap` 析构函数中调用 `Destroy(DataMapNode::delNode, Standard_True)`，释放节点及桶数组。`Scripts/build-occt.sh` 会在编译前应用仓库内的版本补丁，重复执行构建时识别已应用的补丁。

用同一原生探针链接修复后 Release 包内动态库，在相同输入、相同轮数下重复 `leaks --atExit`。挂架 STL 的 1、10、30 次导入，小型二进制 STL 的 10 次导入，以及单三角形 ASCII STL 的 3 次导入，五组均为 **0 个块、0 字节泄漏**。91 文件回归无差异。可在执行 `Scripts/build.sh Release` 和 `Scripts/probe.sh` 后运行 `Tests/stl-leaks.sh`，使用自生成的 ASCII 和二进制样本再次检查交付库。

## 当前安装版独立复查 · 2026-12-07

直接扫描 `~/Applications/look3D.app` 的独立实例，确认二进制 STL 首帧已经渲染，`leaks` 返回 0 个块、0 字节。另有九组隔离进程扫描（含两个空载对照），测试探针通过 rpath 加载安装目录中的动态库。

- 原生导入并释放：ASCII、二进制 STL 各 100 次；另外交替导入 STEP、3MF 和小型 STL 各 20 次。
- 窗口与预览：普通文档开关 60 次、最大 3MF 完整加载后关闭 5 次、加载中关闭 30 次、静态与交互 Quick Look 预览控制器交替创建和释放 40 次。
- 所有扫描均为 0 个块、0 字节。对应测试跟踪的窗口、控制器、文档状态、场景和首份顶点缓冲区的弱引用在末次采样均已清空。预览控制器使用测试宿主；Finder 自身及系统服务的长期内存未测。

另开无分配栈记录的进程，完整打开并关闭最大 3MF 五次。下列为最后一次关闭后的进程 footprint；主动回收只在探针末尾调用。

| 采样时点 | footprint (MiB) | 在用堆 (MiB) | Metal 分配 (MiB) |
|---|---:|---:|---:|
| 启动 | 8.3 | 1.9 | 0.08 |
| 关闭后约 2 秒 | 1504.1 | 9.0 | 0.45 |
| 约 10 秒 | 1504.0 | 9.0 | 0.45 |
| 约 30 秒 | 1504.0 | 9.0 | 0.45 |
| 调用 malloc_zone_pressure_relief 后 | 1504.0 | 9.0 | 0.45 |

完整计数和采样见 `leak-recheck.json`。本轮检测覆盖有限次数和等待时间，未对数小时运行的可达缓存做归因。

## 大型 3MF 关闭后的内存归因

同一台 Mac、同一个窗口探针、同一份 `rose complete.3mf`，每组在全新进程内开关五次，关闭分配栈记录。A 组沿用默认分配策略，B 组仅为测试子进程设置 `MallocSpaceEfficient=1`。下表单位为 MiB。

| 距末次关闭 | 默认 footprint | 对照 footprint | 默认在用堆 | 对照在用堆 |
|---|---:|---:|---:|---:|
| 约 2 秒 | 1687.0 | 23.9 | 9.3 | 9.0 |
| 约 10 秒 | 1686.9 | 23.9 | 9.1 | 9.0 |
| 约 30 秒 | 1390.9 | 23.9 | 9.2 | 9.0 |
| 请求分配器回收后 | 1390.9 | 23.9 | 9.2 | 9.0 |

默认组在约 10 秒的 `vmmap` 快照中，`Malloc Large (empty)` 驻留约 1.3 GiB，`Malloc Small (empty)` 驻留约 440 MiB；跟踪的窗口与场景对象均已销毁，Metal 在两组均约 0.45 MiB。`vmmap` 的各区域驻留量与系统 footprint 的记账口径不同，不能直接相加作为精确归因比例。主动调用 `malloc_zone_pressure_relief(NULL,0)` 返回 0 字节；本次默认组从 10 秒到 30 秒出现了部分自然下降。

进一步单独调用安装包内 lib3mf 的 `ReadFromFile` 并析构 reader、model、wrapper，全程不创建应用网格、窗口或 Metal 设备。两组均读取三次，在用堆每次从约 1,235 MiB 降至 0.15 MiB。第三次销毁后默认组 footprint 为 968.35 MiB，节省内存组为 3.05 MiB。解析本身足以产生大额空闲页滞留，完整窗口的额外占用还包含网格转换和显示路径；没有为每个空闲页采集原始分配调用栈。最终安装版未修改。

采样与 vmmap 摘要见 `memory-retention.json`。
