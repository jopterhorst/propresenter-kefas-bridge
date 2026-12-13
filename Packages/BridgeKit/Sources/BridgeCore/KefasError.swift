import Foundation

public enum KefasError: Error, Sendable, Equatable, LocalizedError {
    case missingToken
    case http(status: Int, detail: String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .missingToken: "Kefas token not configured. Add your token in Settings."
        case .http(let status, let detail): "Kefas API error \(status): \(detail)"
        case .invalidResponse: "Kefas sent a response that is not HTTP."
        }
    }

    /// A short, readable reason for a failed response instead of a whole HTML page.
    ///
    /// Kefas sits behind Cloudflare; a blocked request gets a "Just a moment..." challenge page
    /// (and the `cf-mitigated: challenge` header) instead of the API's JSON.
    public static func describe(status: Int, cfMitigated: String?, body: String) -> String {
        let statusText = HTTPURLResponse.localizedString(forStatusCode: status)
        if cfMitigated?.lowercased() == "challenge"
            || body.range(of: "<title>Just a moment...</title>", options: .caseInsensitive) != nil {
            return "blocked by Cloudflare bot protection (challenge page)"
        }
        if let data = body.data(using: .utf8),
           let json = try? JSONValue.parse(data),
           let message = json["message"]?.stringValue {
            return message
        }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<") {
            return statusText
        }
        return trimmed.isEmpty ? statusText : String(trimmed.prefix(300))
    }
}
