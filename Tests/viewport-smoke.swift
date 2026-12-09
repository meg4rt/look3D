import AppKit
import MetalKit

// Exercise the shipping loader and renderer without requiring Finder automation privileges.
@main struct ViewportSmoke {
  @MainActor static func main() throws {
    _ = NSApplication.shared
    let state = ViewerState()
    let view = ModelView()
    guard view.failure == nil, let device = view.device, let queue = device.makeCommandQueue()
    else { throw ImportFailure(view.failure ?? "Metal unavailable") }
    view.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
    view.drawableSize = view.frame.size
    let target = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: 640, height: 480, mipmapped: false)
    target.usage = .renderTarget
    target.storageMode = .shared
    let rgb = device.makeTexture(descriptor: target)!
    target.pixelFormat = .depth32Float
    target.storageMode = .private
    let depth = device.makeTexture(descriptor: target)!
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = rgb
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = depth
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    func frame() throws {
      let cb = queue.makeCommandBuffer()!
      view.render(pass, command: cb, picking: false)
      cb.commit()
      cb.waitUntilCompleted()
      if let e = cb.error { throw e }
    }
    func pixels() -> [UInt32] {
      var value = [UInt32](repeating: 0, count: 640 * 480)
      value.withUnsafeMutableBytes {
        rgb.getBytes(
          $0.baseAddress!, bytesPerRow: 640 * 4, from: MTLRegionMake2D(0, 0, 640, 480),
          mipmapLevel: 0)
      }
      return value
    }
    func waitForLoad() throws {
      let expiry = Date().addingTimeInterval(120)
      while state.loading && Date() < expiry {
        RunLoop.current.run(until: Date().addingTimeInterval(0.003))
      }
      if state.loading || state.message != nil { throw ImportFailure(state.message ?? "Timed out") }
    }
    var arguments = CommandLine.arguments.dropFirst()
    let checksFilaments = arguments.first == "--filament-fixture"
    if checksFilaments { arguments = arguments.dropFirst() }
    let inputs = arguments.map { URL(fileURLWithPath: $0) }
    if checksFilaments && inputs.isEmpty { throw ImportFailure("Missing filament fixture") }
    for url in inputs {
      let large = ["rose complete.3mf", "Hogwarts.3mf"].contains(url.lastPathComponent)
      let start = Date()
      state.load(url, preview: !large)
      try waitForLoad()
      view.display(state)
      try frame()
      let first = Date().timeIntervalSince(start)
      let original = pixels()
      let drawn = original.filter { $0 != original[0] }.count
      guard drawn > 30 else { throw ImportFailure("Blank viewport: \(url.lastPathComponent)") }
      if checksFilaments && url == inputs.first {
        var cancellationChecks = 0
        do {
          _ = try FilamentColors(url) {
            cancellationChecks += 1
            if cancellationChecks == 7 { throw CancellationError() }
          }
          throw ImportFailure("Filament parsing ignored cancellation")
        } catch is CancellationError {
          // Cancellation while visiting object parts must unwind and close the archive.
        }
        let meshes = state.scene!.parts.filter { $0.mesh >= 0 }
        let red = SIMD4<Float>(1, 0, 0, 1)
        let green = SIMD4<Float>(0, 1, 0, 1)
        guard meshes.count == 2,
          meshes.first(where: { $0.name == "Inherited" })?.color == green,
          meshes.first(where: { $0.name == "Override" })?.color == red
        else { throw ImportFailure("Object inheritance or part filament override failed") }
        let redPixels = original.filter { pixel in
          let r = Int(pixel >> 16 & 255), g = Int(pixel >> 8 & 255), b = Int(pixel & 255)
          return r > 70 && r > g * 2 && r > b * 2
        }.count
        let greenPixels = original.filter { pixel in
          let r = Int(pixel >> 16 & 255), g = Int(pixel >> 8 & 255), b = Int(pixel & 255)
          return g > 70 && g > r * 2 && g > b * 2
        }.count
        guard redPixels > 15 && greenPixels > 15 else {
          throw ImportFailure("Both filament colors were not rendered")
        }
        print("Filament colors rendered red=\(redPixels) green=\(greenPixels)")
      }
      // Selecting a root changes the visible pixels and hiding every root clears the framebuffer.
      state.selected = state.scene!.roots.first
      view.display(state)
      try frame()
      guard pixels() != original else { throw ImportFailure("Selection did not change rendering") }
      state.hidden = Set(state.scene!.roots)
      view.display(state)
      try frame()
      guard Set(pixels()).count == 1 else { throw ImportFailure("Hidden parts visible") }
      state.hidden = []
      state.selected = nil
      view.display(state)
      view.magnify(by: 1.3)
      try frame()
      guard pixels() != original else { throw ImportFailure("Zoom did not change the image") }
      let before = pixels()
      view.orbit(dx: 30, dy: 10)
      try frame()
      guard pixels() != before else { throw ImportFailure("Rotation did not change the image") }
      let loop = Date()
      for _ in 0..<30 {
        view.orbit(dx: 2, dy: 0)
        try frame()
      }
      let fps = 30 / Date().timeIntervalSince(loop)
      print(
        "\(url.lastPathComponent) roots=\(state.scene!.roots.count) pixels=\(drawn) first=\(String(format:"%.3f",first))s offscreenFPS=\(Int(fps))"
      )
      if large {
        state.load(url, preview: true)
        try waitForLoad()
        guard state.image != nil && state.scene == nil else {
          throw ImportFailure("Missing embedded preview")
        }
        print("Large preview image \(state.image!.size)")
      }
    }
    if inputs.count > 1 {
      let largest = inputs.first { $0.lastPathComponent == "rose complete.3mf" }
      for i in 0..<20 {
        state.load(largest ?? inputs[i % inputs.count], preview: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }
      let last = inputs[0]
      state.load(last, preview: false)
      try waitForLoad()
      guard state.url == last && state.scene != nil else { throw ImportFailure("Stale load") }
      print("20 superseded loads passed")
    }
  }
}
