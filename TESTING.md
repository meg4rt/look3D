# 首版本机验收记录

2026-12-07，在 Apple Silicon、macOS 27.2.1、Xcode 27.0 上构建和测试。

## 构建与安装

Debug 和 Release 构建通过。Release 安装到 `~/Applications/look3D.app`，交付副本位于 `dist/look3D.app`。`codesign --verify --deep --strict` 通过。核查了 27 个 Mach-O 文件的 arm64 切片、最低部署版本以及动态库依赖，所有 OCCT 和 lib3mf 引用都能在安装包内解析。macOS 14 尚未进行实机验收。

## 导入与几何

- 下载目录中的 2 个 STL、24 个非空 STEP 和 64 个 3MF 均生成了可显示的网格。第 25 个 STEP `茶盘 v0.step` 数据段为空，返回“文件中没有可显示的几何体”。逐文件结果见 `Tests/sample-results.json`。样本本体留在下载目录。
- `刀架 & 砧板架 v2.step` 有 6 个场景节点，共用 2 份网格。`分件打印 (1).3mf` 有 14 个构建项。`rose complete.3mf` 的 6 个构建项对应 11,816,268 个可见三角面；独立导入进程测得 5.58 秒、峰值 1,862 MiB。
- 7 项自主生成的几何与错误用例通过。覆盖 ASCII STL、截断二进制 STL、损坏的 3MF 包、缺失对象、未知必需扩展、带两级变换的英寸单位重复实例，以及 2 × 3 × 4 mm STEP 盒的尺寸和每个三角面的外向绕序。

## Metal 渲染

使用实际 GPU 与应用相同的 `ViewerState`、`RenderScene` 和 `ModelView`，对 640 × 480 离屏目标读回像素。下表记录从调用共享加载入口到 GPU 完成首帧的单次耗时。旋转吞吐量是连续提交 30 个不同视角并逐帧等待 GPU 完成的结果。测试已预先初始化 Metal 设备与着色器。桌面合成、Retina 窗口与 Finder 输入派发的成本不在这些数字中。

| 模型 | 首帧 | 离屏旋转帧/秒 |
| --- | ---: | ---: |
| bambu_lab_printable_blocker.stl | 0.006 s | 2,532 |
| 山姆洗脸巾洞洞板挂架.stl | 0.013 s | 2,268 |
| 厨房水槽下水滤网v2.step | 0.226 s | 563 |
| Vaso_interno_LECA.3mf | 0.013 s | 935 |
| rose complete.3mf | 5.693 s | 138 |

上述五个模型的旋转、缩放、选择均改变了输出像素，隐藏全部根节点后画面清空。最大模型在预览配置下返回 240 × 180 的包内图像。连续提交 20 个被替代的加载请求后，最终文档成功完成加载。

## 系统预览与待验收项目

主应用退出后，通过系统 `qlmanage -p` 打开 `Vaso_interno_LECA.3mf` 和 `厨房水槽下水滤网v2.step`。look3D 预览扩展均记录了 GPU 完成首帧。从启动系统测试宿主到该日志分别约 0.33 秒、0.54 秒。这是本机单次测量，文件缓存可能已预热。

两份 STL 在系统预览测试中未记录到 look3D 扩展首帧；复制为新路径再次测试也未命中。类型注册正确，本机同时有 Apple SceneKit 的 3D 预览处理程序，STL 的实际处理程序和互动表现仍需在 Finder 中核对。主应用的两份 STL 已通过真实 GPU 渲染测试。

XCTest UI runner 在启用 macOS 自动化模式时等待身份验证超时，测试方法尚未开始。Finder 真正按空格、用鼠标旋转、方向键连续切换 20 次、⌘O 与拖放需要在已授权的图形会话验收；Finder 窗口内的 30 FPS 目标也待实测。尚未将真实 STEP 装配体与独立 CAD 软件逐件进行视觉比对。

## 复测

```sh
./Scripts/probe.sh
python3 Tests/fixtures.py
python3 Tests/regression.py "$HOME/Downloads" .build/probe .build/local-results.json --require-all
./Scripts/render-smoke.sh "$HOME/Downloads/Vaso_interno_LECA.3mf" "$HOME/Downloads/rose complete.3mf"
```

