import SwiftUI
import UIKit

struct ComposeTabButton: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.action = action
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.detach()
    }

    final class Controller: UIViewController {
        var action: (() -> Void)?
        private let button = UIButton()
        private weak var slot: UIView?
        private var originalAlpha: CGFloat = 1
        private var buttonConstraints: [NSLayoutConstraint] = []
        private var lookup: Task<Void, Never>?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false

            var configuration = UIButton.Configuration.glass()
            configuration.image = UIImage(systemName: "square.and.pencil")
            configuration.cornerStyle = .capsule
            button.configuration = configuration
            button.accessibilityLabel = "New Task"
            button.translatesAutoresizingMaskIntoConstraints = false
            button.addAction(UIAction { [weak self] _ in self?.action?() }, for: .touchUpInside)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            resolveSlot()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            resolveSlot()
        }

        private func resolveSlot() {
            guard view.window != nil, lookup == nil, !attach() else { return }
            // The tab bar can finish laying out its trailing item after this view appears.
            lookup = Task { [weak self] in
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled, let self, self.view.window != nil else { break }
                    if self.attach() { break }
                }
                self?.lookup = nil
            }
        }

        private func attach() -> Bool {
            guard let container = view.window?.rootViewController?.view,
                  let tabBar = findSubview(in: container, matching: { $0 is UITabBar }),
                  let auxiliary = findSubview(in: tabBar, matching: {
                      String(describing: type(of: $0)).contains("TabBarAuxiliaryView")
                  }),
                  !auxiliary.bounds.isEmpty else { return false }
            if slot === auxiliary, button.superview === container { return true }

            restoreSlot()
            slot = auxiliary
            originalAlpha = auxiliary.alpha
            container.addSubview(button)
            buttonConstraints = [
                button.topAnchor.constraint(equalTo: auxiliary.topAnchor),
                button.leadingAnchor.constraint(equalTo: auxiliary.leadingAnchor),
                button.bottomAnchor.constraint(equalTo: auxiliary.bottomAnchor),
                button.trailingAnchor.constraint(equalTo: auxiliary.trailingAnchor)
            ]
            NSLayoutConstraint.activate(buttonConstraints)
            container.layoutIfNeeded()
            auxiliary.alpha = 0
            return true
        }

        private func findSubview(in root: UIView, matching predicate: (UIView) -> Bool) -> UIView? {
            if predicate(root) { return root }
            for child in root.subviews where !child.isHidden {
                if let match = findSubview(in: child, matching: predicate) { return match }
            }
            return nil
        }

        private func restoreSlot() {
            NSLayoutConstraint.deactivate(buttonConstraints)
            buttonConstraints = []
            button.removeFromSuperview()
            slot?.alpha = originalAlpha
            slot = nil
        }

        func detach() {
            lookup?.cancel()
            lookup = nil
            restoreSlot()
        }
    }
}
