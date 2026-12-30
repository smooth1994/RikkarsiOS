import SnapKit
import UIKit

extension UI {
  static func row(_ symbol: String, _ name: String, detail: String? = nil,
                  tint: UIColor, id: String? = nil, arrow: String = "chevron.right",
                  action: @escaping () -> Void) -> UIButton {
    let button = UIButton(type: .system)
    button.accessibilityIdentifier = id
    button.accessibilityLabel = name
    button.accessibilityValue = detail
    let title = label(name, 16, .medium)
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let text = stack([title], spacing: 4)
    if let detail {
      let caption = label(detail, 13, color: Ink.onSurfaceVariant, lines: 2)
      caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      text.addArrangedSubview(caption)
    }
    let chevron = UIImageView(image: icon(arrow, 13))
    chevron.tintColor = Ink.outline
    chevron.setContentHuggingPriority(.required, for: .horizontal)
    let contents = stack([symbolPlate(symbol, tint: tint, side: 34), text, chevron],
                         axis: .horizontal, spacing: 13)
    contents.isUserInteractionEnabled = false
    button.addSubview(contents)
    contents.snp.makeConstraints {
      $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 11, left: 15, bottom: 11, right: 17))
    }
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    button.addAction(UIAction { [weak button] _ in button?.backgroundColor = Ink.surfaceContainerHigh },
                     for: [.touchDown, .touchDragEnter])
    button.addAction(UIAction { [weak button] _ in button?.backgroundColor = .clear },
                     for: [.touchUpInside, .touchCancel, .touchUpOutside, .touchDragExit])
    return button
  }

  static func group(_ rows: [UIView]) -> UIView {
    let box = stack(spacing: 0)
    box.backgroundColor = Ink.surfaceBright
    box.layer.cornerRadius = 21
    box.layer.cornerCurve = .continuous
    box.clipsToBounds = true
    for row in rows {
      if !box.arrangedSubviews.isEmpty {
        let line = UIView()
        line.backgroundColor = Ink.outlineVariant.withAlphaComponent(0.56)
        let wrapper = UIView()
        wrapper.addSubview(line)
        line.snp.makeConstraints {
          $0.top.trailing.bottom.equalToSuperview()
          $0.leading.equalToSuperview().inset(62)
          $0.height.equalTo(1 / UIScreen.main.scale)
        }
        box.addArrangedSubview(wrapper)
      }
      box.addArrangedSubview(row)
    }
    return box
  }
}