要跑图形界面验收，在开发机安装交付副本，打开 Xcode 工程，选择 look3D scheme 后按 ⌘U，并完成 macOS 的 UI 自动化授权。系统测试使用下载目录中的指定本地样本。

## 审查修复复测 · 2026-12-07

- 完整回归覆盖 91 个文件，90 个有效模型通过，空 STEP 返回预期错误。15 个 3MF 的尺寸基线经独立读取包内顶点、三角形及组件变换核对后更新。损坏普通样本、错误尺寸基线均使脚本返回 1。
- 远原点 STEP 盒仍为 2 × 3 × 4 mm；旋转 45° 的三角件实测为 2.12132 × 1.41421 mm。预览测试覆盖二进制 STL 面数预检、STEP 文件大小预检和普通 STEP 加载。
- 共享视口用 Metal 成功渲染 STL、STEP、普通 3MF 和最大 3MF，旋转、缩放、选中、隐藏及静态预览检查通过。主应用加载入口每 50 ms 提交最大模型，20 次后切换到普通模型，最终显示正确。独立新进程一次测量约 1.23 秒，采样 RSS 峰值 1,004 MiB，footprint 约 974 MiB。此前的 9.25 GiB 为直接调用原生层的另一测试，初始化状态及覆盖路径不同。

## 主应用内存优化验收 · 2026-12-07

主应用在 `App/Info.plist` 中通过 `LSEnvironment` 设置 `MallocSpaceEfficient=1`，用于通过 Finder 或 Launch Services 启动的应用包。构建后检查了实际签名包内的配置和扩展的独立 Info.plist。

- 系统启动两份正式应用包，各自打开 `rose complete.3mf`。以日志确认两个独立进程都完成了 GPU 首帧；约 12 秒时进程 footprint 分别为 1,677.3 MiB（旧版）和 267.2 MiB（优化版），各测一次。
- 关闭后的数据由单独测试包测量。它复用主应用的加载、窗口和渲染代码，复制候选版的启动配置，在不从 shell 设置该变量的情况下由 Launch Services 启动。连续开关同一模型五次，最后关闭约 2 秒后 footprint 为 27.1 MiB，30 秒后为 27.0 MiB，RSS 为 531.7 MiB，Metal 分配量为 0.45 MiB。正式包的关闭操作未进行 UI 自动化验收。
- 640 × 480 离屏 GPU 复测中，旧策略与新策略最大模型的首帧分别为 5.530 s、5.625 s；旋转吞吐量分别为 145、168 帧/秒。两次均输出 6 个构建项、7,349 个非背景像素；选择、隐藏、旋转、缩放和静态预览检查通过。此项是单次离屏测量。
- 节省内存策略下的 91 文件回归符合全部基线。实际运行环境为 macOS 27.2.1；部署目标 14.0，macOS 14 实机表现仍待验证。

## 2026-12-08 审查修复验收

- STL 按二进制头和面数读取，文本 STL 检查每个实体的完整语法。134 字节、零法线、边长 1 和 2 的样本均正确打开；多实体 ASCII 和二进制均保留两份网格，截断末尾实体会报告错误。Release 库的两种 STL 泄漏测试均为 0 字节。
- `Hogwarts.3mf` 主应用模式渲染全部 1,128,012 面。预览模式触发几何预算并显示 240 × 180 的包内图。生成的重复实例样本在主应用内仅存一份网格，预览按 1,001,000 个实例三角面触发上限。几何预算在 lib3mf 读入模型后、批量取出顶点与索引前检查；XML 展开量预检仍在读取前执行。
- `/usr/bin/python3`（3.9.6）运行全部 91 个样本，无基线差异；额外验证了二维及四维基线都会报错。
- 两个 Release XCTest 用例各执行一次，均通过、无跳过。主应用测试用 `XCUIApplication()` 启动 scheme 测试目标，检查 ⌘O 面板以及通过文件 URL 打开自生成 STL。独立安装验收先比对应用包文件内容，再实际在 Finder 验证了 STEP、普通 3MF 的交互预览控件，以及 Hogwarts、rose 两个静态预览标签。
- 使用 Xcode scheme 的 Test 环境变量 `LOOK3D_FINDER_BUILD` 指定与安装副本对应的 Release `.app` 路径以启用安装验收；命令行 `xcodebuild` 使用 `TEST_RUNNER_LOOK3D_FINDER_BUILD` 传给 runner。未指定时只跳过该安装用例。
