import Foundation

enum InboxFilter: Hashable {
  case all, unread, attention, saved, dismissed
  case device(id: String, name: String)
  case source(String)

  var title: String {
    switch self {
    case .all: "All"
    case .unread: "Unread"
    case .attention: "Attention"
    case .saved: "Saved"
    case .dismissed: "Dismissed"
    case .device(_, let name): name
    case .source(let name): name
    }
  }

  var category: String? {
    switch self {
    case .device: "Device"
    case .source: "Source"
    default: nil
    }
  }

  func includes(_ item: SharedItem) -> Bool {
    switch self {
    case .all, .dismissed: true
    case .unread: !item.read
    case .attention: item.attention && !item.read
    case .saved: item.pinned
    case .source(let name): item.source == name
    case .device(let id, _): item.deviceID == id
    }
  }

  func rows(in items: [SharedItem], dismissed: Set<String>, query: String = "") -> [SharedItem] {
    items.filter { row in
      guard dismissed.contains(row.id) == (self == .dismissed), includes(row) else { return false }
      guard !query.isEmpty else { return true }
      let fields = [
        row.title, row.subtitle, row.message, row.source, row.thread, row.deviceName, row.url,
      ]
      return fields.contains { $0?.localizedCaseInsensitiveContains(query) == true }
    }
  }
}

// Count from the entire active queue, even while a filter is selected.
// Devices can share a display name. Their stable identity is the server ID.
struct FilterChoices {
  struct Choice: Identifiable {
    let id: InboxFilter
    var count: Int
  }
  let all: Choice
  let devices: [Choice]
  let sources: [Choice]

  init(active: [SharedItem]) {
    all = Choice(id: .all, count: active.count)
    var devicesByID = [String: Choice]()
    var sourcesByName = [String: Choice]()
    for item in active {
      if let id = item.deviceID {
        let filter = InboxFilter.device(id: id, name: item.deviceName ?? id)
        devicesByID[id, default: Choice(id: filter, count: 0)].count += 1
      }
      if !item.source.isEmpty {
        sourcesByName[item.source, default: Choice(id: .source(item.source), count: 0)].count += 1
      }
    }
    func sorted(_ choices: [String: Choice]) -> [Choice] {
      choices.keys.sorted { a, b in
        let order = choices[a]!.id.title.localizedStandardCompare(choices[b]!.id.title)
        return order == .orderedSame ? a < b : order == .orderedAscending
      }.compactMap { choices[$0] }
    }
    devices = sorted(devicesByID)
    sources = sorted(sourcesByName)
  }
}
