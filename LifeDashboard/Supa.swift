import Foundation

/// Deliberately zero-dependency: plain URLSession against PostgREST.
/// No SPM resolution, nothing to break in Xcode on day one.
/// Swap in supabase-swift later if you want true WebSocket realtime —
/// see the note in Store.refreshLoop().
enum Supa {
    static let url = URL(string: "https://vafufoksbubesiygmyri.supabase.co")!
    static let key = "sb_publishable_AEEkro90LGjxR2FEyYkd5A_fas6enBj"

    enum Failure: LocalizedError {
        case http(Int, String)
        var errorDescription: String? {
            switch self {
            case let .http(code, body): return "Supabase \(code): \(body)"
            }
        }
    }

    private static func request(_ path: String, method: String = "GET", body: Data? = nil,
                                prefer: String? = nil) -> URLRequest {
        var r = URLRequest(url: url.appendingPathComponent("rest/v1").appendingPathComponent(path))
        r.httpMethod = method
        r.setValue(key, forHTTPHeaderField: "apikey")
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let prefer { r.setValue(prefer, forHTTPHeaderField: "Prefer") }
        r.httpBody = body
        return r
    }

    private static func urlFor(_ path: String, query: String?) -> URL {
        var s = url.appendingPathComponent("rest/v1").appendingPathComponent(path).absoluteString
        if let query, !query.isEmpty { s += "?" + query }
        return URL(string: s)!
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let d = iso.date(from: s) { return d }
            if let d = isoPlain.date(from: s) { return d }
            throw DecodingError.dataCorruptedError(in: try dec.singleValueContainer(),
                                                   debugDescription: "Bad date: \(s)")
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(iso.string(from: date))
        }
        return e
    }()

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    // MARK: - Verbs

    static func select<T: Decodable>(_ table: String, query: String = "select=*") async throws -> [T] {
        var r = request(table)
        r.url = urlFor(table, query: query)
        let (data, resp) = try await URLSession.shared.data(for: r)
        try check(resp, data)
        return try decoder.decode([T].self, from: data)
    }

    static func insert<T: Encodable & Decodable>(_ table: String, _ row: T) async throws -> [T] {
        var r = request(table, method: "POST", body: try encoder.encode(row),
                        prefer: "return=representation")
        r.url = urlFor(table, query: nil)
        let (data, resp) = try await URLSession.shared.data(for: r)
        try check(resp, data)
        return try decoder.decode([T].self, from: data)
    }

    static func update<T: Encodable & Decodable>(_ table: String, id: UUID, _ row: T) async throws -> [T] {
        var r = request(table, method: "PATCH", body: try encoder.encode(row),
                        prefer: "return=representation")
        r.url = urlFor(table, query: "id=eq.\(id.uuidString.lowercased())")
        let (data, resp) = try await URLSession.shared.data(for: r)
        try check(resp, data)
        return try decoder.decode([T].self, from: data)
    }

    static func delete(_ table: String, id: UUID) async throws {
        var r = request(table, method: "DELETE")
        r.url = urlFor(table, query: "id=eq.\(id.uuidString.lowercased())")
        let (data, resp) = try await URLSession.shared.data(for: r)
        try check(resp, data)
    }

    private static func check(_ resp: URLResponse, _ data: Data) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            throw Failure.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }
}
