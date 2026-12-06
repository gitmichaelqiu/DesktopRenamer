import WidgetKit
import SwiftUI
import AppIntents
import os

// MARK: - 1. Configuration Enum
enum WidgetBackgroundStyle: String, AppEnum {
    case standard
    case transparent

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Background Style"

    static var caseDisplayRepresentations: [WidgetBackgroundStyle: DisplayRepresentation] = [
        .standard: "Standard",
        .transparent: "Transparent"
    ]
}

// MARK: - 2. Widget Configuration Intent
struct DesktopWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Widget Settings"
    static var description: LocalizedStringResource = "Customize the background style of your desktop widget."

    @Parameter(title: "Background Style", default: .standard)
    var backgroundStyle: WidgetBackgroundStyle
}

// MARK: - 3. Timeline Entry
struct WidgetSpace: Codable, Identifiable {
    let id: String
    let name: String
    let num: Int
    let displayID: String
    let persistentID: String?

    init(id: String, name: String, num: Int, displayID: String, persistentID: String? = nil) {
        self.id = id
        self.name = name
        self.num = num
        self.displayID = displayID
        self.persistentID = persistentID
    }
}

private struct WidgetSnapshot: Codable {
    let spaceName: String
    let spaceNumber: Int
    let isDesktop: Bool
    let spaces: [WidgetSpace]
    let currentUUID: String
}

struct DesktopNameEntry: TimelineEntry {
    let date: Date
    let spaceName: String
    let spaceNumber: Int
    let isDesktop: Bool
    let spaces: [WidgetSpace]
    let currentUUID: String
    let backgroundStyle: WidgetBackgroundStyle
    let isConnected: Bool // Indicates whether a shared snapshot is available
}

// MARK: - 4. Shared Data Fetcher
private enum WidgetSharedData {
    static let appGroupIdentifier = "group.com.michaelqiu.DesktopRenamer"
    static let activeSpaceNameKey = "widget_spaceName"
    static let activeSpaceNumberKey = "widget_spaceNum"
    static let isDesktopKey = "widget_isDesktop"
    static let activeSpaceUUIDKey = "widget_currentSpaceUUID"
    static let spacesDataKey = "widget_spacesData"
    static let snapshotKey = "widget_snapshot"
    static let snapshotFileName = "widget_snapshot.json"
}

private func widgetSwitchURL(for space: WidgetSpace) -> URL {
    var components = URLComponents()
    components.scheme = "desktoprenamer"
    components.host = "switch"
    components.queryItems = [
        URLQueryItem(name: "persistentID", value: space.persistentID),
        URLQueryItem(name: "uuid", value: space.id),
        URLQueryItem(name: "num", value: String(space.num)),
        URLQueryItem(name: "displayID", value: space.displayID)
    ].filter { $0.value != nil }
    return components.url ?? URL(string: "desktoprenamer://switch")!
}

class StandaloneDataFetcher {
    private static let logger = Logger(subsystem: "dev.mqiu.DesktopRenamer", category: "WidgetData")

    static func fetch(backgroundStyle: WidgetBackgroundStyle) -> DesktopNameEntry {
        if let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: WidgetSharedData.appGroupIdentifier
        ) {
            let snapshotURL = containerURL.appendingPathComponent(WidgetSharedData.snapshotFileName, isDirectory: false)
            if let snapshotData = try? Data(contentsOf: snapshotURL),
               let entry = decodeSnapshot(snapshotData, backgroundStyle: backgroundStyle) {
                return entry
            }
        } else {
            logger.error("App Group container is unavailable")
        }

        // Read the previous defaults format while older app versions are still installed.
        guard let defaults = UserDefaults(suiteName: WidgetSharedData.appGroupIdentifier) else {
            logger.error("App Group defaults suite is unavailable")
            return unavailableEntry(backgroundStyle: backgroundStyle)
        }

        if let snapshotData = defaults.data(forKey: WidgetSharedData.snapshotKey),
           let entry = decodeSnapshot(snapshotData, backgroundStyle: backgroundStyle) {
            return entry
        }

        guard let activeSpaceUUID = defaults.string(forKey: WidgetSharedData.activeSpaceUUIDKey),
              !activeSpaceUUID.isEmpty,
              let activeSpaceName = defaults.string(forKey: WidgetSharedData.activeSpaceNameKey),
              let spacesData = defaults.data(forKey: WidgetSharedData.spacesDataKey),
              let spaces = try? JSONDecoder().decode([WidgetSpace].self, from: spacesData),
              !spaces.isEmpty else {
            logger.error("Shared widget snapshot and legacy fields are unavailable")
            return unavailableEntry(backgroundStyle: backgroundStyle)
        }

