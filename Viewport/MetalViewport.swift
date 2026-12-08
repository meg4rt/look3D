import MetalKit
import OSLog
import SwiftUI

private let shaderSource = """
  #include <metal_stdlib>
  using namespace metal;
  struct Uniforms { float4x4 clip; float4x4 model; float4 color; };
  struct Raster { float4 position [[position]]; float3 point; float4 color; };
  vertex Raster vertexMain(uint id [[vertex_id]], device const float3 *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
      float4 p = float4(v[id],1); return {u.clip*p, (u.model*p).xyz, u.color};
  }
  fragment float4 fragmentMain(Raster in [[stage_in]], uint face [[primitive_id]], device const uint *materials [[buffer(0)]], constant uint &useMaterial [[buffer(1)]]) {
      float3 n = normalize(cross(dfdx(in.point),dfdy(in.point)));
      float light = 0.48 + 0.44 * abs(dot(n,normalize(float3(-0.4,0.3,0.85)))) + 0.08 * abs(n.x);
      uint c = useMaterial ? materials[face] : 0;
      float3 tint = c ? float3(c&255,(c>>8)&255,(c>>16)&255)/255.0 : in.color.rgb;
      return float4(tint * light,1);
  }
  fragment float4 pickMain(Raster in [[stage_in]]) { return in.color; }
  """
