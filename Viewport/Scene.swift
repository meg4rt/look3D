import MetalKit
import SwiftUI

struct RenderMesh {
  let positions: MTLBuffer
  let indices: MTLBuffer
  let faceColors: MTLBuffer?
  let count: Int
  let origin: SIMD3<Double>
}
struct Part: Identifiable {
  let id, parent, mesh: Int
  let name: String
  let world: simd_double4x4
  let color: SIMD4<Float>
  var children: [Int] = []
}
final class RenderScene {
  var meshes: [RenderMesh] = []
  var parts: [Part] = []
  var roots: [Int] = []
  var triangles = 0
  let minimum, maximum: SIMD3<Double>
  let unit: String
  init(native: OpaquePointer, device: MTLDevice, unit: String,
       filaments: FilamentColors?, check: () throws -> Void) throws {
    self.unit = unit
    let bounds = mvBounds(native)
    minimum = bounds.minimum
    maximum = bounds.maximum
    for i in 0..<mvMeshCount(native) {
      try check()
      let m = mvMesh(native, i)
      guard let vertices = m.positions, let indices = m.indices, m.indexCount > 0,
        m.vertexCount > 0,
        let v = device.makeBuffer(
          bytes: vertices, length: Int(m.vertexCount) * MemoryLayout<SIMD3<Float>>.stride,
          options: .storageModeShared),
        let f = device.makeBuffer(
          bytes: indices, length: Int(m.indexCount) * 4, options: .storageModeShared)
      else { throw ImportFailure("网格无效或图形内存不足") }
      meshes.append(
        RenderMesh(
          positions: v, indices: f,
          faceColors: m.faceColors.flatMap {
            device.makeBuffer(
              bytes: $0, length: Int(m.indexCount) / 3 * 4, options: .storageModeShared)
          }, count: Int(m.indexCount), origin: m.origin))
    }
    // Nodes arrive in preorder. Keep filament assignments scoped to each build item,
    // even when two instances share the same geometry or local part ID.
    var objectColors: FilamentColors.ObjectColors?
    for i in 0..<mvNodeCount(native) {
      try check()
      let n = mvNode(native, i)
      let parent = Int(n.parent)
      let mesh = Int(n.mesh)
      let id = Int(i)
      let world = parent < 0 ? n.local : parts[parent].world * n.local
      if parent < 0 { objectColors = filaments?.objects[n.modelResourceID] }
      let filament = objectColors?.parts[n.modelResourceID] ?? objectColors?.base
      parts.append(
        Part(
          id: id, parent: parent, mesh: mesh, name: String(cString: n.name), world: world,
          color: n.hasMaterialColor ? n.color : (filament ?? n.color)))
      if parent < 0 { roots.append(id) } else { parts[parent].children.append(id) }
      guard mesh >= 0 else { continue }
      let m = meshes[mesh]
      triangles += m.count / 3
    }
  }
}
private final class ImportJob {
  let raw = mvJobCreate()!
  private let lock = NSLock()
  private var stopped = false
  func cancel() {
    lock.lock()
    stopped = true
    lock.unlock()
    mvJobCancel(raw)
  }
  func check() throws {
    lock.lock()
    defer { lock.unlock() }
    if stopped { throw CancellationError() }
  }
  deinit { mvJobFree(raw) }
}
final class ViewerState: ObservableObject {
  // Each host process shares one lane across all windows, including buffer upload.
  private static let importQueue = DispatchQueue(label: "look3D.model-import", qos: .userInitiated)
  @Published var scene: RenderScene?
  @Published var image: NSImage?
  @Published var loading = false
  @Published var progress = 0.0
  @Published var message: String?
  @Published var url: URL?
  @Published var selected: Int?
  @Published var hidden = Set<Int>()
  @Published var fitRequest = 0
  private var job: ImportJob?
  private var timer: Timer?
  private var completion: ((Error?) -> Void)?
  func cancel() {
    job?.cancel()
    job = nil
    timer?.invalidate()
    timer = nil
    loading = false
    let callback = completion
    completion = nil
    callback?(CancellationError())
  }
  func load(_ url: URL, preview: Bool, completion: ((Error?) -> Void)? = nil) {
    cancel()
    self.url = url
    scene = nil
    image = nil
    selected = nil
    hidden = []
    message = nil
    let request = ImportJob()
    job = request
    self.completion = completion
    progress = 0
    loading = true
    timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
      self?.progress = mvProgress(request.raw)
    }
    Self.importQueue.async { [weak self] in
      guard (try? request.check()) != nil else { return }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let result = Result { () -> (RenderScene?, Data?) in
        let is3MF = url.pathExtension.lowercased() == "3mf"
        if is3MF,
          let data = try PackagePreview.inspect(url, preview: preview, check: request.check)
        {
          return (nil, data)
        }
        guard let native = mvLoad(request.raw, url.path, preview) else {
          try request.check()
          if preview && is3MF && mvExceededPreviewLimit(request.raw) {
            return (nil, try PackagePreview.thumbnail(at: url))
          }
          throw ImportFailure(String(cString: mvError(request.raw)))
        }
        defer { mvSceneFree(native) }
        try request.check()
        guard let device = MTLCreateSystemDefaultDevice() else {
          throw ImportFailure("Metal 设备不可用")
        }
        let scene = try RenderScene(
          native: native, device: device,
          unit: url.pathExtension.lowercased() == "stl" ? "模型单位" : "mm",
          filaments: is3MF ? try FilamentColors(url, check: request.check) : nil,
          check: request.check)
        return (scene, nil)
      }
      DispatchQueue.main.async {
        guard let self, self.job === request else { return }
        self.timer?.invalidate()
        self.timer = nil
        self.job = nil
        self.loading = false
        switch result {
        case .success(let (scene, data)):
          self.scene = scene
          self.image = data.flatMap(NSImage.init(data:))
          if scene == nil && self.image == nil { self.message = "内嵌预览图无法读取，请用主应用打开" }
        case .failure(let error): self.message = error.localizedDescription
        }
        let callback = self.completion
        self.completion = nil
        callback?(nil)
      }
    }
  }
  deinit {
    job?.cancel()
    timer?.invalidate()
  }
}
