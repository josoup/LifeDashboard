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

    // MARK: - Timestamps

    /// Postgres renders `timestamptz` with **microsecond** precision —
    /// `2026-08-21T07:56:00.063797+00:00`. `ISO8601DateFormatter`'s
    /// `.withFractionalSeconds` parses exactly three fractional digits, so it
    /// cannot read what the database actually sends. Clamping the fraction to
    /// three digits is what closes that gap.
    ///
    /// Both halves of this are pinned in LifeDashboardTests, including the
    /// Foundation limitation itself — if that ever stops being true, the test
    /// fails and the clamp can go.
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
