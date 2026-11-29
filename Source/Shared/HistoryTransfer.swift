import Foundation

/// A versioned, device-independent history document. Active timers never migrate.
struct HistoryTransfer: Codable {
    var formatVersion = 1
    var exportedAt = Date()
    var sessions: [FocusSession]

    static func decode(_ data: Data) throws -> HistoryTransfer {
        let decoder = JSONDecoder()
        let result: HistoryTransfer
        if let transfer = try? decoder.decode(HistoryTransfer.self, from: data) {
            guard transfer.formatVersion == 1 else { throw TransferError.unsupportedVersion }
            result = transfer
        } else {
            // Accept the Mac app's original local archive for migration.
            let archive = try decoder.decode(FocusArchive.self, from: data)
            result = HistoryTransfer(sessions: archive.sessions.filter {
                $0.id != archive.active && $0.finished != nil
            })
        }
        guard result.sessions.count <= 100_000 else { throw TransferError.invalidData }
        var seen = Set<UUID>()
        for session in result.sessions {
            guard seen.insert(session.id).inserted,
                  session.finished != nil,
                  session.started.timeIntervalSince1970.isFinite,
                  session.modifiedAt?.timeIntervalSince1970.isFinite != false,
                  session.finished!.timeIntervalSince1970.isFinite,
                  session.title.utf8.count <= 100_000,
                  (session.notes ?? "").utf8.count <= 1_000_000,
                  session.spans.count <= 100_000 else { throw TransferError.invalidData }
            var previousEnd = Date.distantPast
            for span in session.spans {
                guard span.start.timeIntervalSince1970.isFinite,
                      span.end.timeIntervalSince1970.isFinite,
                      span.end >= span.start,
                      span.start >= previousEnd else { throw TransferError.invalidData }
                previousEnd = span.end
            }
        }
        return result
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Stable IDs make repeated imports idempotent. On conflicting edits, the
    /// most recent revision wins. The local active timer is never replaced.
    func merged(into archive: FocusArchive) -> FocusArchive {
        var merged = archive
        for incoming in sessions {
            guard incoming.id != archive.active else { continue }
            if let index = merged.sessions.firstIndex(where: { $0.id == incoming.id }) {
                let local = merged.sessions[index]
                let localRevision = local.modifiedAt ?? local.finished ?? local.started
                let remoteRevision = incoming.modifiedAt ?? incoming.finished ?? incoming.started
                if remoteRevision > localRevision {
                    merged.sessions[index] = incoming
                }
            } else {
                merged.sessions.append(incoming)
            }
        }
        merged.sessions.sort { $0.started < $1.started }
        return merged
    }
}

enum TransferError: LocalizedError {
    case unsupportedVersion, invalidData
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: return "This history file is from an unsupported app version."
        case .invalidData: return "The history file contains invalid or duplicate session data."
        }
    }
}

func focusedSeconds(_ session: FocusSession, within interval: DateInterval) -> Double {
    session.spans.reduce(0) { total, span in
        total + max(0, min(span.end, interval.end).timeIntervalSince(max(span.start, interval.start)))
    }
}
