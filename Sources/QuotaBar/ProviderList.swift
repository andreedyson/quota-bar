import QuotaBarCore
import SwiftUI

/// The visible providers. Drag a row to reorder; the pinned one always stays on top.
struct ProviderList: View {
    let store: AppStore
    let sync: UsageSync
    let controller: NotchController

    private struct Drag {
        var id: UUID
        var offset: CGFloat
        /// Row positions when the drag began. The live ones move along with the dragged row.
        var frames: [UUID: CGRect]
        var target: UUID?

        /// Where the row will land: past the target when moving down, before it when moving up.
        var dropY: CGFloat? {
            guard let target = target.flatMap({ frames[$0] }), let own = frames[id] else { return nil }
            return target.midY > own.midY ? target.maxY : target.minY
        }
    }

    @ViewState private var frames: [UUID: CGRect] = [:]
    @ViewState private var drag: Drag?

    private static let space = "providers"

    var body: some View {
        let providers = store.state.visibleProviders
        let movable = providers.map(\.id).filter { $0 != store.state.pinnedID }

        VStack(spacing: 0) {
            ForEach(Array(providers.enumerated()), id: \.element.id) { index, provider in
                let isDragged = drag?.id == provider.id
                VStack(spacing: 0) {
                    if index > 0 {
                        Hairline().padding(.horizontal, 10).opacity(isDragged ? 0 : 1)
                    }
                    row(provider, movable: movable)
                        .background {
                            if isDragged {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color(white: 0.13))
                                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                            }
                        }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: {
                    frames[provider.id] = $0
                }
                .offset(y: isDragged ? drag?.offset ?? 0 : 0)
                .zIndex(isDragged ? 1 : 0)
                .gesture(reorder(provider.id, movable), isEnabled: canMove(provider.id, movable))
            }
        }
        // Above every row, so the dragged one never covers it.
        .overlay(alignment: .top) {
            if let dropY = drag?.dropY {
                Capsule().fill(.white).frame(height: 2).padding(.horizontal, 10).offset(y: dropY - 1)
            }
        }
        .coordinateSpace(.named(Self.space))
    }

    private func row(_ provider: Provider, movable: [UUID]) -> some View {
        let index = movable.firstIndex(of: provider.id)
        return ProviderSection(
            store: store,
            sync: sync,
            provider: provider,
            isRecommended: store.recommendation.providerID == provider.id
                && store.recommendation.kind != .wait
                && store.recommendation.kind != .setUp,
            canReorder: canMove(provider.id, movable),
            onEdit: { withAnimation(.drawer) { store.expandedID = provider.id } }
        )
        .accessibilityActions {
            if let index, index > 0 {
                Button("Move Up") { move(provider.id, to: movable[index - 1]) }
            }
            if let index, index < movable.count - 1 {
                Button("Move Down") { move(provider.id, to: movable[index + 1]) }
            }
        }
    }

    private func canMove(_ id: UUID, _ movable: [UUID]) -> Bool { movable.count > 1 && movable.contains(id) }

    private func reorder(_ id: UUID, _ movable: [UUID]) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
            .onChanged { value in
                var next = drag ?? Drag(id: id, offset: 0, frames: frames)
                next.offset = value.translation.height
                next.target = Reorder.target(dragging: id, pointerY: value.location.y, middles: movable.compactMap { row in
                    next.frames[row].map { (row, $0.midY) }
                })
                drag = next
                controller.isDragging = true
            }
            .onEnded { _ in
                let target = drag?.target
                withAnimation(.drawer) {
                    drag = nil
                    if let target { store.move(id, to: target) }
                }
                controller.endDrag()
            }
    }

    private func move(_ id: UUID, to target: UUID) {
        withAnimation(.drawer) { store.move(id, to: target) }
    }
}
