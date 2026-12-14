import SwiftUI

/// The detail's effort lists and its nav-bar actions. Stateless: taps go to closures.

/// Everything the rider can do on the detail beyond scrubbing the charts.
struct ActivityDetailActions {
    var onEffort: (any RangedEffort) -> Void = { _ in }
    var onRemoval: (ActivityDetail.BestEffort) -> Void = { _ in }
    var onLeaderboard: (ActivityDetail.SegmentEffort) -> Void = { _ in }
    var onCreateSegment: () -> Void = {}
    var onVisibility: (ActivityVisibility) -> Void = { _ in }
    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}
    var onConfirm: () -> Void = {}
    var onCancelConfirmation: () -> Void = {}
    var onDismissError: () -> Void = {}
}

struct BestEffortsSection: View {
    let efforts: [ActivityDetail.BestEffort]
    let running: Bool
    var isHighlighted: (any RangedEffort) -> Bool = { _ in false }
    var actions = ActivityDetailActions()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MEILLEURS EFFORTS")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            EffortList(efforts) { effort in
                EffortRow(
                    highlighted: isHighlighted(effort),
                    dimmed: effort.removed,
                    onTap: { actions.onEffort(effort) }
                ) {
                    Text(EffortFormat.label(effort)).font(.subheadline.weight(.semibold))
                    Text(EffortFormat.value(effort)).font(.subheadline.monospacedDigit())
                    if let rate = EffortFormat.rate(effort, running: running) {
                        Text(rate).font(.caption).foregroundStyle(.secondary)
                    }
                    if effort.removed {
                        Text("Retiré").font(.caption.italic())
                    } else if let rank = EffortFormat.rank(effort.rank) {
                        RankBadge(rank: rank, first: effort.rank == 1)
                    }
                } trailing: {
                    Button(effort.removed ? "Rétablir" : "Retirer") { actions.onRemoval(effort) }
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier("activity_detail_effort_removal_\(effort.id)")
                }
                .accessibilityIdentifier("activity_detail_best_effort_\(effort.id)")
            }
        }
        .accessibilityIdentifier("activity_detail_best_efforts")
    }
}

struct SegmentEffortsSection: View {
    let efforts: [ActivityDetail.SegmentEffort]
    let canCreate: Bool
    var isHighlighted: (any RangedEffort) -> Bool = { _ in false }
    var actions = ActivityDetailActions()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("SEGMENTS")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if canCreate {
                    Button("Créer un segment", action: actions.onCreateSegment)
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier("activity_detail_create_segment")
                }
            }
            if efforts.isEmpty {
                Text("Aucun segment parcouru.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                EffortList(efforts) { effort in
                    EffortRow(highlighted: isHighlighted(effort), dimmed: false, onTap: { actions.onEffort(effort) }) {
                        Text(effort.name).font(.subheadline.weight(.semibold))
                        Text(EffortFormat.time(effort.elapsedSeconds)).font(.subheadline.monospacedDigit())
                        if let rank = EffortFormat.rank(effort.rank) {
                            RankBadge(rank: rank, first: effort.rank == 1)
                        }
                        if effort.isPrivate {
                            Text("Privé")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .overlay(Capsule().stroke(Color(.separator)))
                        }
                    } trailing: {
                        Button("Classement") { actions.onLeaderboard(effort) }
                            .font(.caption.weight(.semibold))
                            .accessibilityIdentifier("activity_detail_leaderboard_\(effort.segmentId)")
                    }
                }
            }
        }
        .accessibilityIdentifier("activity_detail_segment_efforts")
    }
}

/// Rows in one rounded, divided box, like the web's lists.
private struct EffortList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let row: (Item) -> Row

    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.row = row
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id { Divider() }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator), lineWidth: 1))
    }
}

private struct EffortRow<Content: View, Trailing: View>: View {
    let highlighted: Bool
    let dimmed: Bool
    let onTap: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onTap) {
                HStack(spacing: 10) { content }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(highlighted ? .isSelected : [])
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .opacity(dimmed ? 0.5 : 1)
        .background(highlighted ? Color.accentColor.opacity(0.15) : Color.clear)
    }
}

private struct RankBadge: View {
    let rank: String
    let first: Bool

    var body: some View {
        Text(rank)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(first ? Color(hex: 0xFACC15) : Color(.tertiarySystemFill)))
            .foregroundStyle(first ? Color.black : Color.primary)
    }
}

/// The nav bar's share button (only with a share link) and "⋯" menu: visibility,
/// Modifier, Supprimer.
struct ActivityDetailNavButtons: View {
    let shareURL: URL?
    let visibility: ActivityVisibility
    var actions = ActivityDetailActions()

    var body: some View {
        HStack(spacing: 16) {
            if let shareURL {
                ShareLink(item: shareURL) {
                    Label("Partager", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("activity_detail_share")
            }
            Menu {
                Picker("Visibilité", selection: Binding(get: { visibility }, set: actions.onVisibility)) {
                    ForEach(ActivityVisibility.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                Button("Modifier", systemImage: "pencil", action: actions.onEdit)
                Button("Supprimer", systemImage: "trash", role: .destructive, action: actions.onDelete)
            } label: {
                Label("Actions", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("activity_detail_actions")
        }
        .labelStyle(.iconOnly)
    }
}

extension ActivityDetailModel.Confirmation {
    var title: String {
        switch self {
        case .removeEffort: "Retirer cet effort de vos records ?"
        case .restoreEffort: "Rétablir cet effort dans vos records ?"
        case .delete: "Voulez-vous vraiment supprimer cette activité ?"
        }
    }

    var action: String {
        switch self {
        case .removeEffort: "Retirer"
        case .restoreEffort: "Rétablir"
        case .delete: "Supprimer"
        }
    }

    var isDestructive: Bool {
        if case .restoreEffort = self { return false }
        return true
    }
}

extension ActivityDetail.BestEffort: Identifiable {}
extension ActivityDetail.SegmentEffort: Identifiable {}
