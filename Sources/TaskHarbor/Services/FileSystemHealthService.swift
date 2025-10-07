import Foundation

final class FileSystemHealthService {
    func diskAvailableRatio(at path: String) -> Double? {
        do {
            let attrs = try FileManager.default.attributesOfFileSystem(forPath: path)
            guard let free = attrs[.systemFreeSize] as? NSNumber,
                  let total = attrs[.systemSize] as? NSNumber else { return nil }
            let f = free.doubleValue
            let t = total.doubleValue
            return t > 0 ? f / t : nil
        } catch { return nil }
    }
}