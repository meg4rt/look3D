# look3D

[English](README.md)

look3D 是一款原生 macOS 只读 3D 文件查看器。在 Finder 中按**空格键**即可预览模型；需要逐件查看装配体时，可以在主应用中打开。文件读取和渲染都在 Mac 本地完成，离线也能使用。

**系统要求：** Apple Silicon（M 系列芯片），macOS 14 或更高版本。发布的 DMG 已包含主应用、Quick Look 扩展和原生动态库。运行时无需安装 Homebrew，也无需开发者账号。当前版本仅支持 arm64。已在 macOS 27.2.1 上实测；macOS 14 是最低部署目标，尚待实机验证。

## 支持的文件格式

| 格式 | 可查看的内容 |
| --- | --- |
| STL（`.stl`） | ASCII 和二进制网格，支持包含多个实体的文件。STL 文件不指定长度单位，因此尺寸面板显示为**模型单位**。 |
| STEP（`.step`、`.stp`） | 单文件中内嵌的零件和装配体，包括名称、装配位置，以及文件中可用的零件颜色和面颜色。尺寸以毫米显示。 |
| 3MF（`.3mf`） | 构建板上的对象、嵌套组件、共享网格及基础材质、面颜色和 Bambu Studio 耗材颜色。支持 Production 扩展，可以解析同一包内多个模型文件之间的组件引用。尺寸以毫米显示。 |

每个文件使用独立窗口。通过零件树可以单独选中或隐藏某个实例，同时保留其余装配体。重复零件共享网格缓冲区。信息面板显示实例数、三角面数以及模型沿坐标轴的包围盒尺寸。当前版本暂不支持纹理、外部 STEP 装配文件和切片器专有打印参数。

## 从 DMG 安装

1. 在本项目的 GitHub 页面进入 **Releases**。在 **Assets** 下下载 `look3D-1.1-macOS-arm64.dmg`。
2. 双击打开 DMG，将 **look3D.app** 拖到窗口中的 **Applications（应用程序）** 快捷方式。推出磁盘映像，再从“应用程序”启动 **look3D**。
3. **如果 macOS 首次启动时拦截应用**，先关闭提示，然后打开 **苹果菜单 → 系统设置 → 隐私与安全性**，向下滚动到“安全性”，找到与 **look3D** 对应的提示，点击 **“仍要打开”**。如果系统要求，请验证身份并确认打开。当前发行包使用临时签名（ad hoc），尚未经过 Apple 公证。请仅对你信任的副本授权；“仍要打开”会在尝试启动并被拦截后出现。[Apple 官方说明](https://support.apple.com/zh-cn/102445)
4. 在 Finder 中选中一个 STL、STEP 或 3MF 文件，按**空格键**试用快速预览。你可以继续用原来的默认应用双击打开文件。如果多个应用为同一格式提供预览，macOS 会选择预览提供程序。

## 查看模型

| 操作 | 方法 |
| --- | --- |
| 打开文件 | 按 **⌘O**，把文件拖到 look3D 窗口，或在 Finder 选择**打开方式 → look3D** |
| 旋转 | 在模型视口中拖动 |
| 平移 | 按住 Shift 拖动，或按住鼠标右键拖动 |
| 缩放 | 滚动鼠标滚轮，或在触控板上双指捏合 |
| 完整显示模型 | 按 **⌘0**，或点视口右下角的适应窗口按钮 |
| 选择或隐藏零件 | 点击模型或零件树中的条目进行选择；点击条目旁的眼睛图标切换可见性 |

Finder 预览使用比主窗口更小的资源预算。交互预览最多显示 **100 万个三角面**，估算网格缓冲区上限为 **96 MiB**；重复实例计入可见三角面数。STL 和 STEP 预览的文件大小上限分别为 64 MiB 和 32 MiB。3MF 超出几何预算，或模型 XML 展开后超过 96 MiB 时，look3D 会在有内嵌缩略图时显示静态预览。要查看完整模型，可以在主应用中打开文件。

## 从源码编译

在 Apple Silicon Mac 上安装带 macOS SDK 的 **Xcode**，以及 **CMake** 和 **Ninja**。首次打开 Xcode 完成初始化，并在 **Xcode → Settings → Locations → Command Line Tools** 中选中该 Xcode。若使用 Homebrew，可运行 `brew install cmake ninja` 安装这两个构建工具。

通过仓库的 **Code** 按钮克隆项目，或下载源码 ZIP 并解压。在终端进入包含 `look3D.xcodeproj` 的目录，运行：

```sh
./Scripts/bootstrap.sh
./Scripts/build.sh Release
open dist/look3D.app
```

第一条命令下载并校验 Open CASCADE 7.9.3 和 lib3mf 2.5.0，应用项目自带的 OCCT 补丁，并编译所需的 OCCT 库。内存较小的机器可用 `BUILD_JOBS=4 ./Scripts/bootstrap.sh` 限制编译并发。第二条命令构建主应用和扩展，将动态库放入应用包，再验证签名。日常开发可直接打开 `look3D.xcodeproj`，选择 **look3D** scheme 和 **My Mac** 后按 **⌘R**。仓库包含完整的 Xcode 工程；只有修改 `project.yml` 并重新生成工程时才需要 XcodeGen。

要使用项目自带的样本测试导入器，运行：

```sh
./Scripts/probe.sh
python3 Tests/fixtures.py
```

要将 Release 构建打包为可上传到 GitHub Releases 的安装文件，运行：

```sh
./Scripts/package-dmg.sh
```

脚本会验证 `dist/look3D.app`，从应用中读取版本号与架构，并在 `dist/` 下生成压缩的只读 DMG。发布时，将生成的 `.dmg` 作为 **Release asset** 上传即可。[测试结果与覆盖范围](TESTING.md)

## 许可证

look3D 的原创代码采用 [MIT 许可证](LICENSE)。第三方组件遵循各自的许可证：[OCCT LGPL 2.1](Licenses/LICENSE_LGPL_21.txt) 及其[例外条款](Licenses/OCCT_LGPL_EXCEPTION.txt)、[lib3mf BSD 许可证](Licenses/lib3mf.txt)，以及 [MiniZip 的 zlib 风格许可声明](Core/MiniZip/unzip.h)。
