import UIKit
import SnapKit

extension UI {
  static func card(_ view: UIView, radius: CGFloat = 20, elevated: Bool = false) {
    view.backgroundColor = Ink.surfaceBright
    view.layer.cornerRadius = radius
    view.layer.cornerCurve = .continuous
    view.layer.shadowColor = UIColor(red: 0.10, green: 0.14, blue: 0.32, alpha: 1).cgColor
    view.layer.shadowOffset = CGSize(width: 0, height: elevated ? 5 : 2)
    view.layer.shadowOpacity = elevated ? 0.12 : 0.05
    view.layer.shadowRadius = elevated ? 16 : 6
  }

  static func symbolPlate(_ name: String, tint: UIColor, side: CGFloat = 36) -> UIImageView {
    let iconView = UIImageView(image: icon(name, side * 0.47))
    iconView.contentMode = .center
    iconView.tintColor = tint
    iconView.backgroundColor = tint.withAlphaComponent(0.11)
    iconView.layer.cornerRadius = side * 0.34
    iconView.layer.cornerCurve = .continuous
    iconView.snp.makeConstraints { $0.width.height.equalTo(side).priority(999) }
    return iconView
  }

  static func emptyState(_ symbol: String, _ title: String, _ detail: String? = nil) -> UIView {
    let headline = label(title, 17, .semibold, lines: 0)
    headline.textAlignment = .center
    let stack = stack([symbolPlate(symbol, tint: Ink.primary, side: 56), headline], spacing: 13)
    stack.alignment = .center
    if let detail {
      let caption = label(detail, 14, color: Ink.onSurfaceVariant, lines: 0)
      caption.textAlignment = .center
      stack.addArrangedSubview(caption)
    }
    let host = UIView()
    host.addSubview(stack)
    stack.snp.makeConstraints {
      $0.center.equalToSuperview()
      $0.width.lessThanOrEqualToSuperview().offset(-28)
    }
    return host
  }

  static func styleSegments(_ control: UISegmentedControl) {
    control.backgroundColor = Ink.surfaceContainerHigh
    control.selectedSegmentTintColor = Ink.surfaceBright
    control.setTitleTextAttributes([.foregroundColor: Ink.onSurfaceVariant], for: .normal)
    control.setTitleTextAttributes([.foregroundColor: Ink.primary,
      .font: UIFont.systemFont(ofSize: 14, weight: .semibold)], for: .selected)
    control.snp.makeConstraints { $0.height.equalTo(38).priority(999) }
  }
}
