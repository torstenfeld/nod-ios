import Foundation

public enum ApprovalResult: Equatable, Sendable {
    case sent, alreadyHandled, failed(String)
}

public struct ApprovalSender: Sendable {
    private let client: NodClient

    public init(client: NodClient) { self.client = client }

    public func answer(message: Message, approved: Bool, threadId: String) async -> ApprovalResult {
        guard let approval = message.approval, approval.state == .pending else { return .alreadyHandled }
        do {
            _ = try await client.answerApproval(
                messageId: message.id, approvalId: approval.id, approved: approved, threadId: threadId)
            return .sent
        } catch NodError.conflict(let code, let reason)
            // The error handler forwards only the text for approvals, not the `approval_unavailable` code.
            where code == "approval_unavailable"
                || reason.localizedCaseInsensitiveContains("no longer waiting for an answer") {
            return .alreadyHandled
        } catch {
            return .failed(Self.reason(error))
        }
    }

    static func reason(_ error: Error) -> String {
        switch error {
        case NodError.unreachable, is URLError: return "Server nicht erreichbar"
        case NodError.unauthorized: return "Token ungültig"
        case NodError.hostRejected: return "Server lehnt diesen Host ab"
        case NodError.http(_, let reason), NodError.conflict(_, let reason): return reason
        default: return "Senden fehlgeschlagen"
        }
    }
}
