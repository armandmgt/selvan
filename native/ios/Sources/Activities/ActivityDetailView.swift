import Charts
import SwiftUI
import UIKit

/// The native activity detail, for `/activities/:id` from path configuration `ios_v3` on.
final class ActivityDetailViewController: UIHostingController<ActivityDetailView> {
    static let pathConfigurationIdentifier = "activity_detail"

    private let model: ActivityDetailModel
    // A SwiftUI `.toolbar` doesn't reach Hotwire's UIKit navigation bar.
    private lazy var navItems = ActivityDetailNavItems { [weak self] url, item in
        self?.presentShareSheet(url, from: item)
    }

    init(activityID: Int, api: ActivityDetailAPI, router: NativeRouter) {
        let model = ActivityDetailModel(activityID: activityID, api: api, router: router)
        self.model = model
        super.init(rootView: ActivityDetailView(model: model))
        title = "Activité"
        observeNavItems()
        NotificationCenter.default.addObserver(self, selector: #selector(modalDismissed), name: .modalStackDidDismiss, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        model.appeared()
    }

    private func observeNavItems() {
        withObservationTracking {
            navItems.update(
                shareURL: model.shareURL,
                visibility: model.detail?.visibility ?? .private,
                enabled: model.detail != nil,
                handlers: ActivityDetailActions(
                    onVisibility: model.visibilityPicked,
                    onEdit: model.editTapped,
                    onDelete: model.deleteTapped
                )
            )
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeNavItems() }
        }
        if navigationItem.rightBarButtonItems != navItems.items {
            navigationItem.setRightBarButtonItems(navItems.items, animated: true)
        }
    }

    private func presentShareSheet(_ url: URL, from item: UIBarButtonItem) {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceItem = item
        present(sheet, animated: true)
    }

    /// Sheets don't send their presenter appearance callbacks.
    @objc private func modalDismissed() {
        if navigationController?.topViewController === self { model.modalDismissed() }
    }
}

/// Wires the stateless `ActivityDetailContent` to its model and the live map.
struct ActivityDetailView: View {
    let model: ActivityDetailModel

    var body: some View {
        ActivityDetailContent(
            phase: model.phase,
            detail: model.detail,
            streams: model.streams,
            map: model.map,
            chartMetric: model.chartMetric,
            selection: ChartSelectionState(
                scrubIndex: model.scrubIndex,
                highlightedRange: model.highlightedRange,
                onScrub: model.scrub(to:),
                onHighlight: model.highlight
            ),
            onRetry: model.retry,
            onGearTap: model.gearTapped,
            onChartMetric: { model.chartMetric = $0 },
            onForme: model.formeTapped,
            onZoneSettings: model.zoneSettingsTapped,
            confirmation: model.pendingConfirmation,
            actionError: model.actionError,
            actions: ActivityDetailActions(
                onEffort: { model.effortTapped($0) },
                onRemoval: model.removalTapped,
                onLeaderboard: model.leaderboardTapped,
                onCreateSegment: model.createSegmentTapped,
                onConfirm: model.confirm,
                onCancelConfirmation: model.cancelConfirmation,
                onDismissError: model.dismissActionError
            )
        ) { map in
            ActivityMapView(model: map)
        }
    }
}