private struct Uniforms {
  var clip, model: simd_float4x4
  var color: SIMD4<Float>
}
private func floats(_ m: simd_double4x4) -> simd_float4x4 {
  .init(SIMD4(m.columns.0), SIMD4(m.columns.1), SIMD4(m.columns.2), SIMD4(m.columns.3))
}
final class ModelView: MTKView, MTKViewDelegate {
  private var pipeline, pickPipeline: MTLRenderPipelineState?
  private var depth: MTLDepthStencilState?
  private var queue: MTLCommandQueue?
  private var scene: RenderScene?
  private var selected: Int?, hiddenParts = Set<Int>(), fitRequest = -1
  private var yaw = -0.65, pitch = 0.54, zoom = 1.0, pan = SIMD2<Double>.zero
  private var dragged = false
  private var firstFramePending = false
  private static let logger = Logger(subsystem: "local.formviewer", category: "viewport")
  var select: ((Int?) -> Void)?
  var failure: String?
  init() {
    super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
    guard let device else {
      failure = "Metal 设备不可用"
      return
    }
    colorPixelFormat = .bgra8Unorm
    depthStencilPixelFormat = .depth32Float
    clearColor = MTLClearColor(red: 0.09, green: 0.115, blue: 0.14, alpha: 1)
    queue = device.makeCommandQueue()
    do {
      let lib = try device.makeLibrary(source: shaderSource, options: nil)
      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = lib.makeFunction(name: "vertexMain")
      descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
      descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
      descriptor.fragmentFunction = lib.makeFunction(name: "fragmentMain")
      pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
      descriptor.fragmentFunction = lib.makeFunction(name: "pickMain")
      pickPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
      let ds = MTLDepthStencilDescriptor()
      ds.depthCompareFunction = .less
      ds.isDepthWriteEnabled = true
      depth = device.makeDepthStencilState(descriptor: ds)
    } catch { failure = error.localizedDescription }
    delegate = self
    isPaused = true
    enableSetNeedsDisplay = true
  }
  required init(coder: NSCoder) { fatalError("Use init()") }
  func display(_ state: ViewerState) {
    if scene !== state.scene || fitRequest != state.fitRequest {
      resetCamera()
      fitRequest = state.fitRequest
    }
    if scene !== state.scene { firstFramePending = true }
    scene = state.scene
    selected = state.selected
    hiddenParts = state.hidden
    needsDisplay = true
  }
  private func resetCamera() {
    yaw = -0.65
    pitch = 0.54
    zoom = 1
    pan = .zero
  }
  func render(_ pass: MTLRenderPassDescriptor, command: MTLCommandBuffer, picking: Bool) {
    guard let scene, let pipeline = picking ? pickPipeline : pipeline,
      let encoder = command.makeRenderCommandEncoder(descriptor: pass)
    else { return }
    defer { encoder.endEncoding() }
    encoder.setRenderPipelineState(pipeline)
    encoder.setDepthStencilState(depth)
    let span = max(simd_length(scene.maximum - scene.minimum) / 2, 1e-9)
    let center = (scene.maximum + scene.minimum) / 2
    let aspect = max(Double(drawableSize.width) / max(Double(drawableSize.height), 1), 0.001)
    let scale = 0.92 * zoom * min(1, aspect)
    let eye = SIMD3(cos(pitch) * cos(yaw), cos(pitch) * sin(yaw), sin(pitch))
    let right = simd_normalize(simd_cross(SIMD3(0, 0, 1), eye))
    let up = simd_cross(eye, right)
    let view = simd_double4x4(rows: [
      SIMD4(right * scale / aspect, pan.x), SIMD4(up * scale, pan.y), SIMD4(-eye * 0.45, 0.5),
      SIMD4(0, 0, 0, 1),
    ])
    var suppressed = hiddenParts
    var highlighted = Set<Int>()
    for p in scene.parts {
      if suppressed.contains(p.parent) { suppressed.insert(p.id) }
      if suppressed.contains(p.id) { continue }
      if p.id == selected || highlighted.contains(p.parent) { highlighted.insert(p.id) }
      guard p.mesh >= 0 else { continue }
      let mesh = scene.meshes[p.mesh]
      var normalized = p.world
      normalized.columns.3 = p.world * SIMD4(mesh.origin, 1) - SIMD4(center, 0)
      for i in 0..<4 { normalized[i] /= span }
      normalized.columns.3.w = 1
      let code = p.id + 1
      let color =
        picking
        ? SIMD4(Float(code & 255), Float((code >> 8) & 255), Float((code >> 16) & 255), 255) / 255
        : (highlighted.contains(p.id) ? SIMD4(1, 0.67, 0.25, 1) : p.color)
      var uniforms = Uniforms(
        clip: floats(view * normalized), model: floats(normalized), color: color)
      encoder.setVertexBuffer(mesh.positions, offset: 0, index: 0)
      encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
      if !picking {
        var useMaterial: UInt32 = mesh.faceColors != nil && !highlighted.contains(p.id) ? 1 : 0
        encoder.setFragmentBuffer(mesh.faceColors ?? mesh.indices, offset: 0, index: 0)
        encoder.setFragmentBytes(&useMaterial, length: 4, index: 1)
      }
      encoder.drawIndexedPrimitives(
        type: .triangle, indexCount: mesh.count, indexType: .uint32, indexBuffer: mesh.indices,
        indexBufferOffset: 0)
    }
  }
  func draw(in view: MTKView) {
    guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
      let buffer = queue?.makeCommandBuffer()
    else { return }
    render(pass, command: buffer, picking: false)
    if firstFramePending, scene != nil {
      firstFramePending = false
      buffer.addCompletedHandler { frame in
        if frame.status == .completed {
          Self.logger.notice("Model frame rendered")
        } else {
          Self.logger.error("Metal frame failed")
        }
      }
    }
    buffer.present(drawable)
    buffer.commit()
  }
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsDisplay = true }
  private func pick(_ point: CGPoint) {
    guard let device, let command = queue?.makeCommandBuffer(), let scene else { return }
    let w = Int(drawableSize.width)
    let h = Int(drawableSize.height)
    guard w > 0, h > 0 else { return }
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    desc.usage = .renderTarget
    desc.storageMode = .private
    guard let color = device.makeTexture(descriptor: desc) else { return }
    desc.pixelFormat = .depth32Float
    guard let z = device.makeTexture(descriptor: desc),
      let pixel = device.makeBuffer(length: 256, options: .storageModeShared)
    else { return }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = color
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = z
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    render(pass, command: command, picking: true)
    guard let blit = command.makeBlitCommandEncoder() else { return }
    let x = min(w - 1, max(0, Int(point.x / bounds.width * Double(w))))
    let y = min(
      h - 1,
      max(0, Int((isFlipped ? point.y : bounds.height - point.y) / bounds.height * Double(h))))
    blit.copy(
      from: color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: x, y: y, z: 0),
      sourceSize: .init(width: 1, height: 1, depth: 1), to: pixel, destinationOffset: 0,
      destinationBytesPerRow: 256, destinationBytesPerImage: 256)
    blit.endEncoding()
    command.addCompletedHandler { [weak self] _ in
      let b = pixel.contents().assumingMemoryBound(to: UInt8.self)
      let id = Int(b[2]) + Int(b[1]) * 256 + Int(b[0]) * 65536 - 1
      DispatchQueue.main.async {
        guard self?.scene === scene else { return }
        self?.select?(id >= 0 ? id : nil)
      }
    }
    command.commit()
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { dragged = false }
  override func mouseDragged(with event: NSEvent) {
    dragged = true
    if event.modifierFlags.contains(.shift) {
      move(event)
    } else {
      orbit(dx: event.deltaX, dy: event.deltaY)
    }
    needsDisplay = true
  }
  func orbit(dx: Double, dy: Double) {
    yaw -= dx * 0.009
    pitch = min(1.54, max(-1.54, pitch + dy * 0.009))
    needsDisplay = true
  }
  func magnify(by scale: Double) {
    zoom = min(100, max(0.02, zoom * scale))
    needsDisplay = true
  }
  override func mouseUp(with event: NSEvent) {
    if !dragged { pick(convert(event.locationInWindow, from: nil)) }
  }
  private func move(_ e: NSEvent) {
    pan += SIMD2(2 * e.deltaX / max(bounds.width, 1), -2 * e.deltaY / max(bounds.height, 1))
    needsDisplay = true
  }
  override func rightMouseDragged(with event: NSEvent) { move(event) }
  override func scrollWheel(with event: NSEvent) {
    magnify(by: exp(event.scrollingDeltaY * 0.015))
  }
  override func magnify(with event: NSEvent) {
    magnify(by: 1 + event.magnification)
  }
}
struct MetalViewport: NSViewRepresentable {
  @ObservedObject var state: ViewerState
  func makeNSView(context: Context) -> ModelView {
    let v = ModelView()
    v.select = { [weak state] id in state?.selected = id }
    if let failure = v.failure { DispatchQueue.main.async { state.message = failure } }
    return v
  }
  func updateNSView(_ view: ModelView, context: Context) { view.display(state) }
}
