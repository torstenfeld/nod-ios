import Foundation

@propertyWrapper
public struct LenientArray<T: Decodable & Sendable>: Decodable, Sendable {
    public var wrappedValue: [T]

    public init(wrappedValue: [T] = []) {
        self.wrappedValue = wrappedValue
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var items: [T] = []
        while !container.isAtEnd {
            if let item = try container.decode(Attempt<T>.self).value { items.append(item) }
        }
        wrappedValue = items
    }

    private struct Attempt<V: Decodable>: Decodable {
        let value: V?
        init(from decoder: Decoder) { value = try? V(from: decoder) }
    }
}

extension LenientArray: Equatable where T: Equatable {}

extension KeyedDecodingContainer {
    public func decode<T>(_ type: LenientArray<T>.Type, forKey key: Key) throws -> LenientArray<T> {
        ((try? decodeIfPresent(type, forKey: key)) ?? nil) ?? LenientArray()
    }
}
