import Charts
import SwiftUI

/// The detail sections below the elevation profile: the metric chart, the
/// effort score and the zones. Stateless: selection and taps go to closures.

/// What a chart shares with the map and the other chart, as stream indices.
struct ChartSelectionState {
    var scrubIndex: Int?
    var highlightedRange: ClosedRange<Int>?
    var onScrub: (Int?) -> Void = { _ in }
    var onHighlight: (ClosedRange<Int>?) -> Void = { _ in }

    func scrubBinding(_ samples: [some IndexedSample]) -> Binding<Double?> {
        Binding(
            get: { ChartSelection.position(of: scrubIndex, in: samples) },
            set: { onScrub(ChartSelection.index(at: $0, in: samples)) }
        )
    }

    func rangeBinding(_ samples: [some IndexedSample]) -> Binding<ClosedRange<Double>?> {
        Binding(
            get: { highlightedXs(samples) },
            set: { onHighlight(ChartSelection.range($0, in: samples)) }
        )
    }

    func highlightedXs(_ samples: [some IndexedSample]) -> ClosedRange<Double>? {
        guard let range = highlightedRange else { return nil }
        let xs = samples.filter { range.contains($0.index) }.map(\.x)
        guard let low = xs.first, let high = xs.last else { return nil }
        return low...high
    }
}

struct MetricChartSection: View {
    let streams: ActivityStreams
    let metrics: [ChartMetric]
    let metric: ChartMetric
    let running: Bool
    var selection = ChartSelectionState()
    var onMetric: (ChartMetric) -> Void = { _ in }

    private var samples: [ChartSample] { ActivityDetailFormat.thinned(ActivityDetailFormat.chartSamples(streams, metric)) }

    var body: some View {
        let samples = samples
        let unit = metric.unit(running: running)
        VStack(alignment: .leading, spacing: 8) {
            if metrics.count > 1 {
                Picker("Série", selection: Binding(get: { metric }, set: onMetric)) {
                    ForEach(metrics) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("activity_detail_chart_picker")
            } else {
                Text(metric.label.uppercased(with: Locale(identifier: "fr_FR")))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Chart {
                if let xs = selection.highlightedXs(samples) {
                    RectangleMark(xStart: .value("Début", xs.lowerBound), xEnd: .value("Fin", xs.upperBound))
                        .foregroundStyle(metric.color.opacity(0.12))
                }
                ForEach(samples, id: \.index) { sample in
                    AreaMark(x: .value("Temps", sample.x), y: .value(metric.label, sample.value))
                        .foregroundStyle(metric.color.opacity(0.15))
                    LineMark(x: .value("Temps", sample.x), y: .value(metric.label, sample.value))
                        .foregroundStyle(metric.color)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                if let x = ChartSelection.position(of: selection.scrubIndex, in: samples),
                   let sample = samples.first(where: { $0.x == x }) {
                    RuleMark(x: .value("Temps", x))
                        .foregroundStyle(Color.secondary)
                        .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            Text("\(sample.value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))) \(unit)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(.secondarySystemBackground)))
                        }
                }
            }
            .chartXScale(domain: 0...(samples.last?.x ?? 0))
            .chartXAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let seconds = value.as(Double.self) { Text(ActivityDetailFormat.elapsed(seconds)) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let number = value.as(Double.self) { Text("\(Int(number)) \(unit)") }
                    }
                }
            }
            .chartXSelection(value: selection.scrubBinding(samples))
            .chartXSelection(range: selection.rangeBinding(samples))
            .frame(height: 200)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Graphique \(metric.label)")
        }
        .accessibilityIdentifier("activity_detail_chart")
    }
}

extension ChartMetric {
    /// The web chart's dataset colours.
    var color: Color {
        switch self {
        case .speed: Color(hex: 0x3B82F6)
        case .cadence: Color(hex: 0x10B981)
        case .power: Color(hex: 0xF59E0B)
        case .heartRate: Color(hex: 0xEF4444)
        }
    }
}

struct EffortScoreSection: View {
    let score: ActivityDetail.EffortScore
    var onForme: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("SCORE D’EFFORT")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(ActivityDetailFormat.effortValue(score))
                .font(.title2.weight(.heavy).monospacedDigit())
            if let band = ActivityDetailFormat.effortBand(score) {
                Text(band)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            }
            Spacer(minLength: 8)
            Button("Voir ma forme", action: onForme)
                .font(.subheadline)
                .accessibilityIdentifier("activity_detail_forme")
        }
        .accessibilityIdentifier("activity_detail_effort")
    }
}

