import SwiftUI
import UIKit

/// Presents the native planner full screen over the tabs.
final class PlannerViewController: UIHostingController<PlannerScreen> {
    init(api: PlannerPreviewing) {
        let model = PlannerModel(api: api)
        var close: () -> Void = {}
        super.init(rootView: PlannerScreen(model: model, onClose: { close() }))
        close = { [weak self] in self?.dismiss(animated: true) }
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    @MainActor dynamic required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// The planner's editing surface: the full-screen map, app-drawn waypoint
/// handles, and the ✕ / undo / redo / clear controls floating at the top.
struct PlannerScreen: View {
    let model: PlannerModel
    let onClose: () -> Void
    var config: MapConfig = .current
    @State private var projection = MapProjection()

    private static let mapSpace = "planner-map"

    var body: some View {
        ZStack {
            PlannerMapView(model: model, projection: projection, config: config)
                .accessibilityIdentifier("planner-map")
            handles
        }
        .coordinateSpace(name: Self.mapSpace)
        .ignoresSafeArea()
        .overlay(alignment: .top) { topControls }
        .overlay(alignment: .bottom) { summary }
    }

    // MARK: Handles

    private var handles: some View {
        ForEach(Array(model.waypoints.indices), id: \.self) { index in
            let lifted = model.dragging?.index == index
            PlannerHandle(number: index + 1, selected: model.selectedIndex == index, lifted: lifted, accent: Color(uiColor: config.accentColor))
                .position(projection.point(for: model.handlePosition(index)))
                .gesture(
                    DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.mapSpace))
                        .onChanged { value in
                            if model.dragging == nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                            model.drag(index, to: value.location, projection: projection)
                        }
                        .onEnded { value in
                            model.endDrag(index, at: value.location, projection: projection)
                        }
                )
                .onTapGesture { model.select(index) }
                .accessibilityElement()
                .accessibilityLabel("Point \(index + 1)")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("planner-waypoint-\(index + 1)")
        }
    }

    // MARK: Chrome

    private var topControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                PlannerControl(symbol: "xmark", label: "Fermer", id: "planner-close", action: onClose)
                Spacer()
                PlannerControl(symbol: "arrow.uturn.backward", label: "Annuler", id: "planner-undo", disabled: !model.canUndo) {
                    model.undo()
                }
                PlannerControl(symbol: "arrow.uturn.forward", label: "Rétablir", id: "planner-redo", disabled: !model.canRedo) {
                    model.redo()
                }
                PlannerControl(symbol: "trash", label: "Tout effacer", id: "planner-clear", disabled: model.waypoints.isEmpty) {
                    model.clear()
                }
            }
            if let index = model.selectedIndex {
                Button(role: .destructive) { model.remove(index) } label: {
                    Label("Supprimer le point \(index + 1)", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                }
                .accessibilityIdentifier("planner-delete-selected")
            }
            if let message = model.errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.red, in: Capsule())
                    .accessibilityIdentifier("planner-error")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var summary: some View {
        VStack(spacing: 8) {
            if model.waypoints.isEmpty {
                Text("Appui long sur la carte pour placer le départ")
                    .font(.footnote)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
            }
            Text(model.summary)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .accessibilityIdentifier("planner-summary")
        }
        .padding(.bottom, 24)
    }
}

private struct PlannerControl: View {
    let symbol: String
    let label: String
    let id: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
        }
        .modifier(PlannerControlStyle())
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

private struct PlannerControlStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            content.buttonStyle(.plain).background(.regularMaterial, in: Circle())
        }
    }
}

/// A 26 pt numbered dot in a 48 pt hit area. The start is drawn inverted.
private struct PlannerHandle: View {
    let number: Int
    let selected: Bool
    let lifted: Bool
    let accent: Color

    var body: some View {
        let start = number == 1
        Text("\(number)")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(start ? accent : .white)
            .frame(width: PlannerHitTest.handleDiameter, height: PlannerHitTest.handleDiameter)
            .background(start ? Color.white : accent, in: Circle())
            .overlay(Circle().stroke(selected ? Color.primary : (start ? accent : .white), lineWidth: selected ? 4 : 3))
            .shadow(radius: lifted ? 6 : 2)
            .scaleEffect(lifted ? 1.35 : 1)
            .frame(width: PlannerHitTest.handleHitSize, height: PlannerHitTest.handleHitSize)
            .contentShape(Circle())
    }
}
