import AppKit
import Observation

/// A Claude Code permission request waiting for "אשר" / "דחה" in the island.
struct PendingApproval: Identifiable {
    let id = UUID()
    let sessionID: String
    let project: String
    let tool: String        // e.g. "Bash"
    let summary: String     // e.g. the command, or the file name
}

/// Approve from the island.
///
/// How it works: scripts/approve.sh is a PermissionRequest hook. It POSTs the request to
/// /approve and waits. We show it in the island and answer the waiting request with
/// "allow", "deny", or "" (= no decision: Claude Code shows its normal prompt).
/// An approval covers ONLY this one request: approve.sh never sends "always allow" rules.
@Observable
final class ApprovalCenter {
    private(set) var pending: PendingApproval?

    @ObservationIgnored private var respond: ((String) -> Void)?
    @ObservationIgnored private var timeout: DispatchWorkItem?

    /// Called by the server for each request. `respond` sends the answer back to approve.sh.
    func request(json: [String: Any], project: String, respond: @escaping (String) -> Void) {
        // One at a time: if something is already waiting, let the new one use the normal prompt.
        guard pending == nil else { respond(""); return }

        let tool = json["tool_name"] as? String ?? "?"
        let input = json["tool_input"] as? [String: Any] ?? [:]
        pending = PendingApproval(sessionID: json["session_id"] as? String ?? "",
                                  project: project, tool: tool,
                                  summary: Self.summary(tool: tool, input: input))
        self.respond = respond
        NSSound(named: "Ping")?.play()

        // No click in time → no decision, so Claude Code's own prompt takes over.
        let work = DispatchWorkItem { [weak self] in self?.finish("") }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.approvalTimeoutSeconds, execute: work)
    }

    func approve() { finish("allow") }
    func deny() { finish("deny") }

    /// The session moved on (e.g. you answered in Claude itself): drop the stale request.
    func sessionMovedOn(_ sessionID: String) {
        if pending?.sessionID == sessionID { finish("") }
    }

    private func finish(_ answer: String) {
        timeout?.cancel()
        respond?(answer)
        respond = nil
        pending = nil
    }

    /// For snapshots only.
    func setDemo(_ demo: PendingApproval) { pending = demo }

    /// Short human summary of what Claude wants to do.
    static func summary(tool: String, input: [String: Any]) -> String {
        func short(_ s: String, _ n: Int = 90) -> String {
            let one = s.replacingOccurrences(of: "\n", with: " ")
            return one.count > n ? String(one.prefix(n)) + "…" : one
        }
        if let command = input["command"] as? String { return short(command) }
        if let path = input["file_path"] as? String ?? input["notebook_path"] as? String {
            return (path as NSString).lastPathComponent
        }
        if let url = input["url"] as? String { return URL(string: url)?.host ?? short(url) }
        if let pattern = input["pattern"] as? String { return short(pattern) }
        return tool
    }
}
