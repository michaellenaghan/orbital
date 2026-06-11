import Foundation

/// Ensures `dstDir` exists, then seeds it: each item in `seeds` is merge-copied
/// from `srcDir` into `dstDir` — shipped files overwrite previously seeded
/// copies, while files written alongside them (by a server, say) are left
/// untouched. Seeding only adds or replaces — it never removes.
package func seed(srcDir: URL, dstDir: URL, seeds: [String]) throws {
    try FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)
    for item in seeds {
        try mergeCopy(from: srcDir.appendingPathComponent(item), to: dstDir.appendingPathComponent(item))
    }
}

private func mergeCopy(from src: URL, to dst: URL) throws {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: src.path, isDirectory: &isDir) else { return }
    if isDir.boolValue {
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        for entry in try fm.contentsOfDirectory(atPath: src.path) {
            try mergeCopy(from: src.appendingPathComponent(entry), to: dst.appendingPathComponent(entry))
        }
    } else {
        if fm.fileExists(atPath: dst.path) {
            try fm.removeItem(at: dst)
        }
        try fm.copyItem(at: src, to: dst)
    }
}
