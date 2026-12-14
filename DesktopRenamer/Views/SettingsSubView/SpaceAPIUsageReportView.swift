import AppKit
import Charts
import SwiftUI

enum SpaceAPIUsageRange: String, CaseIterable, Identifiable {
    case last24Hours
    case last7Days

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .last24Hours: String(localized: "Last 24 hours")
        case .last7Days: String(localized: "Last 7 days")
        }
    }

    var compactTitle: LocalizedStringKey {
        switch self {
        case .last24Hours: "24 hours"
        case .last7Days: "7 days"
        }
    }

    var chartDescription: LocalizedStringKey {
        switch self {
        case .last24Hours: "Requests per hour"
        case .last7Days: "Requests per day"
        }
    }
}

struct SpaceAPIUsageRangePicker: View {
    @Binding var selection: SpaceAPIUsageRange

    var body: some View {
        SettingsTabPicker(
            selection: $selection,
            options: SpaceAPIUsageRange.allCases,
            title: { $0.localizedTitle },
            accessibilityLabel: "Activity period"
        )
    }
}

private enum SpaceAPIUsageRequestType: String, CaseIterable, Identifiable {
    case read
    case write
    case unclassified

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .read: "Read"
        case .write: "Write"
        case .unclassified: "Unclassified"
        }
    }

    var localizedTitle: String {
        switch self {
        case .read: String(localized: "Read")
        case .write: String(localized: "Write")
        case .unclassified: String(localized: "Unclassified")
        }
    }

    var color: Color {
        switch self {
        case .read: .blue
        case .write: .orange
        case .unclassified: .gray
        }
    }

    func requestCount(in bucket: SpaceAPIUsageStatistics.ActivityBucket) -> Int {
        switch self {
        case .read: bucket.readRequestCount
        case .write: bucket.writeRequestCount
        case .unclassified: bucket.unclassifiedRequestCount
        }
    }
}

private struct SpaceAPIUsageBarSegment: Identifiable {
    let bucketDate: Date
    let startDate: Date
    let endDate: Date
    let lowerRequestCount: Int
    let upperRequestCount: Int
    let requestType: SpaceAPIUsageRequestType
    let roundsTopCorners: Bool

    var id: String {
        "\(bucketDate.timeIntervalSinceReferenceDate)-\(requestType.id)"
    }
}

private struct SpaceAPIUsageBarShape: Shape {
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius = min(cornerRadius, min(rect.width / 2, rect.height))
        return UnevenRoundedRectangle(
            topLeadingRadius: radius,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: radius,
            style: .continuous
        )
        .path(in: rect)
    }
}

struct SpaceAPIUsageReportView: View {
    let usage: SpaceAPIUsageStatistics.AppUsage
    @Binding var selectedRange: SpaceAPIUsageRange
    @ObservedObject var usageStatistics: SpaceAPIUsageStatistics
    let onBack: () -> Void
    let onDone: () -> Void
    @State private var hoveredBucketDate: Date? = nil

    private var currentUsage: SpaceAPIUsageStatistics.AppUsage? {
        usageStatistics.appUsages.first { $0.id == usage.id }
    }

    private var activity: [SpaceAPIUsageStatistics.ActivityBucket] {
        switch selectedRange {
        case .last24Hours:
            usageStatistics.hourlyActivity(for: usage.id)
        case .last7Days:
            usageStatistics.dailyActivity(for: usage.id)
        }
    }

    private var periodRequestCount: Int {
        activity.reduce(0) { $0 + $1.requestCount }
    }

    private var displayedRequestCount: Int {
        currentUsage?.hasDetailedHistory == true ? periodRequestCount : currentUsage?.requestCount ?? 0
    }

    private var visibleRequestTypes: [SpaceAPIUsageRequestType] {
        SpaceAPIUsageRequestType.allCases.filter { type in
            type != .unclassified || activity.contains { $0.unclassifiedRequestCount > 0 }
        }
    }

    private var chartDateDomain: ClosedRange<Date> {
        guard let firstDate = activity.first?.date,
              let lastDate = activity.last?.date else {
            let now = Date()
            return now.addingTimeInterval(-3_600)...now.addingTimeInterval(3_600)
        }

        let component: Calendar.Component = selectedRange == .last24Hours ? .hour : .day
        let calendar = Calendar.current
        let precedingDate = calendar.date(byAdding: component, value: -1, to: firstDate) ?? firstDate
        let followingDate = calendar.date(byAdding: component, value: 1, to: lastDate) ?? lastDate
        let leadingPadding = firstDate.timeIntervalSince(precedingDate) / 2
        let trailingPadding = followingDate.timeIntervalSince(lastDate) / 2

        return firstDate.addingTimeInterval(-leadingPadding)...lastDate.addingTimeInterval(trailingPadding)
    }

