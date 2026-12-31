import Charts
import SwiftUI

// MARK: - Stats view

/// A stats dashboard for HTTP request debugging.
///
/// Displays:
/// - Summary cards (total, succeeded, failed, error rate)
/// - Time-series bar chart (5-minute buckets, last 24 hours)
/// - Source breakdown (horizontal bar chart)
/// - CSV export via ShareLink
struct HTTPDebugStatsView: View {
    @EnvironmentObject private var debugStore: HTTPRequestDebugStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    /// Which CSV variant to share.
    @State private var exportScope: ExportScope = .full
    @State private var exportURL: URL?
    /// Selected time granularity for the timeline chart.
    @State private var granularity: HTTPDebugStatsGranularity = .fiveMinutes

    private enum ExportScope: String, CaseIterable, Identifiable {
        case full, buckets, sources
        var id: String {
            rawValue
        }

        var localizationKey: String {
            switch self {
            case .full: "debug.http.stats.export.full"
            case .buckets: "debug.http.stats.export.buckets"
            case .sources: "debug.http.stats.export.sources"
            }
        }
    }

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: RulyxSpacing.md) {
                    // MARK: Summary cards

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: RulyxSpacing.sm) {
                        summaryCard(
                            title: loc("debug.http.stats.total"),
                            value: "\(debugStore.entries.count)",
                            icon: "arrow.left.arrow.right",
                            color: .primary
                        )
                        summaryCard(
                            title: loc("debug.http.stats.succeeded"),
                            value: "\(debugStore.entries.filter { $0.state == .succeeded }.count)",
                            icon: "checkmark.circle.fill",
                            color: .successGreen
                        )
                        summaryCard(
                            title: loc("debug.http.stats.failed"),
                            value: "\(debugStore.entries.filter { $0.state == .failed }.count)",
                            icon: "xmark.circle.fill",
                            color: .errorRed
                        )
                        let running = debugStore.entries.filter { $0.state == .running }.count
                        summaryCard(
                            title: loc("debug.http.stats.running"),
                            value: "\(running)",
                            icon: "clock.arrow.circlepath",
                            color: running > 0 ? .warningOrange : .secondary
                        )
                    }

                    // MARK: Error rate

                    let totalEntries = debugStore.entries.count
                    if totalEntries > 0 {
                        let failedCount = debugStore.entries.filter { $0.state == .failed }.count
                        let rate = Double(failedCount) / Double(totalEntries) * 100
                        let rateColor: Color = rate > 10 ? .errorRed : .successGreen
                        HStack(spacing: RulyxSpacing.sm) {
                            RulyxIconTile(
                                systemImage: rate > 10 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                                tint: rateColor,
                                size: 28
                            )
                            Text(String(format: "%.1f%%", rate))
                                .font(.title3.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(rateColor)
                            Text(loc("debug.http.stats.error_rate"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        .accessibilityElement(children: .combine)
                    }

                    // MARK: Time-series chart with granularity selector

                    let buckets = debugStore.statsBuckets(granularity: granularity)
                    if !buckets.isEmpty {
                        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                            HStack(spacing: RulyxSpacing.sm) {
                                Text(loc("debug.http.stats.timeline"))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                Picker("", selection: $granularity) {
                                    ForEach(HTTPDebugStatsGranularity.allCases) { g in
                                        Text(loc(g.localizationKey)).tag(g)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 240)
                            }
                            .padding(.horizontal, 4)

                            Chart {
                                ForEach(buckets) { bucket in
                                    BarMark(
                                        x: .value("Time", bucket.slotStart),
                                        y: .value("Count", bucket.succeeded)
                                    )
                                    .foregroundStyle(by: .value("State", loc("debug.http.state.succeeded")))

                                    BarMark(
                                        x: .value("Time", bucket.slotStart),
                                        y: .value("Count", bucket.failed)
                                    )
                                    .foregroundStyle(by: .value("State", loc("debug.http.state.failed")))
                                }
                            }
                            .chartForegroundStyleScale([
                                loc("debug.http.state.succeeded"): Color.successGreen,
                                loc("debug.http.state.failed"): Color.errorRed,
                            ])
                            .chartXAxis {
                                axisMarks(for: granularity)
                            }
                            .chartYAxis {
                                AxisMarks { _ in
                                    AxisValueLabel()
                                    AxisGridLine()
                                }
                            }
                            .frame(height: 200)
                            .padding(10)
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        }
                    }

                    // MARK: Source breakdown chart

                    let sources = debugStore.sourceStats
                    if !sources.isEmpty {
                        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                            Text(loc("debug.http.stats.by_source"))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            Chart {
                                ForEach(sources.prefix(10)) { stat in
                                    BarMark(
                                        x: .value("Count", stat.total),
                                        y: .value("Source", stat.source)
                                    )
                                    .foregroundStyle(by: .value("Source", stat.source))

                                    if stat.failed > 0 {
                                        BarMark(
                                            x: .value("Count", stat.failed),
                                            y: .value("Source", stat.source)
                                        )
                                        .foregroundStyle(Color.errorRed.opacity(0.3))
                                    }
                                }
                            }
                            .chartXAxis {
                                AxisMarks { _ in
                                    AxisValueLabel()
                                    AxisGridLine()
                                }
                            }
                            .chartYAxis {
                                AxisMarks { _ in
                                    AxisValueLabel()
                                }
                            }
                            .frame(height: min(CGFloat(sources.prefix(10).count) * 40, 300))
                            .padding(10)
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        }
                    }

                    // MARK: Source stats table

                    if !sources.isEmpty {
                        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                            Text(loc("debug.http.stats.source_table"))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            VStack(spacing: 0) {
                                // Header row
                                HStack(spacing: 0) {
                                    Text(loc("debug.http.stats.source"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(loc("debug.http.stats.total"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 44, alignment: .trailing)
                                    Text("OK")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.successGreen)
                                        .frame(width: 36, alignment: .trailing)
                                    Text("FAIL")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.errorRed)
                                        .frame(width: 40, alignment: .trailing)
                                }
                                .padding(.horizontal, RulyxSpacing.md)
                                .padding(.vertical, 6)
                                .background(Color.rulyxInset)

                                Rectangle()
                                    .fill(Color.rulyxSeparator)
                                    .frame(height: 1)

                                ForEach(Array(sources.enumerated()), id: \.element.id) { _, stat in
                                    HStack(spacing: 0) {
                                        Text(stat.source)
                                            .font(.caption)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text("\(stat.total)")
                                            .font(.caption.monospacedDigit())
                                            .frame(width: 44, alignment: .trailing)
                                        Text("\(stat.succeeded)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(Color.successGreen)
                                            .frame(width: 36, alignment: .trailing)
                                        Text("\(stat.failed)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(Color.errorRed)
                                            .frame(width: 40, alignment: .trailing)
                                    }
                                    .padding(.horizontal, RulyxSpacing.md)
                                    .padding(.vertical, 6)
                                    if stat.id != sources.last?.id {
                                        Rectangle()
                                            .fill(Color.rulyxSeparator)
                                            .frame(height: 1)
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous))
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        }
                    }

                    // MARK: CSV Export

                    VStack(spacing: RulyxSpacing.sm) {
                        Text(loc("debug.http.stats.export_title"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Picker("", selection: $exportScope) {
                            ForEach(ExportScope.allCases) { scope in
                                Text(loc(scope.localizationKey)).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        ShareLink(item: csvContent, subject: Text("HTTP Debug Export")) {
                            Label(loc("debug.http.stats.export"), systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.rulyxPrimary)

                        Text(loc("debug.http.stats.export_hint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(RulyxSpacing.md)
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, RulyxSpacing.xl)
            }
        }
    }

    // MARK: - Axis marks for granularity

    private func axisMarks(for granularity: HTTPDebugStatsGranularity) -> some AxisContent {
        switch granularity {
        case .day:
            AxisMarks(values: .stride(by: .day, count: 1)) { value in
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(date, format: .dateTime.weekday(.abbreviated))
                            .font(.caption2)
                    }
                }
                AxisGridLine()
            }
        case .hour:
            AxisMarks(values: .stride(by: .hour, count: 4)) { value in
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(date, format: .dateTime.hour().minute())
                            .font(.caption2)
                    }
                }
                AxisGridLine()
            }
        case .minute:
            AxisMarks(values: .stride(by: .minute, count: 15)) { value in
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(date, format: .dateTime.hour().minute())
                            .font(.caption2)
                    }
                }
                AxisGridLine()
            }
        case .fiveMinutes:
            AxisMarks(values: .stride(by: .hour, count: 4)) { value in
                if let date = value.as(Date.self) {
                    AxisValueLabel {
                        Text(date, format: .dateTime.hour().minute())
                            .font(.caption2)
                    }
                }
                AxisGridLine()
            }
        }
    }

    // MARK: - CSV content for ShareLink

    private var csvContent: String {
        switch exportScope {
        case .full: debugStore.csvString
        case .buckets: debugStore.csvBucketsString(granularity: granularity)
        case .sources: debugStore.csvSourceString
        }
    }

    // MARK: - Summary card

    private func summaryCard(title: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: RulyxSpacing.xs) {
            RulyxIconTile(systemImage: icon, tint: color, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(color == .primary ? Color.primary : color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, RulyxSpacing.sm)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        HTTPDebugStatsView()
            .environmentObject(HTTPRequestDebugStore.shared)
            .environmentObject(LocalizationManager.shared)
    }
}
