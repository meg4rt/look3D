import AppKit
import CryptoKit
import XCTest

final class ViewerUITests: XCTestCase {
  func testOpenModelInBuiltApplication() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("UITest.stl")
    let triangle = """
      solid test
      facet normal 0 0 1
      outer loop
      vertex 0 0 0
      vertex 1 0 0
      vertex 0 1 0
      endloop
      endfacet
      endsolid test
      """
    try triangle.write(to: file, atomically: true, encoding: .utf8)
    let app = XCUIApplication()
    app.launch()
    defer { app.terminate() }
    app.typeKey("o", modifierFlags: .command)
    let panel = app.descendants(matching: .any)["open-panel"].firstMatch
    XCTAssertTrue(panel.waitForExistence(timeout: 10))
    app.typeKey(.escape, modifierFlags: [])
    app.open(file)
    let window = app.windows[file.lastPathComponent]
    XCTAssertTrue(window.waitForExistence(timeout: 10))
    XCTAssertTrue(window.buttons["适应窗口"].firstMatch.waitForExistence(timeout: 10))
  }

  func testInstalledFinderPreviews() throws {
    // This is an installation acceptance test. Point it to the Release product being accepted.
    let variable = "LOOK3D_FINDER_BUILD"
    guard let productPath = ProcessInfo.processInfo.environment[variable], !productPath.isEmpty
    else {
      throw XCTSkip("设置 LOOK3D_FINDER_BUILD 为待验收的 Release 应用包路径后运行安装验收")
    }
    let product = URL(fileURLWithPath: productPath)
    let home = URL(
      fileURLWithFileSystemRepresentation: getpwuid(getuid()).pointee.pw_dir, isDirectory: true,
      relativeTo: nil)
    let installed = home.appendingPathComponent("Applications/look3D.app")
    guard try resources(of: product) == resources(of: installed) else {
      XCTFail("安装副本与本次待验收的 Release 构建不同")
      return
    }
    let downloads = home.appendingPathComponent("Downloads")
    let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
    // STL may be handled by macOS itself. Verify our provider with its registered STEP and 3MF types.
    for sample in ["厨房水槽下水滤网v2.step", "Vaso_interno_LECA.3mf", "Hogwarts.3mf", "rose complete.3mf"]
    {
      let file = downloads.appendingPathComponent(sample)
      XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), sample)
      NSWorkspace.shared.activateFileViewerSelecting([file])
      finder.activate()
      finder.typeKey(.space, modifierFlags: [])
      defer { finder.typeKey(.escape, modifierFlags: []) }
      if ["Hogwarts.3mf", "rose complete.3mf"].contains(sample) {
        XCTAssertTrue(
          finder.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "静态预览", "静态预览")
          ).firstMatch
            .waitForExistence(timeout: 8), sample)
      } else {
        XCTAssertTrue(
          finder.windows.containing(.button, identifier: "适应窗口").firstMatch.waitForExistence(
            timeout: 8), sample)
      }
    }
  }

  private func resources(of app: URL) throws -> [String: Data] {
    let root = app.appendingPathComponent("Contents")
    var hashes = [String: Data]()
    let manager = FileManager.default
    func visit(_ directory: URL, _ prefix: String) throws {
      for file in try manager.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      {
        let path = prefix + file.lastPathComponent
        let type = try file.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        if type.isSymbolicLink == true {
          hashes[path] = Data(try manager.destinationOfSymbolicLink(atPath: file.path).utf8)
        } else if type.isDirectory == true {
          try visit(file, path + "/")
        } else {
          hashes[path] = Data(SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)))
        }
      }
    }
    try visit(root, "")
    return hashes
  }
}