    private var hourlyAxisFormat: Date.FormatStyle {
        let locale = Locale.autoupdatingCurrent

        switch locale.hourCycle {
        case .zeroToEleven, .oneToTwelve:
            return .dateTime.hour(.defaultDigits(amPM: .abbreviated)).locale(locale)
        case .zeroToTwentyThree, .oneToTwentyFour:
            return .dateTime.hour(.defaultDigits(amPM: .omitted)).locale(locale)
        @unknown default:
            return .dateTime.hour(.defaultDigits(amPM: .abbreviated)).locale(locale)
        }
    }

    private var hourlyTooltipFormat: Date.FormatStyle {
        let locale = Locale.autoupdatingCurrent

        switch locale.hourCycle {
        case .zeroToEleven, .oneToTwelve:
            return .dateTime.month(.abbreviated).day().hour(.defaultDigits(amPM: .abbreviated)).locale(locale)
        case .zeroToTwentyThree, .oneToTwentyFour:
            return .dateTime.month(.abbreviated).day().hour(.defaultDigits(amPM: .omitted)).locale(locale)
        @unknown default:
            return .dateTime.month(.abbreviated).day().hour(.defaultDigits(amPM: .abbreviated)).locale(locale)
        }
    }

    private var tooltipDateFormat: Date.FormatStyle {
        selectedRange == .last24Hours
            ? hourlyTooltipFormat
            : .dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(.autoupdatingCurrent)
    }

    private var hoveredBucket: SpaceAPIUsageStatistics.ActivityBucket? {
        guard let hoveredBucketDate else { return nil }
        return activity.first { $0.date == hoveredBucketDate }
    }

    private var hoveredBucketAnnotationAlignment: Alignment {
        guard let hoveredBucket,
              let firstBucket = activity.first,
              let lastBucket = activity.last else {
            return .center
        }

        if hoveredBucket.date == firstBucket.date {
            return .leading
        }
        if hoveredBucket.date == lastBucket.date {
            return .trailing
        }
        return .center
    }

    private var activityBarSegments: [SpaceAPIUsageBarSegment] {
        let calendar = Calendar.current
        let component: Calendar.Component = selectedRange == .last24Hours ? .hour : .day

        return activity.enumerated().flatMap { index, bucket -> [SpaceAPIUsageBarSegment] in
            let previousDate = index > 0
                ? activity[index - 1].date
                : calendar.date(byAdding: component, value: -1, to: bucket.date) ?? bucket.date
            let nextDate = index + 1 < activity.count
                ? activity[index + 1].date
                : calendar.date(byAdding: component, value: 1, to: bucket.date) ?? bucket.date

            let startDate = bucket.date.addingTimeInterval(-bucket.date.timeIntervalSince(previousDate) / 2)
            let endDate = bucket.date.addingTimeInterval(nextDate.timeIntervalSince(bucket.date) / 2)
            let interval = endDate.timeIntervalSince(startDate)
            guard interval > 0 else { return [] }

            let horizontalInset = interval * (1 - activityBarWidthFraction) / 2
            let barStartDate = startDate.addingTimeInterval(horizontalInset)
            let barEndDate = endDate.addingTimeInterval(-horizontalInset)
            var stackOffset = 0

            return SpaceAPIUsageRequestType.allCases.compactMap { type -> SpaceAPIUsageBarSegment? in
                let count = type.requestCount(in: bucket)
                let lowerBound = stackOffset
                stackOffset += count
                guard count > 0 else { return nil }

                return SpaceAPIUsageBarSegment(
                    bucketDate: bucket.date,
                    startDate: barStartDate,
                    endDate: barEndDate,
                    lowerRequestCount: lowerBound,
                    upperRequestCount: stackOffset,
                    requestType: type,
                    roundsTopCorners: stackOffset == bucket.requestCount
                )
            }
        }
    }

