import AppKit

// View controller for the space renaming popover.
class RenameViewController: NSViewController {
    private let initialName: String
    private let placeholder: String
    private let detailText: String
    private let keepsPopoverOpenForEmptyName: Bool
    private let onCommit: (String) -> Void
    private var completion: () -> Void
    private var textField: NSTextField!

    init(spaceManager: SpaceManager, spaceID: String, completion: @escaping () -> Void) {
        initialName = spaceManager.getSpaceName(spaceID)
        placeholder = NSLocalizedString("Rename.Placeholder", comment: "")
        detailText = String(
            format: NSLocalizedString("Rename.Label", comment: ""),
            spaceManager.getSpaceNum(spaceID)
        )
        keepsPopoverOpenForEmptyName = false
        onCommit = { newName in
            spaceManager.renameSpace(spaceID, to: newName)
        }
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }

    init(
        initialName: String,
        placeholder: String,
        detailText: String,
        keepsPopoverOpenForEmptyName: Bool = false,
        onCommit: @escaping (String) -> Void,
        completion: @escaping () -> Void
    ) {
        self.initialName = initialName
        self.placeholder = placeholder
        self.detailText = detailText
        self.keepsPopoverOpenForEmptyName = keepsPopoverOpenForEmptyName
        self.onCommit = onCommit
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
        textField = NSTextField(frame: NSRect(x: 20, y: 40, width: 200, height: 24))
        textField.stringValue = initialName
        textField.placeholderString = placeholder
        textField.delegate = self
        view.addSubview(textField)

        let detailLabel = NSTextField(labelWithString: detailText)
        detailLabel.frame = NSRect(x: 20, y: 15, width: 200, height: 17)
        detailLabel.textColor = .secondaryLabelColor
        view.addSubview(detailLabel)

        self.view = view
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(textField)
    }
}

extension RenameViewController: NSTextFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            handleRename()
            return true
        } else if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            dismiss(nil)
            completion()
            return true
        }
        return false
    }

    private func handleRename() {
        let newName = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "~", with: "")
        guard !newName.isEmpty else {
            if !keepsPopoverOpenForEmptyName {
                dismiss(nil)
                completion()
            }
            return
        }

        onCommit(newName)
        dismiss(nil)
        completion()
    }
}
