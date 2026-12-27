import SwiftUI

enum ScrollSurface { case standard, native }

extension View {
    func workspaceScrolling(_ surface: ScrollSurface = .standard, clearance: CGFloat = 0) -> some View {
        modifier(WorkspaceScrolling(surface: surface, clearance: clearance))
    }
}

private struct WorkspaceScrolling: ViewModifier {
    let surface: ScrollSurface
    let clearance: CGFloat
    @State private var native = NativeScrollTarget()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(edge: .top)
    @State private var metrics = ScrollMetrics()
    @State private var hovered = false
    @State private var scrolling = false
    @State private var dragStart: CGFloat?

    @ViewBuilder private func measured(_ content: Content) -> some View {
        if surface == .native {
            content.background {
                NativeScrollProbe(target: native, metrics: $metrics)
            }
        } else {
            content
                .scrollPosition($position)
                .onScrollGeometryChange(for: ScrollMetrics.self) { geometry in
                    ScrollMetrics(
                        height: geometry.containerSize.height,
                        content: geometry.contentSize.height + geometry.contentInsets.top
                            + geometry.contentInsets.bottom,
                        offset: geometry.contentOffset.y + geometry.contentInsets.top)
                } action: { _, value in
                    metrics = value
                }
                .onScrollPhaseChange { _, phase in scrolling = phase != .idle }
        }
    }

    func body(content: Content) -> some View {
        measured(content)
            .scrollIndicators(.never, axes: .vertical)
            .padding(.trailing, clearance)
            .overlay(alignment: .topTrailing) {
                if metrics.range > 0 {
                    let visible = hovered || scrolling || dragStart != nil
                    Capsule()
                        .fill(.secondary.opacity(dragStart == nil ? 0.55 : 0.85))
                        .frame(width: 4, height: metrics.length)
                        .frame(width: 10)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                                .onChanged { value in
                                    let start = dragStart ?? metrics.top
                                    dragStart = start
                                    let target = start + value.translation.height
                                    let y = metrics.scrollOffset(at: target)
                                    if surface == .native { native.scroll(to: y) } else { position.scrollTo(y: y) }
                                }
                                .onEnded { _ in dragStart = nil }
                        )
                        .offset(y: metrics.top + metrics.header)
                        .opacity(visible ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: visible)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(true)
                }
            }
            .onHover { hovered = $0 }
    }
}

/// The minimum thumb size keeps long tables draggable. Position and drag
/// conversion both use the remaining track, including at the bottom edge.
private struct ScrollMetrics: Equatable {
    var header: CGFloat = 0
    var height: CGFloat = 0
    var content: CGFloat = 0
    var offset: CGFloat = 0
    var range: CGFloat { content > height + 1 && height > 12 ? content - height : 0 }
    private var track: CGFloat { max(0, height - 8) }
    var length: CGFloat { min(track * 0.95, max(28, track * height / max(1, content))) }
    private var travel: CGFloat { max(1, track - length) }
    var top: CGFloat { 4 + travel * min(1, max(0, offset / max(1, range))) }
    func scrollOffset(at top: CGFloat) -> CGFloat { range * min(1, max(0, (top - 4) / travel)) }
}

/// Lists, grouped forms and tables use AppKit clip views on macOS. SwiftUI's
/// scroll geometry callbacks do not cover these on every supported release.
@MainActor private final class NativeScrollTarget {
    weak var scrollView: NSScrollView?

    func scroll(to y: CGFloat) {
        guard let scrollView else { return }
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y - clip.contentInsets.top))
        scrollView.reflectScrolledClipView(clip)
    }
}

private struct NativeScrollProbe: NSViewRepresentable {
    let target: NativeScrollTarget
    @Binding var metrics: ScrollMetrics

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ view: Probe, context: Context) {
        view.target = target
        view.metrics = $metrics
        view.schedule()
    }

    final class Probe: NSView {
        var target: NativeScrollTarget?
        var metrics: Binding<ScrollMetrics>?
        private var pending = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                NotificationCenter.default.removeObserver(self)
                target?.scrollView = nil
            } else {
                schedule()
            }
        }

        override func layout() {
            super.layout()
            schedule()
        }

        func schedule() {
            guard !pending else { return }
            pending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                pending = false
                guard window != nil, !bounds.isEmpty else { return }
                if target?.scrollView?.window == nil { attach() }
                measure()
            }
        }

        // Match only the scroll view occupying this modifier's frame. Stop at
        // each scroll view, so a list never walks its rows or a sibling panel.
        private func attach() {
            guard let root = enclosingScrollView?.documentView ?? window?.contentView else { return }
            let frame = convert(bounds, to: nil)
            func find(_ view: NSView) -> NSScrollView? {
                guard !view.isHidden else { return nil }
                if let scroll = view as? NSScrollView {
                    let rect = scroll.convert(scroll.bounds, to: nil)
                    if abs(rect.midX - frame.midX) < 3, abs(rect.midY - frame.midY) < 3,
                        abs(rect.width - frame.width) < 5, abs(rect.height - frame.height) < 5
                    {
                        return scroll
                    }
                    return nil
                }
                for child in view.subviews where child.convert(child.bounds, to: nil).intersects(frame) {
                    if let match = find(child) { return match }
                }
                return nil
            }
            guard let scroll = find(root), let document = scroll.documentView else { return }
            target?.scrollView = scroll
            let center = NotificationCenter.default
            center.removeObserver(self)
            scroll.contentView.postsBoundsChangedNotifications = true
            document.postsFrameChangedNotifications = true
            center.addObserver(
                self, selector: #selector(changed), name: NSView.boundsDidChangeNotification, object: scroll.contentView
            )
            center.addObserver(
                self, selector: #selector(changed), name: NSView.frameDidChangeNotification, object: document)
        }

        @objc private func changed(_ notification: Notification) { schedule() }

        private func measure() {
            guard let scroll = target?.scrollView, let document = scroll.documentView else { return }
            let clip = scroll.contentView
            let insets = clip.contentInsets
            let tableHeader = (document as? NSTableView)?.headerView?.frame.height ?? 0
            let header = max(tableHeader, clip.frame.minY + insets.top)
            let value = ScrollMetrics(
                header: header, height: scroll.bounds.height - header - insets.bottom,
                content: document.frame.height, offset: clip.bounds.minY + insets.top)
            if metrics?.wrappedValue != value { metrics?.wrappedValue = value }
        }
    }
}