        let activeSpaceNum = defaults.integer(forKey: WidgetSharedData.activeSpaceNumberKey)
        let isDesktop = (defaults.object(forKey: WidgetSharedData.isDesktopKey) as? Bool) ?? true

        return DesktopNameEntry(
            date: Date(),
            spaceName: activeSpaceName,
            spaceNumber: activeSpaceNum,
            isDesktop: isDesktop,
            spaces: spaces,
            currentUUID: activeSpaceUUID,
            backgroundStyle: backgroundStyle,
            isConnected: true
        )
    }

    private static func decodeSnapshot(
        _ snapshotData: Data,
        backgroundStyle: WidgetBackgroundStyle
    ) -> DesktopNameEntry? {
        do {
            let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: snapshotData)
            guard !snapshot.currentUUID.isEmpty,
                  !snapshot.spaceName.isEmpty,
                  !snapshot.spaces.isEmpty else {
                logger.error("Shared widget snapshot decoded with missing active-space data")
                return nil
            }

            return DesktopNameEntry(
                date: Date(),
                spaceName: snapshot.spaceName,
                spaceNumber: snapshot.spaceNumber,
                isDesktop: snapshot.isDesktop,
                spaces: snapshot.spaces,
                currentUUID: snapshot.currentUUID,
                backgroundStyle: backgroundStyle,
                isConnected: true
            )
        } catch {
            logger.error("Shared widget snapshot failed to decode: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func unavailableEntry(backgroundStyle: WidgetBackgroundStyle) -> DesktopNameEntry {
        DesktopNameEntry(
            date: Date(),
            spaceName: "Launch App",
            spaceNumber: 1,
            isDesktop: true,
            spaces: [WidgetSpace(id: "1", name: "Launch App", num: 1, displayID: "")],
            currentUUID: "",
            backgroundStyle: backgroundStyle,
            isConnected: false
        )
    }
}

// MARK: - 5. Provider
struct DesktopNameProvider: AppIntentTimelineProvider {
    typealias Entry = DesktopNameEntry
    typealias Intent = DesktopWidgetIntent

    func placeholder(in context: Context) -> DesktopNameEntry {
        let spaces = [
            WidgetSpace(id: "1", name: "Work", num: 1, displayID: "Main"),
            WidgetSpace(id: "2", name: "Personal", num: 2, displayID: "Main"),
            WidgetSpace(id: "3", name: "Dev", num: 1, displayID: "Ext"),
            WidgetSpace(id: "4", name: "Music", num: 2, displayID: "Ext")
        ]
        
        return DesktopNameEntry(
            date: Date(),
            spaceName: "Work",
            spaceNumber: 1,
            isDesktop: true,
            spaces: spaces,
            currentUUID: "1",
            backgroundStyle: .standard,
            isConnected: true
        )
    }

    func snapshot(for configuration: DesktopWidgetIntent, in context: Context) async -> DesktopNameEntry {
        return StandaloneDataFetcher.fetch(backgroundStyle: configuration.backgroundStyle)
    }

    func timeline(for configuration: DesktopWidgetIntent, in context: Context) async -> Timeline<DesktopNameEntry> {
        let entry = StandaloneDataFetcher.fetch(backgroundStyle: configuration.backgroundStyle)
        // Retry sooner while the app is starting so an early unavailable entry can recover.
        let refreshInterval = entry.isConnected ? 5 : 1
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: refreshInterval, to: Date())!
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }
}

// MARK: - 6. Visual Components

struct AdaptiveText: View {
    let text: String
    let family: WidgetFamily
    
    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text)
                .font(.system(size: family == .systemSmall ? 34 : 48, weight: .bold, design: .rounded))
            Text(text)
                .font(.system(size: family == .systemSmall ? 26 : 36, weight: .bold, design: .rounded))
            Text(text)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DesktopListView: View {
    let spaces: [WidgetSpace]
    let currentUUID: String
    let isConnected: Bool
    
    var body: some View {
        VStack(spacing: 6) {
            ForEach(spaces) { space in
                let isCurrent = space.id == currentUUID
                
                Link(destination: widgetSwitchURL(for: space)) {
                    HStack(spacing: 8) {
                        if isConnected {
                            Text("\(space.num)")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(isCurrent ? .white : .secondary)
                                .frame(width: 18)
                        }
                        
                        Text(space.name)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(isCurrent ? .white : .primary)
                            .lineLimit(1)
                        
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isCurrent ? Color.blue : Color.primary.opacity(0.05))
                    }
                }
            }
        }
    }
}