struct ActivityDetailContent<MapSlot: View>: View {
    let phase: ActivityDetailModel.Phase
    let detail: ActivityDetail?
    let streams: ActivityStreams?
    let map: ActivityMapModel?
    var chartMetric: ChartMetric?
    var selection = ChartSelectionState()
    var timeZone: TimeZone = .current
    var onRetry: () -> Void = {}
    var onGearTap: () -> Void = {}
    var onChartMetric: (ChartMetric) -> Void = { _ in }
    var onForme: () -> Void = {}
    var onZoneSettings: () -> Void = {}
    var confirmation: ActivityDetailModel.Confirmation?
    var actionError: String?
    var actions = ActivityDetailActions()
    @ViewBuilder let mapSlot: (ActivityMapModel) -> MapSlot

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("activity_detail_loading")
            case .error:
                VStack(spacing: 16) {
                    Text("Impossible de charger l’activité.")
                        .multilineTextAlignment(.center)
                    Button("Réessayer", action: onRetry)
                        .buttonStyle(.borderedProminent)
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("activity_detail_error")
            case .content:
                if let detail { content(detail) }
            }
        }
        .background(Color(.systemBackground))
    }

    private func content(_ detail: ActivityDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(detail)

                if let gear = detail.gear {
                    Button(action: onGearTap) {
                        Label(gear.name, systemImage: ActivityDetailFormat.gearSymbol(gear.kind))
                            .font(.subheadline)
                    }
                    .accessibilityIdentifier("activity_detail_gear")
                }

                if let description = detail.description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(description)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }

                MetricsGrid(metrics: ActivityDetailFormat.metrics(detail))

                if let map {
                    mapSlot(map)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("activity_detail_map")
                }

                if let samples = ActivityDetailFormat.elevationProfile(streams) {
                    ElevationProfile(samples: ActivityDetailFormat.thinned(samples), selection: selection)
                }

                metricChart(detail)

                if let score = detail.effortScore {
                    EffortScoreSection(score: score, onForme: onForme)
                }

                if let zones = detail.heartRateZones {
                    ZonesSection(kind: .heartRate, rows: ActivityDetailFormat.zoneRows(heartRate: zones))
                } else if ActivityDetailFormat.showsMaxHeartRateHint(detail) {
                    ZoneSettingsHint(kind: .heartRate, onTap: onZoneSettings)
                }

                if let zones = detail.powerZones {
                    ZonesSection(kind: .power, rows: ActivityDetailFormat.zoneRows(power: zones))
                } else if ActivityDetailFormat.showsFTPHint(detail) {
                    ZoneSettingsHint(kind: .power, onTap: onZoneSettings)
                }

                if !detail.bestEfforts.isEmpty {
                    BestEffortsSection(
                        efforts: detail.bestEfforts,
                        running: detail.sportCategory == "running",
                        isHighlighted: isHighlighted,
                        actions: actions
                    )
                }

                let canCreateSegment = EffortFormat.canCreateSegment(detail)
                if !detail.segmentEfforts.isEmpty || canCreateSegment {
                    SegmentEffortsSection(
                        efforts: detail.segmentEfforts,
                        canCreate: canCreateSegment,
                        isHighlighted: isHighlighted,
                        actions: actions
                    )
                }
            }
            .padding(16)
            // Clears the floating tab bar's record button.
            .padding(.bottom, 72)
        }
        .accessibilityIdentifier("activity_detail")
        .alert(
            confirmation?.title ?? "",
            isPresented: Binding(get: { confirmation != nil }, set: { _ in }),
            presenting: confirmation
        ) { confirmation in
            Button(confirmation.action, role: confirmation.isDestructive ? .destructive : nil, action: actions.onConfirm)
            Button("Annuler", role: .cancel, action: actions.onCancelConfirmation)
        }
        .alert(
            actionError ?? "",
            isPresented: Binding(get: { actionError != nil }, set: { _ in }),
            actions: { Button("OK", action: actions.onDismissError) }
        )
    }

    private func isHighlighted(_ effort: any RangedEffort) -> Bool {
        EffortFormat.isHighlighted(effort, by: selection.highlightedRange, in: streams)
    }

    @ViewBuilder
    private func metricChart(_ detail: ActivityDetail) -> some View {
        let metrics = ActivityDetailFormat.chartMetrics(streams)
        if let streams, let first = metrics.first {
            MetricChartSection(
                streams: streams,
                metrics: metrics,
                metric: chartMetric.flatMap { metrics.contains($0) ? $0 : nil } ?? first,
                running: detail.sportCategory == "running",
                selection: selection,
                onMetric: onChartMetric
            )
        }
    }

    private func header(_ detail: ActivityDetail) -> some View {
        let sport = Sport(rawValue: detail.sport)
        return HStack(spacing: 12) {
            Image(systemName: sport?.symbolName ?? "bicycle")
                .font(.system(size: 20))
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.accentColor.opacity(0.12)))
                .accessibilityLabel(sport?.displayName ?? "")

            VStack(alignment: .leading, spacing: 2) {
                Text(detail.name)
                    .font(.title3.bold())
                Text(ActivityDetailFormat.subtitle(detail, timeZone: timeZone).uppercased(with: Locale(identifier: "fr_FR")))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("activity_detail_header")
    }
}

private struct MetricsGrid: View {
    let metrics: [SummaryMetric]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 1), GridItem(.flexible(), spacing: 1)], spacing: 1) {
            ForEach(metrics) { metric in
                tile(metric)
            }
            // Fills the last row, so the separator backdrop doesn't show through.
            if metrics.count.isMultiple(of: 2) == false {
                Color(.systemBackground)
            }
        }
        .background(Color(.separator))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator), lineWidth: 1))
        .accessibilityIdentifier("activity_detail_metrics")
    }

    private func tile(_ metric: SummaryMetric) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(metric.label.uppercased(with: Locale(identifier: "fr_FR")), systemImage: metric.symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(metric.value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(Color.accentColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.systemBackground))
        .accessibilityElement(children: .combine)
    }
}

private struct ElevationProfile: View {
    let samples: [ElevationSample]
    var selection = ChartSelectionState()

    /// The altitude range, with some headroom so a flat ride doesn't read as a cliff.
    private var floor: Double {
        let low = samples.map(\.altitude).min() ?? 0
        return low - margin
    }

    private var ceiling: Double {
        let high = samples.map(\.altitude).max() ?? 0
        return high + margin
    }

    private var margin: Double {
        let altitudes = samples.map(\.altitude)
        return max(((altitudes.max() ?? 0) - (altitudes.min() ?? 0)) * 0.1, 10)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PROFIL ALTIMÉTRIQUE")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Chart {
                if let xs = selection.highlightedXs(samples) {
                    RectangleMark(xStart: .value("Début", xs.lowerBound), xEnd: .value("Fin", xs.upperBound))
                        .foregroundStyle(Color.accentColor.opacity(0.12))
                }
                ForEach(samples, id: \.index) { sample in
                    AreaMark(
                        x: .value("Distance", sample.distance),
                        yStart: .value("Altitude", floor),
                        yEnd: .value("Altitude", sample.altitude)
                    )
                    .foregroundStyle(Color.accentColor.opacity(0.2))
                    LineMark(x: .value("Distance", sample.distance), y: .value("Altitude", sample.altitude))
                        .foregroundStyle(Color.accentColor)
                }
                if let x = ChartSelection.position(of: selection.scrubIndex, in: samples) {
                    RuleMark(x: .value("Distance", x))
                        .foregroundStyle(Color.secondary)
                }
            }
            .chartYScale(domain: floor...ceiling)
            .chartXScale(domain: 0...(samples.last?.distance ?? 0))
            .chartXAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let km = value.as(Double.self) { Text("\(km.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))) km") }
                    }
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let meters = value.as(Double.self) { Text("\(Int(meters)) m") }
                    }
                }
            }
            .chartXSelection(value: selection.scrubBinding(samples))
            .chartXSelection(range: selection.rangeBinding(samples))
            .frame(height: 160)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Profil altimétrique")
        .accessibilityIdentifier("activity_detail_elevation")
    }
}
