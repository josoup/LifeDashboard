import Foundation
import Supabase

/// Thin facade over supabase-swift.
///
/// The four verbs exist so `Store` never has to know what's underneath — the
/// same seam that let the hand-rolled URLSession client be swapped out without
/// touching a view. `client` is exposed for the things a facade would only get
/// in the way of: auth, storage, realtime.
enum Supa {
    static let url = URL(string: "https://vafufoksbubesiygmyri.supabase.co")!
    static let key = "sb_publishable_AEEkro90LGjxR2FEyYkd5A_fas6enBj"

    static let client = SupabaseClient(
        supabaseURL: url,
        supabaseKey: key,
        options: SupabaseClientOptions(
            db: .init(encoder: encoder, decoder: decoder),
            auth: .init()
        )
    )

    // MARK: - Verbs

    static func select<T: Decodable>(_ table: String, columns: String = "*") async throws -> [T] {
        try await client.from(table).select(columns).execute().value
    }

    static func insert(_ table: String, _ row: some Encodable) async throws {
        try await client.from(table).insert(row).execute()
    }

    static func update(_ table: String, id: UUID, _ row: some Encodable) async throws {
        try await client.from(table)
            .update(row)
            .eq("id", value: id.uuidString.lowercased())
            .execute()
    }

    static func delete(_ table: String, id: UUID) async throws {
        try await client.from(table)
            .delete()
            .eq("id", value: id.uuidString.lowercased())
            .execute()
    }

    /// The pending review queue, best-first.
    ///
    /// This gets a name of its own rather than another parameter on `select`
    /// because the ordering *is* the design: confidence sorts the sweep and
    /// never gates it, so a low-confidence proposal is still seen, just seen
    /// last. That is worth stating once here rather than spelling out at every
    /// call site — and it keeps the SDK's query builder in this file, which is
    /// the whole point of the facade.
    static func pendingExtractions() async throws -> [Extraction] {
        try await client
            .from("extractions")
            .select()
            .eq("status", value: "pending")
            .order("confidence", ascending: false, nullsFirst: false)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    /// Calls a Postgres function, ignoring whatever it returns.
    ///
    /// `rpc` is how the app reaches work that has to be one transaction.
    /// Approving a proposal resolves names to ids, inserts into a destination
    /// table and marks the extraction reviewed; split across separate PostgREST
    /// calls a failure between them would leave the item pending after its row
    /// had already been written, and the next tap would commit it twice.
    static func rpc(_ fn: String, _ params: some Encodable) async throws {
        try await client.rpc(fn, params: params).execute()
    }

    /// The same call, decoding what the function returns.
    static func rpc<T: Decodable>(
        _ fn: String, _ params: some Encodable, returning: T.Type
    ) async throws -> T {
        try await client.rpc(fn, params: params).execute().value
    }

    // MARK: - Timestamps

    /// Postgres emits `timestamptz` in two shapes and the formatter options
    /// are mutually exclusive about them:
    ///
    ///   `...T07:56:00.063797+00:00`  fraction present, six digits
    ///   `...T07:56:00+00:00`         no fraction at all, when it is zero
    ///
    /// `.withFractionalSeconds` *requires* a fraction, so it returns nil for
    /// the second shape — that fallback is the load-bearing one, and a
    /// whole-second timestamp would otherwise fail to decode.
    ///
    /// The six-digit case turned out to need nothing: Foundation parses it and
    /// truncates to milliseconds. `clampFraction` stays as a cheap fallback for
    /// toolchains where that is not true, not because it is needed here. Both
    /// facts are pinned in LifeDashboardTests.
    static func date(from s: String) -> Date? {
        if let d = isoFractional.date(from: s) { return d }
        if let clamped = clampFraction(s), let d = isoFractional.date(from: clamped) { return d }
        return isoPlain.date(from: s)
    }

    /// `.063797+00:00` -> `.063+00:00`. Returns nil when there's nothing to do,
    /// so the caller can tell "already fine" from "trimmed".
    static func clampFraction(_ s: String) -> String? {
        guard let dot = s.firstIndex(of: ".") else { return nil }
        var end = s.index(after: dot)
        var digits = 0
        while end < s.endIndex, s[end].isNumber {
            end = s.index(after: end)
            digits += 1
        }
        guard digits > 3 else { return nil }
        let keep = s.index(dot, offsetBy: 4)   // the dot plus three digits
        return String(s[..<keep]) + String(s[end...])
    }

    // MARK: - Coding

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let s = try c.decode(String.self)
            guard let date = Supa.date(from: s) else {
                throw DecodingError.dataCorruptedError(
                    in: c, debugDescription: "Unparseable timestamp: \(s)")
            }
            return date
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(isoFractional.string(from: date))
        }
        return e
    }()

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