    private var activityBarWidthFraction: Double {
        selectedRange == .last24Hours ? 0.9 : 0.8
    }

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: usage.applicationPath))
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                        Text(usage.name)
                            .font(.title2.weight(.semibold))
                            .lineLimit(1)

                        Spacer(minLength: 0)
                    }

                    SpaceAPIUsageRangePicker(selection: $selectedRange)

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(displayedRequestCount, format: .number)
                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                            .monospacedDigit()

                        Text(currentUsage?.hasDetailedHistory == true ? "requests /" : "total requests")
                            .font(.headline)

                        if currentUsage?.hasDetailedHistory == true {
                            Text(selectedRange.compactTitle)
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .settingsVisibilityTransition()
                        }

                        Spacer()
                    }

                    if currentUsage?.hasDetailedHistory == true {
                        activityChart
                            .frame(height: 176)
                            .settingsVisibilityTransition()

                        if periodRequestCount == 0 {
                            Text("No requests in this period.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .settingsVisibilityTransition()
                        }

                        ForEach(visibleRequestTypes) { type in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(type.color)
                                    .frame(width: 7, height: 7)
                                Text(type.title)
                                Text("requests")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(activity.reduce(0) { $0 + type.requestCount(in: $1) }, format: .number)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .settingsVisibilityTransition()
                        }
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "chart.bar.xaxis")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text("Detailed activity will appear after the next request.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .settingsVisibilityTransition()
                    }

                    Divider()

                    HStack {
                        Text("Lifetime requests")
                        Spacer()
                        Text(currentUsage?.requestCount ?? 0, format: .number)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Last request")
                        Spacer()
                        Text((currentUsage?.lastUsed ?? usage.lastUsed).formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.trailing, 16)
                .padding(.vertical, 2)
                .settingsVisibilityAnimation(for: currentUsage?.hasDetailedHistory == true)
                .settingsVisibilityAnimation(for: periodRequestCount == 0)
                .settingsVisibilityAnimation(for: visibleRequestTypes.map(\.id))
            }

            HStack {
                Button("Back", action: onBack)
                    .buttonStyle(.bordered)

                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activityChart: some View {
        Chart {
            ForEach(activityBarSegments) { segment in
                RectangleMark(
                    xStart: .value("Time start", segment.startDate),
                    xEnd: .value("Time end", segment.endDate),
                    yStart: .value("Requests start", segment.lowerRequestCount),
                    yEnd: .value("Requests end", segment.upperRequestCount)
                )
                .foregroundStyle(segment.requestType.color)
                .clipShape(SpaceAPIUsageBarShape(cornerRadius: segment.roundsTopCorners ? 3 : 0))
            }

            if let hoveredBucket {
                if #available(macOS 14.0, *) {
                    RuleMark(x: .value("Hovered time", hoveredBucket.date))
                        .foregroundStyle(Color.secondary.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(
                            position: .top,
                            alignment: .center,
                            spacing: 6,
                            overflowResolution: AnnotationOverflowResolution(
                                x: .fit(to: .chart),
                                y: .disabled
                            ),
                            content: { activityTooltip(for: hoveredBucket) }
                        )
                } else {
                    RuleMark(x: .value("Hovered time", hoveredBucket.date))
                        .foregroundStyle(Color.secondary.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .annotation(
                            position: .top,
                            alignment: hoveredBucketAnnotationAlignment,
                            spacing: 6,
                            content: { activityTooltip(for: hoveredBucket) }
                        )
                }
            }
        }
        .chartXScale(domain: chartDateDomain)
        .chartPlotStyle { plot in
            plot.padding(.horizontal, 8)
        }
        .chartXAxis {
            if selectedRange == .last24Hours {
                AxisMarks(values: .stride(by: .hour, count: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    AxisValueLabel(format: hourlyAxisFormat)
                }
            } else {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4))
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                let plotFrame = geometry[proxy.plotAreaFrame]

                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard plotFrame.contains(location),
                                  let date = proxy.value(atX: location.x - plotFrame.minX, as: Date.self),
                                  let bucket = activity.min(by: {
                                      abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                                  }) else {
                                hoveredBucketDate = nil
                                return
                            }

                            if hoveredBucketDate != bucket.date {
                                hoveredBucketDate = bucket.date
                            }
                        case .ended:
                            hoveredBucketDate = nil
                        }
                    }
            }
        }
        .onChange(of: selectedRange, perform: { _ in
            hoveredBucketDate = nil
        })
        .accessibilityLabel(selectedRange.chartDescription)
    }

    private func activityTooltip(for bucket: SpaceAPIUsageStatistics.ActivityBucket) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(bucket.date, format: tooltipDateFormat)
                .font(.caption.weight(.semibold))

            ForEach(visibleRequestTypes) { type in
                HStack(spacing: 6) {
                    Circle()
                        .fill(type.color)
                        .frame(width: 6, height: 6)
                    Text(type.title)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 10)
                    Text(type.requestCount(in: bucket), format: .number)
                        .monospacedDigit()
                }
                .font(.caption)
            }
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}