// MARK: - 7. Entry Views

struct DesktopNameWidgetEntryView: View {
    var entry: DesktopNameEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallLayout(entry: entry)
            case .systemMedium:
                MediumLayout(entry: entry)
            case .systemLarge:
                LargeLayout(entry: entry)
            default:
                SmallLayout(entry: entry)
            }
        }
        .containerBackground(for: .widget) {
            if entry.backgroundStyle == .transparent {
                Color.clear
            } else {
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    Rectangle().fill(.regularMaterial).opacity(0.5)
                }
            }
        }
    }
}

struct SmallLayout: View {
    let entry: DesktopNameEntry
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Group spaces by display logic
            let spaces = entry.spaces
            let chunkSize = 5
            let chunks = stride(from: 0, to: spaces.count, by: chunkSize).map {
                Array(spaces[safe: $0..<min($0 + chunkSize, spaces.count)])
            }
            
            VStack(alignment: .leading, spacing: 5) {
                ForEach(chunks.indices, id: \.self) { chunkIndex in
                    HStack(spacing: 5) {
                        ForEach(chunks[chunkIndex]) { space in
                            let isCurrent = space.id == entry.currentUUID
                            
                            Link(destination: widgetSwitchURL(for: space)) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(isCurrent ? Color.blue : Color.primary.opacity(0.1))
                                    
                                    if entry.isConnected {
                                        Text(isCurrent ? "\(space.num)" : (space.name.isEmpty ? "\(space.num)" : String(space.name.prefix(1)).uppercased()))
                                            .font(.system(size: 10, weight: .bold, design: .rounded))
                                            .foregroundStyle(isCurrent ? .white : .primary.opacity(0.6))
                                    } else {
                                        Image(systemName: "exclamationmark.circle.fill")
                                            .foregroundStyle(.primary.opacity(0.6))
                                    }
                                }
                                .frame(width: 20, height: 20)
                            }
                        }
                    }
                }
            }
            
            Spacer()
            
            AdaptiveText(text: entry.spaceName, family: .systemSmall)
                .foregroundStyle(entry.isConnected ? .primary : Color.red)
                .shadow(color: Color.black.opacity(entry.backgroundStyle == .transparent ? 0.35 : 0), radius: 3, x: 0, y: 1.5)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Array {
    subscript (safe range: Range<Index>) -> ArraySlice<Element> {
        return self[range.clamped(to: indices)]
    }
}

struct MediumLayout: View {
    let entry: DesktopNameEntry
    
    var body: some View {
        let showSplitLayout = entry.spaces.count > 4
        
        Group {
            if showSplitLayout {
                HStack(alignment: .top, spacing: 12) {
                    let leftSlice = Array(entry.spaces.prefix(4))
                    DesktopListView(spaces: leftSlice, currentUUID: entry.currentUUID, isConnected: entry.isConnected)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    
                    let rightSlice = Array(entry.spaces.dropFirst(4).prefix(4))
                    DesktopListView(spaces: rightSlice, currentUUID: entry.currentUUID, isConnected: entry.isConnected)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            } else {
                HStack(spacing: 12) {
                    VStack(alignment: .leading) {
                        Spacer()
                        Text(entry.spaceName)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(entry.isConnected ? .primary : Color.red)
                            .minimumScaleFactor(0.6)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    
                    let slice = Array(entry.spaces.prefix(4))
                    DesktopListView(spaces: slice, currentUUID: entry.currentUUID, isConnected: entry.isConnected)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(12)
    }
}

struct LargeLayout: View {
    let entry: DesktopNameEntry
    
    var body: some View {
        let hideHeadline = entry.spaces.count > 6
        
        VStack(alignment: .leading, spacing: 12) {
            if !hideHeadline {
                Text(entry.spaceName)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(entry.isConnected ? .primary : Color.red)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                Divider()
            }
            
            let allSlice = entry.spaces
            DesktopListView(spaces: allSlice, currentUUID: entry.currentUUID, isConnected: entry.isConnected)
            
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@main
struct DesktopNameWidget: Widget {
    let kind: String = "DesktopNameWidget"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: DesktopWidgetIntent.self, provider: DesktopNameProvider()) { entry in
            DesktopNameWidgetEntryView(entry: entry)
        }
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
