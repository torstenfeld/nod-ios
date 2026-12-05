import Foundation

public enum SafeLink {
    /// Server and model text is untrusted: resolve relative links against the server, allow only web, mail and phone.
    public static func resolve(_ url: URL, base: URL?) -> URL? {
        let absolute = url.scheme == nil ? base.flatMap { URL(string: url.absoluteString, relativeTo: $0)?.absoluteURL } : url
        guard let absolute, let scheme = absolute.scheme?.lowercased(),
              ["https", "http", "mailto", "tel"].contains(scheme) else { return nil }
        return absolute
    }

    public static func resolve(_ string: String, base: URL?) -> URL? {
        URL(string: string.trimmingCharacters(in: .whitespaces)).flatMap { resolve($0, base: base) }
    }
}
