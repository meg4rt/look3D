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

  private static func thumbnail(in archive: unzFile) throws -> Data {
    func read(_ name: String, limit: Int) -> Data? {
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
    if let rel = read("_rels/.rels", limit: 1 << 20),
      let doc = try? XMLDocument(data: rel, options: [.nodeLoadExternalEntitiesNever])
    {
      for child in doc.rootElement()?.children ?? [] {
        guard let element = child as? XMLElement,
          element.attribute(forName: "Type")?.stringValue?.hasSuffix("/metadata/thumbnail") == true,
          let target = element.attribute(forName: "Target")?.stringValue
        else { continue }
        if let image = read(
          target.trimmingCharacters(in: CharacterSet(charactersIn: "/")), limit: 8 << 20)
        {
          return image
        }
      }
    }
    throw ImportFailure("模型超出交互预览预算，请用主应用打开")
  }
}
