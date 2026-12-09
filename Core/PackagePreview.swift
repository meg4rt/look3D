import Foundation

struct ImportFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

// Inspect the central directory before asking lib3mf to inflate model XML.
enum PackagePreview {
  static func inspect(_ url: URL, preview: Bool, check: () throws -> Void) throws -> Data? {
    guard let archive = unzOpen64(url.path) else { throw ImportFailure("3MF 压缩包无法读取") }
    defer { unzClose(archive) }
    var modelBytes: UInt64 = 0
    var total: UInt64 = 0
    var entries = 0
    var status = unzGoToFirstFile(archive)
    while status == UNZ_OK {
      var info = unz_file_info64()
      var name = [CChar](repeating: 0, count: 2048)
      guard
        unzGetCurrentFileInfo64(archive, &info, &name, UInt(name.count), nil, 0, nil, 0) == UNZ_OK,
        info.size_filename < name.count
      else { throw ImportFailure("3MF 文件目录无效") }
      try check()
      entries += 1
      let (sum, overflow) = total.addingReportingOverflow(info.uncompressed_size)
      guard !overflow, sum <= 4_294_967_296, entries <= 100_000 else {
        throw ImportFailure("3MF 展开大小或文件数量超出读取预算")
      }
      total = sum
      if String(cString: name).lowercased().hasSuffix(".model") {
        modelBytes += info.uncompressed_size
      }
      status = unzGoToNextFile(archive)
    }
    guard status == UNZ_END_OF_LIST_OF_FILE else { throw ImportFailure("3MF 文件目录不完整") }
    guard preview, modelBytes > 96 * 1024 * 1024 else { return nil }
    return try thumbnail(in: archive)
  }

  static func thumbnail(at url: URL) throws -> Data {
    guard let archive = unzOpen64(url.path) else { throw ImportFailure("3MF 压缩包无法读取") }
    defer { unzClose(archive) }
    return try thumbnail(in: archive)
  }

  static func read(_ name: String, in archive: unzFile, limit: Int) -> Data? {
    var info = unz_file_info64()
    guard unzLocateFile(archive, name, 2) == UNZ_OK,
      unzGetCurrentFileInfo64(archive, &info, nil, 0, nil, 0, nil, 0) == UNZ_OK,
      info.uncompressed_size > 0, info.uncompressed_size <= limit,
      unzOpenCurrentFile(archive) == UNZ_OK
    else { return nil }
    var data = Data(count: Int(info.uncompressed_size))
    let n = data.withUnsafeMutableBytes {
      unzReadCurrentFile(archive, $0.baseAddress, UInt32($0.count))
    }
    let crc = unzCloseCurrentFile(archive)
    return n == data.count && crc == UNZ_OK ? data : nil
  }

  private static func thumbnail(in archive: unzFile) throws -> Data {
    if let rel = read("_rels/.rels", in: archive, limit: 1 << 20),
      let doc = try? XMLDocument(data: rel, options: [.nodeLoadExternalEntitiesNever])
    {
      for child in doc.rootElement()?.children ?? [] {
        guard let element = child as? XMLElement,
          element.attribute(forName: "Type")?.stringValue?.hasSuffix("/metadata/thumbnail") == true,
          let target = element.attribute(forName: "Target")?.stringValue
        else { continue }
        if let image = read(
          target.trimmingCharacters(in: CharacterSet(charactersIn: "/")), in: archive, limit: 8 << 20)
        {
          return image
        }
      }
    }
    throw ImportFailure("模型超出交互预览预算，请用主应用打开")
  }
}

// Bambu Studio stores filament assignments separately from standard 3MF materials.
struct FilamentColors {
  struct ObjectColors {
    var base: SIMD4<Float>?
    var parts: [UInt32: SIMD4<Float>] = [:]
  }
  var objects: [UInt32: ObjectColors] = [:]

  init(_ url: URL, check: () throws -> Void) throws {
    guard let archive = unzOpen64(url.path) else { return }
    defer { unzClose(archive) }
    try check()
    guard let project = PackagePreview.read("Metadata/project_settings.config", in: archive, limit: 8 << 20),
      let json = try? JSONSerialization.jsonObject(with: project) as? [String: Any],
      let strings = json["filament_colour"] as? [String], !strings.isEmpty
    else { return }
    try check()
    guard let config = PackagePreview.read("Metadata/model_settings.config", in: archive, limit: 8 << 20),
      let document = try? XMLDocument(data: config, options: [.nodeLoadExternalEntitiesNever])
    else { return }
    try check()
    let palette = try strings.map { value -> SIMD4<Float>? in
      try check()
      let hex = value.dropFirst()
      guard value.first == "#", [6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit),
        let rgb = UInt32(hex.prefix(6), radix: 16) else { return nil }
      return SIMD4(Float(rgb >> 16), Float(rgb >> 8 & 255), Float(rgb & 255), 255) / 255
    }
    func assignedColor(_ element: XMLElement, fallback: SIMD4<Float>?) -> SIMD4<Float>? {
      for field in element.elements(forName: "metadata")
      where field.attribute(forName: "key")?.stringValue == "extruder" {
        guard let text = field.attribute(forName: "value")?.stringValue,
          let slot = Int(text), slot > 0, slot <= palette.count else { return fallback }
        return palette[slot - 1] ?? fallback
      }
      return fallback
    }
    for object in document.rootElement()?.elements(forName: "object") ?? [] {
      try check()
      guard let id = UInt32(object.attribute(forName: "id")?.stringValue ?? "") else { continue }
      var colors = ObjectColors(base: assignedColor(object, fallback: palette[0]))
      for part in object.elements(forName: "part") {
        try check()
        if let partID = UInt32(part.attribute(forName: "id")?.stringValue ?? "") {
          colors.parts[partID] = assignedColor(part, fallback: nil)
        }
      }
      objects[id] = colors
    }
  }
}
