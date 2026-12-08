import SwiftUI
import UniformTypeIdentifiers

struct DocumentView: View {
  @ObservedObject var state: ViewerState
  let open: () -> Void
  let drop: ([URL]) -> Void
  var body: some View {
    HSplitView {
      if let scene = state.scene {
        VStack(alignment: .leading, spacing: 0) {
          Text("零件").font(.headline).padding()
          List(selection: $state.selected) {
            ForEach(scene.roots, id: \.self) { id in PartRow(state: state, scene: scene, id: id) }
          }
          Divider()
          VStack(alignment: .leading, spacing: 6) {
            Text(state.url?.pathExtension.uppercased() ?? "").font(.headline)
            Text(
              "\(scene.parts.filter { $0.mesh >= 0 }.count) 个实例 · \(scene.triangles.formatted()) 个三角面"
            )
            let d = scene.maximum - scene.minimum
            Text(
              [d.x, d.y, d.z].map { $0.formatted(.number.precision(.fractionLength(0...2))) }
                .joined(separator: " × ") + " " + scene.unit)
          }.font(.caption).foregroundStyle(.secondary).padding()
        }.frame(minWidth: 180, idealWidth: 235, maxWidth: 350)
      }
      ModelPane(state: state, preview: false, open: open).frame(minWidth: 340, minHeight: 280)
    }.dropDestination(for: URL.self) { urls, _ in
      drop(urls)
      return !urls.isEmpty
    }
  }
}
private struct PartRow: View {
  @ObservedObject var state: ViewerState
  let scene: RenderScene, id: Int
  @State private var expanded = true
  private var label: some View {
    HStack {
      Image(systemName: scene.parts[id].children.isEmpty ? "cube" : "square.3.layers.3d")
        .foregroundStyle(.secondary)
      Text(scene.parts[id].name).lineLimit(1).help(scene.parts[id].name)
      Spacer()
      Button {
        if !state.hidden.insert(id).inserted { state.hidden.remove(id) }
      } label: {
        Image(systemName: state.hidden.contains(id) ? "eye.slash" : "eye")
      }.buttonStyle(.borderless).accessibilityLabel("切换可见性")
    }.tag(id)
  }
  var body: some View {
    if scene.parts[id].children.isEmpty {
      label
    } else {
      DisclosureGroup(isExpanded: $expanded) {
        ForEach(scene.parts[id].children, id: \.self) { child in
          PartRow(state: state, scene: scene, id: child)
        }
      } label: {
        label
      }
    }
  }
}
final class DocumentWindow: NSWindowController, NSWindowDelegate {
  let state = ViewerState()
  var didClose: (() -> Void)?
  init(owner: ApplicationDelegate) {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    super.init(window: window)
    window.delegate = self
    window.title = "look3D"
    window.minSize = NSSize(width: 580, height: 350)
    window.contentView = NSHostingView(
      rootView: DocumentView(
        state: state, open: { [weak owner] in owner?.chooseFile() },
        drop: { [weak owner] in owner?.open($0) }))
    window.setFrameAutosaveName("ModelWindow")
    window.center()
  }
  required init?(coder: NSCoder) { fatalError("Use init(owner:)") }
  func load(_ url: URL) {
    window?.title = url.lastPathComponent
    window?.representedURL = url
    state.load(url, preview: false)
  }
  func windowWillClose(_ notification: Notification) {
    state.cancel()
    didClose?()
  }
}
@main
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
  private var windows: [DocumentWindow] = []
  static func main() {
    let app = NSApplication.shared
    let delegate = ApplicationDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationWillFinishLaunching(_ notification: Notification) {
    let main = NSMenu()
    func menu(_ title: String) -> NSMenu {
      let item = NSMenuItem()
      main.addItem(item)
      let menu = NSMenu(title: title)
      item.submenu = menu
      return menu
    }
    let appMenu = menu("look3D")
    appMenu.addItem(
      withTitle: "退出 look3D", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let files = menu("文件")
    let choose = files.addItem(withTitle: "打开…", action: #selector(chooseFile), keyEquivalent: "o")
    choose.target = self
    files.addItem(
      withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let view = menu("显示")
    let fit = view.addItem(withTitle: "适应窗口", action: #selector(fitWindow), keyEquivalent: "0")
    fit.target = self
    NSApp.mainMenu = main
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    if windows.isEmpty { _ = newWindow() }
    NSApp.activate(ignoringOtherApps: true)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool)
    -> Bool
  {
    if !visible { _ = newWindow() }
    return true
  }
  private func newWindow() -> DocumentWindow {
    let w = DocumentWindow(owner: self)
    windows.append(w)
    w.didClose = { [weak self, weak w] in self?.windows.removeAll { $0 === w } }
    w.showWindow(nil)
    return w
  }
  @objc func fitWindow() { windows.first { $0.window?.isKeyWindow == true }?.state.fitRequest += 1 }
  @objc func chooseFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = ["stl", "step", "stp", "3mf"].compactMap {
      UTType(filenameExtension: $0)
    }
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK { open(panel.urls) }
  }
  func application(_ application: NSApplication, open urls: [URL]) { open(urls) }
  func open(_ urls: [URL]) {
    for url in urls where url.isFileURL {
      let w = windows.first { $0.state.url == nil } ?? newWindow()
      w.load(url)
      w.showWindow(nil)
    }
  }
}
