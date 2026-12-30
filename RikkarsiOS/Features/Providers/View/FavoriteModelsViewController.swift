import UIKit
import SnapKit

@MainActor
final class FavoriteModelsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private struct Item {
        let provider: ProviderRecord
        let model: String
    }
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var items: [Item] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "收藏模型"
        view.backgroundColor = Ink.surfaceContainer
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "FavoriteModel")
        view.addSubview(tableView)
        tableView.snp.makeConstraints { $0.edges.equalTo(view.safeAreaLayoutGuide) }
        reload()
    }

    private func reload() {
        let providers = (try? AppDatabase.shared.providers()) ?? []
        items = providers.flatMap { provider in
            (UserDefaults.standard.stringArray(forKey: "favoriteModels.\(provider.id)") ?? []).map { Item(provider: provider, model: $0) }
        }.sorted {
            let order = $0.provider.name.localizedCaseInsensitiveCompare($1.provider.name)
            return order == .orderedSame ? $0.model.localizedCaseInsensitiveCompare($1.model) == .orderedAscending : order == .orderedAscending
        }
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "FavoriteModel", for: indexPath)
        let item = items[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = item.model
        content.secondaryText = "\(item.provider.name) · 点按设为当前模型"
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        do {
            var updated = item.provider
            updated.model = item.model
            try ChatPreferences.select(updated)
            let alert = UIAlertController(title: "已切换模型", message: "\(item.provider.name) 当前模型已设为 \(item.model)。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default))
            present(alert, animated: true)
        } catch { showError(error.localizedDescription) }
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let item = items[indexPath.row]
        let remove = UIContextualAction(style: .destructive, title: "取消收藏") { [weak self] _, _, complete in
            let key = "favoriteModels.\(item.provider.id)"
            let remaining = (UserDefaults.standard.stringArray(forKey: key) ?? []).filter { $0 != item.model }
            UserDefaults.standard.set(remaining, forKey: key)
            self?.reload()
            complete(true)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }

    private func showError(_ text: String) {
        let alert = UIAlertController(title: "模型操作失败", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
