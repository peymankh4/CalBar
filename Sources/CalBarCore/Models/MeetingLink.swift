import Foundation

public enum MeetingProvider: String, Codable, Sendable, CaseIterable {
    case googleMeet
    case zoom
    case teams
    case webex
    case faceTime
    case generic

    public var displayName: String {
        switch self {
        case .googleMeet: return "Google Meet"
        case .zoom: return "Zoom"
        case .teams: return "Microsoft Teams"
        case .webex: return "Webex"
        case .faceTime: return "FaceTime"
        case .generic: return "Meeting"
        }
    }

    public var shortLabel: String {
        switch self {
        case .googleMeet: return "Meet"
        case .zoom: return "Zoom"
        case .teams: return "Teams"
        case .webex: return "Webex"
        case .faceTime: return "FaceTime"
        case .generic: return "Join"
        }
    }

    public var symbolName: String {
        switch self {
        case .googleMeet: return "video.fill"
        case .zoom: return "video.fill"
        case .teams: return "person.2.fill"
        case .webex: return "video.fill"
        case .faceTime: return "video.fill"
        case .generic: return "link"
        }
    }
}

public struct MeetingLink: Equatable, Hashable, Sendable {
    public let url: URL
    public let provider: MeetingProvider

    public init(url: URL, provider: MeetingProvider) {
        self.url = url
        self.provider = provider
    }
}

public enum MeetingLinkDetector {
    private static let candidatePattern = #"(?:https|zoommtg)://[^\s<>"'\)\]]+"#
    private static let subdomainLabelPattern = #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#
    private static let meetCodePattern = #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}$"#
    private static let meetLookupPattern = #"^/lookup/[A-Za-z0-9_-]{3,64}$"#
    private static let zoomNumericPathPattern = #"^/(?:j|w|s)/[0-9]{9,11}$"#
    private static let zoomPersonalPathPattern = #"^/my/[A-Za-z0-9._-]{2,64}$"#
    private static let zoomConfNoPattern = #"^[0-9]{9,11}$"#
    private static let zoomPwdPattern = #"^[A-Za-z0-9._-]{1,128}$"#

    public static func detect(url: URL?, location: String?, notes: String?) -> MeetingLink? {
        if let url, let validated = validate(urlString: url.absoluteString) {
            return validated
        }

        let candidates: [String] = [location, notes]
            .compactMap { $0 }
            .filter { !$0.isEmpty }

        for text in candidates {
            if let found = detect(in: text) {
                return found
            }
        }
        return nil
    }

