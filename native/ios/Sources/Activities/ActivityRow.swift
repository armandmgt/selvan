import SwiftUI

/// One activity row: sport glyph, name and "place · date", with distance,
/// moving time and climbing on the right. Reused by the Tableau de bord's
/// recent activities.
struct ActivityRow: View {
    let activity: ActivitySummary
    var timeZone: TimeZone = .current

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Sport(rawValue: activity.sport)?.symbolName ?? "bicycle")
                .font(.system(size: 17))
                .foregroundStyle(Color.accentColor)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color(.secondarySystemBackground)))
                .accessibilityLabel(Sport(rawValue: activity.sport)?.displayName ?? "")

            VStack(alignment: .leading, spacing: 2) {
                Text(activity.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(ActivityFormat.subtitle(activity, timeZone: timeZone))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 2) {
                if let distance = ActivityFormat.distance(activity.distance) {
                    Text(distance)
                        .font(.body.weight(.semibold).monospacedDigit())
                }
                Text(secondaryFigures)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("activity_row_\(activity.id)")
    }

    private var secondaryFigures: String {
        [ActivityFormat.duration(activity.movingTime), ActivityFormat.elevation(activity.totalElevationGain).map { "↑ \($0)" }]
            .compactMap { $0 }
            .joined(separator: "  ")
    }
}
