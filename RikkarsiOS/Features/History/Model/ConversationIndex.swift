import Foundation

/// One snapshot for the drawer, start screen and library. The database excludes trash
/// before the presentation layer applies folder, draft and archive filters.
struct ConversationIndex {
  var threads: [ConversationRecord] = []
  var archived: Set<String> = []
  var folders: [String: String] = [:]
  var pinned: Set<String> = []
  var drafts: Set<String> = []
  var activity: [String: Double] = [:]
  var deleted: [String: Double] = [:]

  func timestamp(_ thread: ConversationRecord) -> Double {
    deleted[thread.id] ?? activity[thread.id] ?? thread.createdAt
  }

  func visible(archived showArchived: Bool = false, folder: String? = nil,
               draftsOnly: Bool = false, prioritizePins: Bool = true) -> [ConversationRecord] {
    threads.filter { item in
      archived.contains(item.id) == showArchived
        && (folder == nil || (folders[item.id] ?? "") == folder)
        && (!draftsOnly || drafts.contains(item.id))
    }.sorted { a, b in
      if prioritizePins, pinned.contains(a.id) != pinned.contains(b.id) { return pinned.contains(a.id) }
      if timestamp(a) != timestamp(b) { return timestamp(a) > timestamp(b) }
      return a.id < b.id
    }
  }
}

protocol ConversationSource {
  func conversationIndex(trash: Bool) throws -> ConversationIndex
}

extension AppDatabase: ConversationSource {
  func conversationIndex(trash: Bool = false) throws -> ConversationIndex {
    let threads = try conversations(inTrash: trash)
    let metadata = try conversationMetadata()
    var index = ConversationIndex(threads: threads)
    index.archived = Set(metadata.filter(\.isArchived).map(\.conversationID))
    for item in metadata { index.folders[item.conversationID] = item.folderName }
    if trash {
      index.deleted = try trashDates()
    } else {
      index.pinned = Set(ChatPreferences.strings("chat.pinned"))
      let store = DraftStore()
      index.drafts = Set(threads.compactMap { store.read(.conversation($0.id)).isEmpty ? nil : $0.id })
      if !threads.isEmpty { index.activity = try lastMessageDates() }
    }
    return index
  }
}

extension ConversationIndex {
  struct RecentSection {
    let title: String
    var rows: [ConversationRecord] = []
  }

  func recents(folder: String? = nil, draftsOnly: Bool = false, now: Date = Date(),
               calendar: Calendar = .current, include: (ConversationRecord) -> Bool = { _ in true }) -> [RecentSection] {
    let today = calendar.startOfDay(for: now)
    var groups = [RecentSection]()
    for item in visible(folder: folder, draftsOnly: draftsOnly) where include(item) {
      let date = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp(item)))
      let days = calendar.dateComponents([.day], from: date, to: today).day ?? 0
      let title: String
      if pinned.contains(item.id) { title = "置顶" }
      else if days <= 0 { title = "今天" }
      else if days == 1 { title = "昨天" }
      else if days < 7 { title = "最近 7 天" }
      else { title = "更早" }
      if groups.last?.title != title { groups.append(RecentSection(title: title)) }
      groups[groups.count - 1].rows.append(item)
    }
    return groups
  }
}
