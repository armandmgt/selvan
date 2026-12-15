import Charts
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Where the planner's bottom sheet rests.
enum PlannerDetent: CaseIterable {
    case peek, medium, large

    /// Distance, D+ and Enregistrer, above the home indicator.
    static let peekHeight: CGFloat = 130

    /// The sheet's height in a container of `height` with `bottomInset` of safe area.
    func height(in height: CGFloat, topInset: CGFloat, bottomInset: CGFloat) -> CGFloat {
        switch self {
        case .peek: Self.peekHeight + bottomInset
        case .medium: height / 2
        case .large: height - topInset - 12
        }
    }

    /// The detent nearest to a sheet dragged to `height`, leaning towards the
    /// direction of a flick.
    static func nearest(to height: CGFloat, velocity: CGFloat, heights: (PlannerDetent) -> CGFloat) -> PlannerDetent {
        let projected = height - velocity * 0.15
        return allCases.min { abs(heights($0) - projected) < abs(heights($1) - projected) } ?? .peek
    }
}

/// The planner's bottom sheet, drawn in the planner's own view rather than
/// presented: Maestro can't see a presented sheet (SwiftUI's or UIKit's), and
/// above it the map stays interactive. Drag the top to move between detents.
/// Peek: the routed distance, D+ and Enregistrer. Medium and large add the
/// name, the sport, the elevation profile and the GPX import.
struct PlannerSheet: View {
    @Bindable var model: PlannerModel
    @Binding var detent: PlannerDetent
    let heights: (PlannerDetent) -> CGFloat
    let accent: Color
    let onSaved: (Int) -> Void
    @State private var dragOffset: CGFloat = 0
    @State private var isPickingGPX = false
    @FocusState private var isNameFocused: Bool

    static let sports: [Sport] = [.bike, .gravelRide, .mountainBikeRide, .eBikeRide, .run, .trailRun, .walk, .hike]
    private static let gpx = UTType(filenameExtension: "gpx", conformingTo: .xml) ?? .xml
    private static let shape = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                grabber
                header.padding(.horizontal, 20)
            }
            .contentShape(Rectangle())
            .gesture(drag)

            ScrollView {
                details
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(detent == .peek)
        }
        .frame(maxWidth: .infinity)
        .frame(height: max(heights(detent) - dragOffset, heights(.peek)), alignment: .top)
        .clipShape(Self.shape)
        .background(Self.shape.fill(Color(uiColor: .systemBackground)).shadow(color: .black.opacity(0.15), radius: 10, y: -2))
        .fileImporter(isPresented: $isPickingGPX, allowedContentTypes: [Self.gpx, .xml]) { result in
            guard case .success(let url) = result, let file = Self.read(url) else { return }
            Task { await model.importGPX(file, filename: url.lastPathComponent) }
        }
        .onChange(of: model.isNameMissing) { _, missing in
            guard missing else { return }
            isNameFocused = true
        }
        .onChange(of: isNameFocused) { _, focused in
            // Clear of the keyboard.
            if focused { move(to: .large) }
        }
    }

    private func move(to next: PlannerDetent) {
        withAnimation(.snappy) {
            detent = next
            dragOffset = 0
        }
    }

    private var drag: some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { dragOffset = $0.translation.height }
            .onEnded { value in
                isNameFocused = false
                move(to: PlannerDetent.nearest(
                    to: heights(detent) - value.translation.height,
                    velocity: value.velocity.height,
                    heights: heights
                ))
            }
    }

    private var grabber: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.45))
            .frame(width: 36, height: 5)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { move(to: detent == .peek ? .medium : .peek) }
            .accessibilityElement()
            .accessibilityLabel(detent == .peek ? "Agrandir le panneau" : "Réduire le panneau")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("planner-sheet-grabber")
    }

    // MARK: Peek

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.summary)
                    .font(.headline.monospacedDigit())
                    .accessibilityIdentifier("planner-summary")
                Text(model.waypoints.isEmpty ? "Appui long sur la carte pour placer le départ" : elevationGain)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("planner-elevation")
            }
            Spacer(minLength: 0)
            Button {
                Task {
                    if let id = await model.save() { onSaved(id) }
                }
            } label: {
                ZStack {
                    Text("Enregistrer").opacity(model.isSaving ? 0 : 1)
                    if model.isSaving { ProgressView() }
                }
                .font(.body.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .modifier(PlannerPrimaryButtonStyle(accent: accent))
            .disabled(!model.canSave)
            .accessibilityIdentifier("planner-save")
        }
    }

    private var elevationGain: String {
        guard let gain = model.elevationGainMeters else { return "D+ —" }
        return "D+ \(Int(gain.rounded())) m"
    }

    // MARK: Medium and large

    private var details: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Nom").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                TextField("Nom du parcours", text: $model.name)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .focused($isNameFocused)
                    .accessibilityIdentifier("planner-name")
                if model.isNameMissing {
                    Text("Donnez un nom au parcours pour l'enregistrer.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("planner-name-missing")
                }
            }

            HStack {
                Text("Sport").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Picker("Sport", selection: Binding(get: { model.sport }, set: model.setSport)) {
                    ForEach(Self.sports, id: \.rawValue) { sport in
                        Text(sport.displayName).tag(sport.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(accent)
                .accessibilityIdentifier("planner-sport")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Profil").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                PlannerElevationProfile(samples: model.elevationSamples, accent: accent)
                    .frame(height: 120)
            }

            Button {
                isPickingGPX = true
            } label: {
                HStack {
                    Label("Importer un GPX", systemImage: "square.and.arrow.down")
                    if model.isImporting {
                        Spacer()
                        ProgressView()
                    }
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
            .tint(accent)
            .disabled(model.isImporting)
            .accessibilityIdentifier("planner-import")
        }
    }

    private static func read(_ url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
}

/// Altitude against kilometres, or a hint until a route has one.
struct PlannerElevationProfile: View {
    let samples: [RouteElevationSample]
    let accent: Color

    var body: some View {
        if samples.count >= 2 {
            let altitudes = samples.map(\.altitude)
            let low = (altitudes.min() ?? 0) - 10
            let high = (altitudes.max() ?? 0) + 10
            Chart(Array(samples.enumerated()), id: \.offset) { _, sample in
                AreaMark(
                    x: .value("Distance", sample.distance / 1000),
                    yStart: .value("Base", low),
                    yEnd: .value("Altitude", sample.altitude)
                )
                .foregroundStyle(accent.opacity(0.15))
                LineMark(x: .value("Distance", sample.distance / 1000), y: .value("Altitude", sample.altitude))
                    .foregroundStyle(accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartYScale(domain: low...high)
            .chartXAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel { if let km = value.as(Double.self) { Text("\(km.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR")))) km") } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel { if let m = value.as(Double.self) { Text("\(Int(m)) m") } }
                }
            }
            .accessibilityIdentifier("planner-profile")
        } else {
            Text("Le profil s'affiche une fois l'itinéraire calculé.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

private struct PlannerPrimaryButtonStyle: ViewModifier {
    let accent: Color

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).tint(accent)
        } else {
            content.buttonStyle(.borderedProminent).tint(accent)
        }
    }
}
