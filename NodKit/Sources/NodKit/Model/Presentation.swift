import Foundation

public struct PresentationSource: Decodable, Equatable, Sendable {
    public var label: String
    public var url: String
}

public struct StatusTag: Decodable, Equatable, Sendable {
    public var label: String
    public var tone: String
}

public struct Fact: Decodable, Equatable, Sendable {
    public var label: String
    public var value: String
    public var strong: Bool?
    public var copy: Bool?
}

public struct Draft: Decodable, Equatable, Sendable {
    public var title: String
    public var caption: String?
    @LenientArray public var sources: [PresentationSource]
    public var status: String
    public var via: String?
    public var from: String?
    @LenientArray public var to: [String]
    @LenientArray public var cc: [String]
    public var subject: String?
    public var body: String
    @LenientArray public var attachments: [String]
    public var when: String?
    public var open: String?
}

public struct Facts: Decodable, Equatable, Sendable {
    public struct Stat: Decodable, Equatable, Sendable {
        public var label: String
        public var value: String
        public var sub: String?
    }

    public struct Action: Decodable, Equatable, Sendable {
        public var label: String?
        public var url: String
    }

    public var title: String
    public var caption: String?
    @LenientArray public var sources: [PresentationSource]
    public var status: StatusTag?
    public var reference: Fact?
    @LenientArray public var stats: [Stat]
    @LenientArray public var items: [Fact]
    public var action: Action?
    public var note: String?
}

public struct Items: Decodable, Equatable, Sendable {
    public struct Pick: Decodable, Equatable, Sendable {
        public var question: String
        public var multiple: Bool?
    }

    public struct Item: Decodable, Equatable, Sendable {
        public var title: String
        public var sub: String?
        public var badge: String?
        @LenientArray public var tags: [String]
        public var status: StatusTag?
        public var value: String?
        public var valueSub: String?
        public var warning: String?
        public var detail: String?
        public var url: String?
        @LenientArray public var facts: [Fact]
    }

    public var title: String
    public var caption: String?
    @LenientArray public var sources: [PresentationSource]
    public var label: String?
    public var layout: String?
    public var ranked: Bool?
    public var pick: Pick?
    @LenientArray public var items: [Item]
    public var note: String?
}

public struct ScheduleList: Decodable, Equatable, Sendable {
    public struct Entry: Decodable, Equatable, Sendable {
        public var day: String?
        public var start: String
        public var end: String?
        public var title: String
        public var detail: String?
        public var quiet: Bool?
        public var clash: Bool?
    }

    public var title: String
    public var caption: String?
    @LenientArray public var sources: [PresentationSource]
    @LenientArray public var items: [Entry]
    public var note: String?
}

public struct ScheduleRunCard: Decodable, Equatable, Sendable {
    public struct Skipped: Decodable, Equatable, Sendable {
        public var at: String
        public var reason: String
    }

    public var title: String
    public var caption: String?
    @LenientArray public var sources: [PresentationSource]
    public var scheduleId: String
    public var revision: Int
    public var outcome: String
    public var dueAt: String
    public var startedAt: String
    @LenientArray public var skipped: [Skipped]
    public var reason: String?
    public var code: String?
    public var link: String?
    public var nextRunAt: String?
    public var timeZone: String
}

public struct ImageCard: Decodable, Equatable, Sendable {
    public var title: String
    public var caption: String?
    @LenientArray public var sources: [PresentationSource]
    public var artifactId: String
    public var alt: String
}

public enum Presentation: Decodable, Equatable, Sendable {
    case draft(Draft)
    case facts(Facts)
    case items(Items)
    case schedule(ScheduleList)
    case scheduleRun(ScheduleRunCard)
    case image(ImageCard)
    case unsupported(type: String, title: String?)
    case unknown(type: String)

    private enum Keys: String, CodingKey { case type, title }

    private static let unsupportedTypes: Set<String> = [
        "apps", "booking", "bug-report", "chart", "compare", "diagram", "flights", "map", "seats",
    ]

    public init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: Keys.self)
        let type = (try? keys.decode(String.self, forKey: .type)) ?? ""
        do {
            switch type {
            case "draft": self = .draft(try Draft(from: decoder))
            case "facts": self = .facts(try Facts(from: decoder))
            case "items": self = .items(try Items(from: decoder))
            case "schedule": self = .schedule(try ScheduleList(from: decoder))
            case "schedule-run": self = .scheduleRun(try ScheduleRunCard(from: decoder))
            case "image": self = .image(try ImageCard(from: decoder))
            case _ where Self.unsupportedTypes.contains(type):
                self = .unsupported(type: type, title: try keys.decodeIfPresent(String.self, forKey: .title))
            default: self = .unknown(type: type)
            }
        } catch {
            // a known type whose shape drifted must not take the message down
            self = .unknown(type: type)
        }
    }
}