enum ZonesKind {
    case heartRate
    case power

    var title: String {
        switch self {
        case .heartRate: "ZONES DE FRÉQUENCE CARDIAQUE"
        case .power: "ZONES DE PUISSANCE"
        }
    }

    var rangeHeader: String {
        switch self {
        case .heartRate: "Plage (bpm)"
        case .power: "Plage (W)"
        }
    }

    /// The web's `hr-zone-*` / `power-zone-*` colours, Z1 first.
    var colors: [Color] {
        switch self {
        case .heartRate: [0x9CA3AF, 0x3B82F6, 0x10B981, 0xF59E0B, 0xEF4444].map { Color(hex: $0) }
        case .power: [0x9CA3AF, 0x3B82F6, 0x10B981, 0xFACC15, 0xF59E0B, 0xEF4444, 0x8B5CF6].map { Color(hex: $0) }
        }
    }

    func color(_ zone: Int) -> Color {
        colors.indices.contains(zone - 1) ? colors[zone - 1] : .gray
    }
}

struct ZonesSection: View {
    let kind: ZonesKind
    let rows: [ZoneRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kind.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            stackedBar

            VStack(spacing: 6) {
                row(
                    header("ZONE"),
                    header(kind.rangeHeader.uppercased(with: Locale(identifier: "fr_FR"))),
                    header("TEMPS"),
                    header("%")
                )

                ForEach(rows) { zone in
                    row(
                        HStack(spacing: 8) {
                            Circle().fill(kind.color(zone.zone)).frame(width: 10, height: 10)
                            Text(zone.label).lineLimit(1).minimumScaleFactor(0.8)
                        },
                        Text(zone.range),
                        Text(zone.time),
                        Text("\(zone.percent) %")
                    )
                    .font(.subheadline.monospacedDigit())
                }
            }
        }
        .accessibilityIdentifier(kind == .heartRate ? "activity_detail_hr_zones" : "activity_detail_power_zones")
    }

    /// Styled per label: `.secondary` set on the whole row renders its text with
    /// anti-aliasing that drifts between runs, which fails the image snapshots.
    private func header(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    /// Fixed-width columns: each row lays out on its own in one pass, so
    /// snapshots never catch a column mid-resize as they can with `Grid`.
    private func row(_ zone: some View, _ range: some View, _ time: some View, _ percent: some View) -> some View {
        HStack(spacing: 8) {
            zone.frame(maxWidth: .infinity, alignment: .leading)
            range.frame(width: 72, alignment: .trailing)
            time.frame(width: 44, alignment: .trailing)
            percent.frame(width: 40, alignment: .trailing)
        }
    }

    private var stackedBar: some View {
        ProportionalRow(weights: rows.filter { $0.percent > 0 }.map { Double($0.percent) }) {
            ForEach(rows.filter { $0.percent > 0 }) { row in
                kind.color(row.zone)
            }
        }
        .frame(height: 12)
        .background(Color(.tertiarySystemFill))
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// Lays its subviews side by side, each as wide as its share of `weights`, in one
/// layout pass (a `GeometryReader` needs two, which a snapshot can catch halfway).
private struct ProportionalRow: Layout {
    let weights: [Double]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // Rounded percentages don't always add up to 100.
        let total = max(weights.reduce(0, +), 1)
        var x = bounds.minX
        for (subview, weight) in zip(subviews, weights) {
            let width = bounds.width * weight / total
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }
}

/// "Set your max HR / FTP in your profile", pushing the profile settings.
struct ZoneSettingsHint: View {
    let kind: ZonesKind
    var onTap: () -> Void = {}

    var body: some View {
        Button(action: onTap) {
            text
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(kind == .heartRate ? "activity_detail_max_hr_hint" : "activity_detail_ftp_hint")
    }

    private var text: Text {
        let link = Text("votre profil").foregroundStyle(Color.accentColor)
        return switch kind {
        case .heartRate: Text("Définissez votre FC max dans \(link) pour voir vos zones d’entraînement.")
        case .power: Text("Définissez votre FTP dans \(link) pour voir vos zones de puissance.")
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
