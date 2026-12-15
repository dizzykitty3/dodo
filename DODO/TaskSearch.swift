import Foundation
import SwiftData

struct TaskSearchResult: Identifiable {
    enum Detail: Equatable {
        case subtask(String)
        case note(String)
        case list(String)
        case tag(String)
        case link(String)
    }

    let record: TaskRecord
    let details: [Detail]
    var id: TaskRecord.ID { record.id }

    init?(_ record: TaskRecord, query: String) {
        self.record = record
        guard !query.isEmpty else {
            details = []
            return
        }

        let children = record.subtasks.compactMap { child in
            Self.excerpt(child.title, matching: query).map(Detail.subtask)
        }
        if !children.isEmpty || record.title.localizedStandardContains(query) {
            details = children
        } else if let notes = record.notes, let text = Self.excerpt(notes, matching: query) {
            details = [.note(text)]
        } else if let name = record.list?.name, name.localizedStandardContains(query) {
            details = [.list(name)]
        } else if let tag = record.tagName, tag.localizedStandardContains(query) {
            details = [.tag(tag)]
        } else if let url = record.link?.absoluteString,
                  let text = Self.excerpt(url, matching: query)
                    ?? url.removingPercentEncoding.flatMap({ Self.excerpt($0, matching: query) }) {
            details = [.link(text)]
        } else {
            return nil
        }
    }

    private static func excerpt(_ text: String, matching query: String) -> String? {
        guard let range = text.localizedStandardRange(of: query) else { return nil }
        let short = text.prefix(81).count <= 80
        let start = short ? text.startIndex : (text.index(range.lowerBound, offsetBy: -18, limitedBy: text.startIndex) ?? text.startIndex)
        let end = short ? text.endIndex : (text.index(range.upperBound, offsetBy: 48, limitedBy: text.endIndex) ?? text.endIndex)
        let snippet = text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (start == text.startIndex ? "" : "…") + snippet + (end == text.endIndex ? "" : "…")
    }
}
