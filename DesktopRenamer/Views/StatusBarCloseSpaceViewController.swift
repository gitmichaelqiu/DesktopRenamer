import AppKit

// Native confirmation popover for the status-bar Close Space command.
final class CloseSpaceViewController: NSViewController {
    private let spaceManager: SpaceManager
    private let space: DesktopSpace
    private let onCancel: () -> Void
    private let onCompletion: () -> Void
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private var closeButton: NSButton!
    private var cancelButton: NSButton!
    private var contentStack: NSStackView!
    private var isClosing = false

    init(
        spaceManager: SpaceManager,
        space: DesktopSpace,
        onCancel: @escaping () -> Void,
        onCompletion: @escaping () -> Void
    ) {
        self.spaceManager = spaceManager
        self.space = space
        self.onCancel = onCancel
        self.onCompletion = onCompletion
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let contentView = NSView()
        let question = NSTextField(wrappingLabelWithString: NSLocalizedString("Menu.CloseSpaceConfirmation", comment: ""))
        question.preferredMaxLayoutWidth = 200

        let detail = NSTextField(labelWithString: spaceManager.getSpaceName(space.id))
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail

        errorLabel.preferredMaxLayoutWidth = 200
        errorLabel.textColor = .systemRed
        errorLabel.isHidden = true

        cancelButton = NSButton(title: NSLocalizedString("Cancel", comment: ""), target: self, action: #selector(cancel))
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.keyEquivalentModifierMask = []
        closeButton = NSButton(title: NSLocalizedString("Close", comment: ""), target: self, action: #selector(closeSpace))
        closeButton.hasDestructiveAction = true
        closeButton.bezelColor = .systemRed
        closeButton.keyEquivalent = "\r"
        closeButton.keyEquivalentModifierMask = []

        let buttons = NSView()
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        buttons.addSubview(cancelButton)
        buttons.addSubview(closeButton)
        NSLayoutConstraint.activate([
            buttons.heightAnchor.constraint(equalToConstant: 28),
            cancelButton.leadingAnchor.constraint(equalTo: buttons.leadingAnchor),
            cancelButton.centerYAnchor.constraint(equalTo: buttons.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: buttons.trailingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: buttons.centerYAnchor),
            cancelButton.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -8),
        ])

        contentStack = NSStackView(views: [question, detail, errorLabel, buttons])
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 8
        contentStack.detachesHiddenViews = true
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            contentStack.widthAnchor.constraint(equalToConstant: 200),
            contentStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            contentStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            contentStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 15),
            contentStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -15),
            question.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            detail.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            errorLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
        ])

        view = contentView
        resizeToContent()
    }

    private func resizeToContent() {
        contentStack.layoutSubtreeIfNeeded()
        let size = NSSize(width: 240, height: contentStack.fittingSize.height + 30)
        view.setFrameSize(size)
        preferredContentSize = size
    }

    @objc private func cancel() {
        guard !isClosing else { return }
        onCancel()
    }

    @objc private func closeSpace() {
        guard !isClosing else { return }
        guard let spaceAPI = spaceManager.spaceAPI else {
            showFailure()
            return
        }

        isClosing = true
        closeButton.isEnabled = false
        cancelButton.isEnabled = false
        Task { @MainActor [self] in
            defer {
                isClosing = false
                closeButton.isEnabled = true
                cancelButton.isEnabled = true
            }
            do {
                _ = try await spaceAPI.executeCommand("closeSpace", arguments: ["spaceID": space.id])
                onCompletion()
            } catch {
                DiagnosticEventLog.shared.record(
                    subsystem: "StatusBar",
                    level: "warning",
                    "Could not close Space \(space.id): \(error.localizedDescription)"
                )
                showFailure(SpaceCloseCoordinator.failureMessage(for: error))
            }
        }
    }

    private func showFailure(_ message: String = String(localized: "Menu.CloseSpaceFailed")) {
        errorLabel.stringValue = message
        errorLabel.isHidden = false
        resizeToContent()
    }
}
