import SwiftUI

struct ModelPane: View {
  @ObservedObject var state: ViewerState
  let preview: Bool
  var open: (() -> Void)? = nil
  var body: some View {
    ZStack {
      Color(red: 0.09, green: 0.115, blue: 0.14)
      if let message = state.message {
        ContentUnavailableView(
          "无法显示模型", systemImage: "exclamationmark.triangle", description: Text(message))
      } else if state.loading {
        VStack(spacing: 14) {
          ProgressView()
          Text("正在读取模型…")
          if state.progress > 0 { ProgressView(value: min(1, state.progress)).frame(width: 160) }
          if !preview { Button("取消") { state.cancel() } }
        }
      } else if let image = state.image {
        Image(nsImage: image).resizable().scaledToFit().padding(20)
        VStack {
          Spacer()
          Text("静态预览 · 在主应用中打开以旋转").padding(9).background(.regularMaterial, in: Capsule())
        }.padding()
      } else if state.scene != nil {
        MetalViewport(state: state)
        VStack {
          Spacer()
          HStack {
            Spacer()
            Button {
              state.fitRequest += 1
            } label: {
              Image(systemName: "arrow.up.left.and.down.right.magnifyingglass")
            }.help("适应窗口").accessibilityLabel("适应窗口").padding(12)
          }
        }
      } else if let open {
        VStack(spacing: 16) {
          Image(systemName: "cube.transparent").font(.system(size: 52, weight: .thin))
          Text("打开 3D 模型").font(.title2)
          Text("将 STL、STEP 或 3MF 文件拖到此处").foregroundStyle(.secondary)
          Button("选择文件…", action: open)
        }
      }
    }.preferredColorScheme(.dark)
  }
}
