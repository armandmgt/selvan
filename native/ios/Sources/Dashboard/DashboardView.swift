import HotwireNative
import SwiftUI
import UIKit

/// The native Tableau de bord tab root, where the path configuration (`ios_v5`
/// on) maps `/` to it.
final class DashboardViewController: TabRootViewController<DashboardView>, PathConfigurationIdentifiable {
    static var pathConfigurationIdentifier: String { "dashboard" }

    init(api: DashboardAPI, router: NativeRouter, badge: BadgeRefetching) {
        let model = DashboardModel(api: api, router: router, badge: badge)
        super.init(tab: .dashboard, model: model, rootView: DashboardView(model: model))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Wires the stateless `DashboardContent` to its `DashboardModel`.
struct DashboardView: View {
    let model: DashboardModel

    var body: some View {
        DashboardContent(
            phase: model.phase,
            dashboard: model.dashboard,
            period: model.period,
            namings: model.namings,
            scrollToTopRequests: model.scrollToTopRequests,
            actions: DashboardActions(
                onRefresh: { await model.pulledToRefresh() },
                onRetry: model.retry,
                onPeriod: model.periodPicked,
                onDraft: model.draftChanged,
                onSaveName: model.saveName,
                onComponent: model.componentTapped,
                onActivity: model.activityTapped,
                onAllRecords: model.allRecordsTapped
            )
        )
    }
}

struct DashboardActions {
    var onRefresh: () async -> Void = {}
    var onRetry: () -> Void = {}
    var onPeriod: (PeriodKey) -> Void = { _ in }
    var onDraft: (Int, String) -> Void = { _, _ in }
    var onSaveName: (Int) -> Void = { _ in }
    var onComponent: (Dashboard.OverdueComponent) -> Void = { _ in }
    var onActivity: (Int) -> Void = { _ in }
    var onAllRecords: () -> Void = {}
}

struct DashboardContent: View {
    private static let topID = "top"

    let phase: DashboardModel.Phase
    let dashboard: Dashboard?
    var period: PeriodKey = .week
    var namings: [Int: DashboardModel.Naming] = [:]
    var scrollToTopRequests = 0
    var timeZone: TimeZone = .current
    var actions = DashboardActions()

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("dashboard_loading")
            case .error:
                VStack(spacing: 16) {
                    Text("Impossible de charger le tableau de bord.")
                        .multilineTextAlignment(.center)
                    Button("Réessayer", action: actions.onRetry)
                        .buttonStyle(.borderedProminent)
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("dashboard_error")
            case .content:
                if let dashboard { content(dashboard) }
            }
        }
        .background(Color(.systemBackground))
    }

    private func content(_ dashboard: Dashboard) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !dashboard.awaitingName.isEmpty {
                        NamePromptsSection(rows: dashboard.awaitingName, namings: namings, timeZone: timeZone, actions: actions)
                    }
                    if !dashboard.overdueComponents.isEmpty {
                        OverdueComponentsSection(components: dashboard.overdueComponents, onTap: actions.onComponent)
                    }

                    Text("Bonjour")
                        .font(.title.weight(.heavy))
                        .accessibilityAddTraits(.isHeader)

                    Picker("Période", selection: Binding(get: { period }, set: actions.onPeriod)) {
                        ForEach(PeriodKey.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("dashboard_period")

                    if let totals = dashboard.period(period) {
                        PeriodPanel(period: totals, labels: DashboardFormat.labels(period, buckets: totals.buckets))
                    }
                    if period == .all, dashboard.records.cycling != nil || dashboard.records.running != nil {
                        RecordsSection(records: dashboard.records, actions: actions)
                    }
                    recent(dashboard.recent)
                }
                .padding(16)
                // Clears the floating tab bar's record button.
                .padding(.bottom, 72)
                .id(Self.topID)
            }
            .accessibilityIdentifier("dashboard")
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await actions.onRefresh() }
            .onChange(of: scrollToTopRequests) {
                withAnimation { proxy.scrollTo(Self.topID, anchor: .top) }
            }
        }
    }

    private func recent(_ activities: [ActivitySummary]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Activités récentes")
            if activities.isEmpty {
                Text("Aucune activité pour le moment.")
                    .foregroundStyle(.secondary)
            }
            ForEach(activities) { activity in
                Button { actions.onActivity(activity.id) } label: { ActivityRow(activity: activity, timeZone: timeZone) }
                    .buttonStyle(.plain)
            }
        }
    }
}

private struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased(with: Locale(identifier: "fr_FR")))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct PromptCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(tint)
            }
            .font(.headline)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }
}

private struct NamePromptsSection: View {
    let rows: [Dashboard.AwaitingName]
    let namings: [Int: DashboardModel.Naming]
    let timeZone: TimeZone
    let actions: DashboardActions

    var body: some View {
        PromptCard(title: "Vos dernières sorties", symbol: "pencil", tint: .accentColor) {
            Text("Donnez-leur un petit nom pour les retrouver plus facilement.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(rows) { row in
                prompt(row, naming: namings[row.id] ?? DashboardModel.Naming())
            }
        }
    }

