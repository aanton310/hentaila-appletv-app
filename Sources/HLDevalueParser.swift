import Foundation

enum HLDevalueError: LocalizedError {
    case invalidEnvelope
    case missingPayloadNode

    var errorDescription: String? {
        switch self {
        case .invalidEnvelope:
            return "Respuesta inesperada del servidor de HentaiLA."
        case .missingPayloadNode:
            return "No se encontraron datos válidos en la respuesta."
        }
    }
}

/// Decodes SvelteKit's indexed `devalue` `__data.json` graph format into standard Swift values.
enum HLDevalueParser {
    static func decodeLastDataNode(from data: Data) throws -> [String: Any] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = root["nodes"] as? [Any] else {
            throw HLDevalueError.invalidEnvelope
        }

        var targetPool: [Any]?
        for node in nodes.reversed() {
            if let dict = node as? [String: Any],
               let type = dict["type"] as? String, type == "data",
               let pool = dict["data"] as? [Any], !pool.isEmpty {
                targetPool = pool
                break
            }
        }

        guard let pool = targetPool else {
            throw HLDevalueError.missingPayloadNode
        }

        let resolved = resolveValue(pool[0], in: pool, depth: 0)
        guard let rootDict = resolved as? [String: Any] else {
            throw HLDevalueError.missingPayloadNode
        }
        return rootDict
    }

    /// Decodes the auth layout node (`nodes[1]`) to extract the logged-in `user` dictionary if present.
    static func decodeAuthNode(from data: Data) -> [String: Any]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nodes = root["nodes"] as? [Any] else {
            return nil
        }

        for node in nodes {
            if let dict = node as? [String: Any],
               let type = dict["type"] as? String, type == "data",
               let pool = dict["data"] as? [Any], !pool.isEmpty,
               let resolved = resolveValue(pool[0], in: pool, depth: 0) as? [String: Any],
               resolved.keys.contains("user") {
                return resolved
            }
        }
        return nil
    }

    private static func resolveValue(_ value: Any, in pool: [Any], depth: Int) -> Any {
        if depth > 14 { return NSNull() }

        if let dict = value as? [String: Any] {
            var mapped: [String: Any] = [:]
            mapped.reserveCapacity(dict.count)
            for (key, rawRef) in dict {
                if let idx = intIndex(rawRef) {
                    if idx >= 0 && idx < pool.count {
                        mapped[key] = resolveValue(pool[idx], in: pool, depth: depth + 1)
                    } else {
                        mapped[key] = NSNull()
                    }
                } else {
                    mapped[key] = resolveValue(rawRef, in: pool, depth: depth + 1)
                }
            }
            return mapped
        }

        if let arr = value as? [Any] {
            return arr.compactMap { rawRef -> Any? in
                if let idx = intIndex(rawRef) {
                    guard idx >= 0 && idx < pool.count else { return nil }
                    return resolveValue(pool[idx], in: pool, depth: depth + 1)
                }
                return resolveValue(rawRef, in: pool, depth: depth + 1)
            }
        }

        return value
    }

    private static func intIndex(_ raw: Any) -> Int? {
        if raw is Bool { return nil }
        if let num = raw as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
            return num.intValue
        }
        return raw as? Int
    }
}
