# macOS 3D 文件查看器设计方案

首版面向需要在 Finder 中挑选模型、打开后查看零件和装配体的用户。建议以 macOS 14+、Apple Silicon 为首轮验证范围，采用本地只读导入。兼容范围和性能目标在原型完成后根据实测确定。

## 使用流程

- Finder 选中文件按空格，预览自动居中、完整入镜的等轴测视图。目标是在预览内支持旋转和缩放，关闭与切换文件继续使用 Finder 的标准操作。
- 通过「打开方式」、设为默认查看器后的双击、应用内 ⌘O 或拖放打开文件。每个文档独立维护相机与选中零件。主窗口支持旋转、平移、缩放和适应窗口。
- 单零件默认显示模型。多零件文档可展开零件树、选择和隐藏实例。信息面板显示格式、实例数、三角面数与包围盒尺寸，并注明尺寸单位的来源。

## Xcode 工程与数据流

| 模块 | 职责 |
| --- | --- |
| ViewerApp | SwiftUI 窗口和工具栏，AppKit 接入文件 URL 和打开面板。所有打开入口进入同一文档加载流程。 |
| PreviewExtension | 随应用嵌入的 Quick Look Preview Extension。用遵循 `QLPreviewingController` 的 `NSViewController` 承载模型视图，从 `preparePreviewOfFile` 接收文件 URL。 |
| ModelCore | 接收 URL、显示精度、资源预算和取消信号，后台导入，返回网格、实例树、材质、单位、包围盒及警告。通过窄 C 接口封装 OCCT 和 lib3mf，明确缓冲区所有权，原生异常在桥接层转成导入错误。 |
| ModelViewport | 用 MetalKit 的 `MTKView` 绘制索引网格，统一灯光、坐标轴、取景、拾取和相机控制。主应用与扩展各自创建视图，复用同一实现。 |

导入结果将网格定义与零件实例分开。每个实例存储父节点、本地变换和网格引用。同一颗螺丝出现 100 次时，仅上传一份顶点和索引数据。按实例变换后的整体包围盒取景。统一有单位数据的内部长度单位为毫米，保留来源单位；STL 保留单位未知状态直到用户指定。对原点偏移很大的模型，在上传 GPU 前转换为相对场景中心的坐标。

## 格式支持约定

| 文件 | 读取方式 | 首版验收重点 |
| --- | --- | --- |
| `.stl` | 用 OCCT `RWStl` 读取 ASCII 和二进制三角网格。 | 两种编码的同一模型外形一致；有多个域时保留全部几何。缺少可靠法线时由几何计算。尺寸默认标为模型单位。 |
| `.step`、`.stp` | 用 OCCT `STEPCAFControl_Reader` 进入 XDE 文档，遍历装配体、引用和位置。按零件定义调用 `BRepMesh_IncrementalMesh` 离散曲面。 | 单文件零件和内嵌装配体保留层级、重复实例、名称及可用颜色。提取三角网格时处理面位置和反向面的绕序。检测到缺失外部零件时提示装配不完整。 |
| `.3mf` | 用 3MF Consortium 的 lib3mf 读取，从 build items 遍历对象和 components，组合各级变换并转换单位。 | 覆盖核心几何、多对象、重复实例、基础材质显示色。对影响几何的未知必需扩展报告不支持；切片器工程按其中可识别的模型内容显示。 |

## Finder 接入和大文件行为

主应用的 `CFBundleDocumentTypes` 以 `Viewer` 身份声明支持的内容类型，扩展的 `QLSupportedContentTypes` 引用同一组标识。实施时用真实文件核对目标系统识别出的 UTType，优先使用既有声明，需要补充的第三方类型放入 `UTImportedTypeDeclarations`。在只有本应用和装有其他 CAD 应用的两种环境中分别检查 Finder 的实际选择。

扩展直接读取系统交付的 URL。两个入口共用源代码与随包原生库，各自管理加载任务；冷启动预览无需主应用运行或预热缓存。先在已签名的 Release 应用包内核对原生库、资源及扩展的加载路径，再验证干净机器安装。Finder 图标缩略图可以在后续用独立的 `QLThumbnailProvider` 扩展补充。

主应用对 STEP 使用较细的网格，Quick Look 依据模型尺度和预览尺寸放宽曲面离散公差。固定精度 STL 的主要预算是三角面数和缓冲区大小。3MF 对包内展开量、实例数及网格量设置上限。预览超预算时优先显示可用的内嵌预览图并标识为静态图，否则显示原因并提示用主应用打开。加载任务绑定本次文件请求，切换文件时取消旧任务，检查请求身份后再提交到视图。资源阈值用实测的首帧耗时和峰值内存确定。

## 交付顺序与验收

1. **STL 端到端原型。** 做出 App、Preview Extension 和共享视口，用非对称 STL 验证方向、旋转及自动取景。主应用退出后，在 Finder 按空格检查首次加载、连续切换文件和关闭预览，再从「打开方式」打开同一模型。
2. **STEP 装配。** 以包含旋转实例、重复零件和颜色的装配体为样本，对照 CAD 软件核验实例位置、朝向、零件数和已知尺寸。两种网格精度分别在主应用和 Finder 测试。
3. **3MF 多对象。** 以基础颜色、英寸单位、嵌套组件和未被 build 引用的资源为样本。验收时核对最终摆放、可见对象数及换算后的尺寸。同时验证无可显示网格和缺失组件时的提示。
4. **发布验证。** 在最低目标系统和另一受支持版本上，从安装包复测 ⌘O、拖放、Finder 打开和空格预览。对典型与大型文件记录冷启动首帧、峰值内存、交互帧率及切换后资源释放。固定原生库版本，按实际链接和分发方式核对 OCCT 的 LGPL 2.1 及例外条款、lib3mf 及其第三方许可。

## 技术依据

- Apple Developer Documentation，《Quick Look UI》《Providing thumbnails of your custom file types》《Defining file and data types for your app》《MTKView》。
- Open CASCADE Technology Reference Manual，`RWStl`、`STEPCAFControl_Reader`、`BRepMesh_IncrementalMesh`；OCCT 官方仓库的许可说明。
- 3MF Consortium，3MF Core Specification 与 lib3mf 官方仓库。
