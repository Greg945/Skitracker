import Metal

/// Prüft, ob Metal Puffer anlegen kann. MapLibre braucht Metal; in einem Simulator ohne
/// GPU-Beschleunigung (z. B. macOS in einer VM) bricht es sonst mit `bad_alloc` ab.
/// Auf jedem echten iPhone ist Metal vorhanden.
enum MetalSupport {
    static let isUsable: Bool = {
        guard let device = MTLCreateSystemDefaultDevice() else { return false }
        let bytes = [UInt8](repeating: 1, count: 8192)
        let shared = device.makeBuffer(bytes: bytes, length: bytes.count, options: .storageModeShared)
        let plain = device.makeBuffer(length: 8192, options: [])
        let priv = device.makeBuffer(length: 8192, options: .storageModePrivate)
        return shared != nil && plain != nil && priv != nil
    }()

    static var details: String {
        guard let device = MTLCreateSystemDefaultDevice() else { return "kein Metal-Gerät" }
        return "\(device.name), Puffer möglich: \(isUsable)"
    }
}