    private func prompt(_ row: Dashboard.AwaitingName, naming: DashboardModel.Naming) -> some View {
        let sport = Sport(rawValue: row.sport)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: sport?.symbolName ?? "bicycle")
                    .accessibilityLabel(sport?.displayName ?? "")
                Text(DashboardFormat.awaitingName(row, timeZone: timeZone))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Ex : Sortie du matin", text: Binding(
                    get: { naming.draft },
                    set: { actions.onDraft(row.id, $0) }
                ))
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .onSubmit { actions.onSaveName(row.id) }
                .accessibilityIdentifier("dashboard_name_field_\(row.id)")

                Button("Enregistrer") { actions.onSaveName(row.id) }
                    .buttonStyle(.borderedProminent)
                    .disabled(naming.saving)
                    .accessibilityIdentifier("dashboard_name_save_\(row.id)")
            }

            if let error = naming.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("dashboard_name_error_\(row.id)")
            }
        }
    }
}

private struct OverdueComponentsSection: View {
    let components: [Dashboard.OverdueComponent]
    let onTap: (Dashboard.OverdueComponent) -> Void

    var body: some View {
        PromptCard(title: "Entretien à prévoir", symbol: "wrench", tint: .red) {
            ForEach(components) { component in
                Button { onTap(component) } label: {
                    HStack(spacing: 8) {
                        Text("\(Text(component.gearName).fontWeight(.semibold)) · \(DashboardFormat.component(component))")
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dashboard_component_\(component.id)")
            }
        }
    }
}

private struct PeriodPanel: View {
    let period: Dashboard.Period
    let labels: PeriodLabels

    var body: some View {
        VStack(spacing: 14) {
            hero
            strip
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle(labels.hero)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(DashboardFormat.kilometers(period.distance))
                            .font(.system(size: 40, weight: .heavy).monospacedDigit())
                            .foregroundStyle(Color.accentColor)
                        Text("km")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                        if let delta = period.deltaPct {
                            DeltaChip(percent: delta).padding(.leading, 4)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("dashboard_distance")
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 0) {
                        Text(DashboardFormat.grouped(period.activeCount))
                        if let total = labels.total {
                            Text(" / \(total)").foregroundStyle(.secondary)
                        }
                    }
                    .font(.title2.weight(.heavy).monospacedDigit())
                    Text(labels.active)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }

            PeriodBars(bars: DashboardFormat.bars(period.buckets))
                .padding(.top, 8)
                .accessibilityElement()
                .accessibilityLabel("Distance, \(labels.chart)")

            HStack {
                Text(labels.rangeStart).foregroundStyle(.secondary)
                Spacer()
                Text(labels.rangeEnd).foregroundStyle(.secondary)
            }
            .font(.caption2)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor.opacity(0.3), lineWidth: 1))
    }

    private var strip: some View {
        HStack(spacing: 0) {
            stat(DashboardFormat.grouped(period.count), label: period.count == 1 ? "Sortie" : "Sorties")
            Divider()
            stat(DashboardFormat.hours(period.movingTime), label: "Temps")
            Divider()
            stat("\(DashboardFormat.grouped(Int(period.elevationGain.rounded()))) m", label: "D+")
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator), lineWidth: 1))
    }

    private func stat(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title3.weight(.heavy).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            SectionTitle(label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .accessibilityElement(children: .combine)
    }
}

private struct DeltaChip: View {
    let percent: Int

    private var isUp: Bool { percent >= 0 }
    private var color: Color { isUp ? .green : .red }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: isUp ? "arrow.up.right" : "arrow.down.right")
            Text("\(abs(percent)) %")
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.15)))
        .accessibilityElement()
        .accessibilityLabel("\(isUp ? "en hausse" : "en baisse") de \(abs(percent)) %")
    }
}

private struct PeriodBars: View {
    private static let height = 78.0

    let bars: [DashboardBar]

    var body: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
                    .fill(color(bar.state))
                    .frame(height: Self.height * bar.height)
            }
        }
        .frame(height: Self.height, alignment: .bottom)
    }

    private func color(_ state: DashboardBar.State) -> Color {
        switch state {
        case .current: .accentColor
        case .active: .accentColor.opacity(0.4)
        case .empty: Color(.systemFill)
        }
    }
}

private struct RecordsSection: View {
    let records: Dashboard.Records
    let actions: DashboardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Records personnels")
                Spacer()
                Button("Tous les records", action: actions.onAllRecords)
                    .font(.subheadline)
                    .accessibilityIdentifier("dashboard_all_records")
            }
            if let cycling = records.cycling {
                card("Cyclisme", symbol: "bicycle", rows: DashboardFormat.records(cycling, showsElevation: true))
            }
            if let running = records.running {
                card("Course", symbol: "figure.run", rows: DashboardFormat.records(running, showsElevation: false))
            }
        }
    }

    private func card(_ title: String, symbol: String, rows: [RecordRow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(Color.accentColor)
            }
            .font(.subheadline.weight(.bold))
            .padding(.bottom, 8)

            ForEach(rows) { row in
                Divider()
                Button { actions.onActivity(row.activityID) } label: {
                    HStack(spacing: 12) {
                        Text(row.label).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text(row.value)
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundStyle(Color.accentColor)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding([.horizontal, .top], 14)
        .padding(.bottom, 4)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator), lineWidth: 1))
    }
}