    public static func detect(in text: String) -> MeetingLink? {
        guard let regex = try? NSRegularExpression(pattern: candidatePattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let matches = regex.matches(in: text, options: [], range: fullRange)

        for match in matches {
            let raw = nsText.substring(with: match.range)
            let cleaned = cleanTrailingPunctuation(raw)
            if let validated = validate(urlString: cleaned) {
                return validated
            }
        }
        return nil
    }

    public static func validate(urlString: String) -> MeetingLink? {
        // Reject backslashes, control characters, or whitespace
        guard !urlString.contains("\\"),
              !urlString.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0) }) else {
            return nil
        }

        guard let components = URLComponents(string: urlString),
              let scheme = components.scheme?.lowercased(),
              let rawHost = components.host,
              !rawHost.isEmpty else {
            return nil
        }

        // Reject userinfo (e.g. https://meet.google.com@evil.com)
        guard components.user == nil, components.password == nil else {
            return nil
        }

        // Reject non-default ports
        if let port = components.port, port != 443 {
            return nil
        }

        let host = rawHost.lowercased()
        let path = components.path

        // Reject dot segments or encoded path traversal in raw path
        guard !hasAmbiguousPath(path, percentEncodedPath: components.percentEncodedPath) else {
            return nil
        }

        if scheme == "zoommtg" {
            return validateAndConvertZoomNativeURI(host: host, path: path, queryItems: components.queryItems)
        }

        // Strictly require HTTPS for all web meeting URLs
        guard scheme == "https" else {
            return nil
        }

        guard let finalURL = components.url else {
            return nil
        }

        // 1. Google Meet
        if host == "meet.google.com" {
            if matches(path, pattern: meetCodePattern, caseInsensitive: true)
                || matches(path, pattern: meetLookupPattern) {
                return MeetingLink(url: finalURL, provider: .googleMeet)
            }
            return nil
        }

        // 2. Zoom
        if isExactOrSubdomain(host: host, root: "zoom.us") {
            if matches(path, pattern: zoomNumericPathPattern)
                || matches(path, pattern: zoomPersonalPathPattern) {
                return MeetingLink(url: finalURL, provider: .zoom)
            }
            return nil
        }

        // 3. Microsoft Teams
        if host == "teams.microsoft.com" && path.hasPrefix("/l/meetup-join/") && path.count > "/l/meetup-join/".count {
            return MeetingLink(url: finalURL, provider: .teams)
        }
        if host == "teams.live.com" && path.hasPrefix("/meet/") && path.count > "/meet/".count {
            return MeetingLink(url: finalURL, provider: .teams)
        }

        // 4. Webex
        if isExactOrSubdomain(host: host, root: "webex.com") {
            let validPrefixes = ["/meet/", "/join/", "/m/"]
            if validPrefixes.contains(where: { path.hasPrefix($0) && path.count > $0.count }) {
                return MeetingLink(url: finalURL, provider: .webex)
            }
            return nil
        }

        // 5. FaceTime
        if host == "facetime.apple.com" && (path == "/join" || path.hasPrefix("/join/")) {
            return MeetingLink(url: finalURL, provider: .faceTime)
        }

        // 6. Generic known video conferencing providers
        let genericHosts: Set<String> = [
            "whereby.com",
            "app.gather.town",
            "meet.jit.si",
            "around.co",
            "tuple.app"
        ]
        if genericHosts.contains(host) && path.count > 1 {
            return MeetingLink(url: finalURL, provider: .generic)
        }
        if host == "cal.com" && path.hasPrefix("/video/") && path.count > "/video/".count {
            return MeetingLink(url: finalURL, provider: .generic)
        }

        return nil
    }

    private static func validateAndConvertZoomNativeURI(
        host: String,
        path: String,
        queryItems: [URLQueryItem]?
    ) -> MeetingLink? {
        guard isExactOrSubdomain(host: host, root: "zoom.us"),
              path.isEmpty || path == "/join" else {
            return nil
        }
        guard let confno = queryItems?.first(where: { $0.name.lowercased() == "confno" })?.value,
              matches(confno, pattern: zoomConfNoPattern) else {
            return nil
        }

        var safeComponents = URLComponents()
        safeComponents.scheme = "https"
        safeComponents.host = host
        safeComponents.path = "/j/\(confno)"

        if let pwd = queryItems?.first(where: { $0.name.lowercased() == "pwd" })?.value,
           matches(pwd, pattern: zoomPwdPattern) {
            safeComponents.queryItems = [URLQueryItem(name: "pwd", value: pwd)]
        }

        guard let safeURL = safeComponents.url else { return nil }
        return MeetingLink(url: safeURL, provider: .zoom)
    }

    private static func isExactOrSubdomain(host: String, root: String) -> Bool {
        if host == root {
            return true
        }
        let suffix = ".\(root)"
        guard host.hasSuffix(suffix) else { return false }
        let prefix = String(host.dropLast(suffix.count))
        let labels = prefix.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty else { return false }
        return labels.allSatisfy { matches(String($0), pattern: subdomainLabelPattern) }
    }

    private static func hasAmbiguousPath(_ path: String, percentEncodedPath: String) -> Bool {
        if path.contains("//") || percentEncodedPath.lowercased().contains("%2f") || percentEncodedPath.lowercased().contains("%5c") {
            return true
        }
        let segments = path.split(separator: "/")
        for segment in segments {
            if segment == "." || segment == ".." {
                return true
            }
        }
        return false
    }

    private static func matches(_ text: String, pattern: String, caseInsensitive: Bool = false) -> Bool {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return false
        }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    private static func cleanTrailingPunctuation(_ raw: String) -> String {
        var result = raw
        let trimChars: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", ">", "\"", "'"]
        while let last = result.last, trimChars.contains(last) {
            result.removeLast()
        }
        return result
    }
}
