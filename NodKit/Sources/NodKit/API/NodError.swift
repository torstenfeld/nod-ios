import Foundation

public enum NodError: Error, Equatable {
    case http(status: Int, reason: String)
    case unauthorized
    case hostRejected
    case conflict(code: String, reason: String)
    case unreachable(String)
    case decoding(String)
    case insecureURL(String)
}
