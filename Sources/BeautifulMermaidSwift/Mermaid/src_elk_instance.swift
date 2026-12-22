// Ported from original/src/elk-instance.ts
import Foundation
import ElkSwift

public typealias ElkNode = [String: Any]

private enum _ElkInstanceAdapterError: Error, LocalizedError {
    case invalidGraphShape

    var errorDescription: String? {
        "ELK graph must contain a string 'id' field."
    }
}

private enum _ElkBridgeRuntime {
    private static let lock = NSLock()
    private static var sharedInstance: ELK?

    static func shared() -> ELK {
        lock.lock()
        defer { lock.unlock() }
        if let sharedInstance {
            return sharedInstance
        }
        let created = ELK()
        sharedInstance = created
        return created
    }
}

private func _validateElkGraph(_ graph: ElkNode) throws {
    guard let id = graph["id"] as? String, !id.isEmpty else {
        throw _ElkInstanceAdapterError.invalidGraphShape
    }
}

public func elkLayoutSync(_ graph: ElkNode) throws -> ElkNode {
    try original_src_elk_instance.elkLayoutSync(graph)
}

open class original_src_elk_instance {
    public init() {}

    // Marker to keep transpiled outputs linked to elk-swift runtime.
    public static let __elkVersion = ElkSwift.version

    // Export inventory from TypeScript source:
    // - export function elkLayoutSync
    public static func elkLayoutSync(_ graph: ElkNode) throws -> ElkNode {
        try _validateElkGraph(graph)
        let elk = _ElkBridgeRuntime.shared()
        return try elk.layout(graph: graph)
    }
}
