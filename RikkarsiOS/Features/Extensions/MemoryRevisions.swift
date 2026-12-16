import UIKit

@MainActor
final class MemoryRevisionsPage: MaterialPage {
  let documentID: String
  init(id: String) {
    documentID = id
    super.init(nibName: nil, bundle: nil)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    title = "修订历史"
    clear()
    do {
      let versions = try AppDatabase.shared.memoryRevisions(documentID)
      for (i, version) in versions.enumerated() {
        let date = Date(timeIntervalSince1970: version.updatedAt).formatted(
          date: .abbreviated, time: .standard)
        let status = version.isDeleted ? " · 已删除" : ""
        let title = "版本 \(version.revision)" + (i == 0 ? " · 当前" : "") + status
        add(
          UI.tile("clock.arrow.circlepath", title, "\(version.title)\n\(date)") { [weak self] in
            guard let self else { return }
            let page = TextPage(title: title, text: version.payloadJSON)
            if i > 0 {
              page.navigationItem.leftItemsSupplementBackButton = true
              page.navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: "恢复",
                primaryAction: UIAction { [weak page] _ in
                  page?.confirm("将此版本恢复为最新版本？", detail: "当前版本仍保留在修订历史中。", button: "恢复") {
                    do {
                      var restored = version
                      restored.updatedAt = Date().timeIntervalSince1970
                      restored.isDeleted = false
                      try AppDatabase.shared.save(
                        restored, expectedRevision: versions.first?.revision)
                      page?.navigationController?.popViewController(animated: true)
                    } catch { page?.notice("恢复失败", error.localizedDescription) }
                  }
                })
            }
            self.push(page)
          })
      }
    } catch { notice("读取修订历史失败", error.localizedDescription) }
  }
}
