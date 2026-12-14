import AppKit
import SwiftUI

struct SettingsTabPicker<Option: Hashable>: View {
    @Binding var selection: Option
    let options: [Option]
    let title: (Option) -> String
    let accessibilityLabel: LocalizedStringKey

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tabSelector
            menuSelector
        }
    }

    @ViewBuilder
    private var tabSelector: some View {
        if #available(macOS 26.0, *) {
            SettingsTabPickerNativeControl(
                selection: $selection,
                options: options,
                title: title
            )
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(accessibilityLabel)
        } else {
            Picker(accessibilityLabel, selection: $selection) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    Text(verbatim: title(option)).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var menuSelector: some View {
        Picker(accessibilityLabel, selection: $selection) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Text(verbatim: title(option)).tag(option)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize(horizontal: true, vertical: false)
    }
}

@available(macOS 26.0, *)
private struct SettingsTabPickerNativeControl<Option: Hashable>: NSViewRepresentable {
    @Binding var selection: Option
    let options: [Option]
    let title: (Option) -> String

    func makeCoordinator() -> SettingsTabPickerCoordinator {
        SettingsTabPickerCoordinator()
    }

    func makeNSView(context: Context) -> NSSegmentedControl {
        updateCoordinator(context.coordinator)

        let control = NSSegmentedControl()
        control.trackingMode = .selectOne
        control.segmentStyle = .automatic
        control.controlSize = .regular
        control.borderShape = .capsule
        control.segmentDistribution = .fit

        if #available(macOS 27.0, *) {
            control.role = .tabs
        }

        configure(control)
        control.target = context.coordinator
        control.action = #selector(SettingsTabPickerCoordinator.selectionChanged(_:))
        control.selectedSegment = selectedIndex
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        updateCoordinator(context.coordinator)
        configure(control)
        control.selectedSegment = selectedIndex
    }

    private var selectedIndex: Int {
        options.firstIndex(of: selection) ?? 0
    }

    private func configure(_ control: NSSegmentedControl) {
        control.segmentCount = options.count
        for (index, option) in options.enumerated() {
            control.setLabel(title(option), forSegment: index)
            control.setTag(index, forSegment: index)
        }
    }

    private func updateCoordinator(_ coordinator: SettingsTabPickerCoordinator) {
        let selection = $selection
        let options = options
        coordinator.onSelectionChange = { index in
            guard options.indices.contains(index) else { return }
            selection.wrappedValue = options[index]
        }
    }
}

private final class SettingsTabPickerCoordinator: NSObject {
    var onSelectionChange: ((Int) -> Void)?

    @objc func selectionChanged(_ sender: NSSegmentedControl) {
        onSelectionChange?(sender.selectedSegment)
    }
}
