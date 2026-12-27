import ClenvraKit
import SwiftUI

/// One capacity bar per mounted volume, plus the scan-target picker (Space Map).
struct VolumeBarsView: View {
    @Environment(OperationFeedback.self) private var feedback
    @Environment(\.colorScheme) private var colorScheme
    let session: StorageSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .vertical) {
                volumeList.fixedSize(horizontal: false, vertical: true)
                ScrollView { volumeList }.workspaceScrolling().frame(height: 136)
            }
            .frame(maxHeight: 136)
            HStack {
                Picker(selection: targetBinding) {
                    ForEach(session.targets) { target in
                        TargetLabel(target: target).tag(target)
                    }
                } label: {
                    Text("Scan")
                }
                .id(colorScheme)
                .fixedSize()
                .disabled(isScanning)
                .accessibilityIdentifier("storage.target")
                .visibleLabel("Scan")
                Spacer()
            }
        }
    }

    private var volumeList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(session.volumes) { volume in
                VolumeRow(volume: volume)
            }
        }
    }

    private var isScanning: Bool { session.isChangingTarget }
    private var targetBinding: Binding<ScanTarget> { session.targetBinding(feedback) }
}

/// The scan location as a toolbar menu, for Large & Old Files (Space Map shows it under the disks).
struct ScanTargetMenu: View {
    @Environment(OperationFeedback.self) private var feedback
    let session: StorageSession

    var body: some View {
        Menu {
            Picker(selection: session.targetBinding(feedback)) {
                ForEach(session.targets) { target in
                    TargetLabel(target: target).tag(target)
                }
            } label: {
                Text("Scan")
            }
            .pickerStyle(.inline)
        } label: {
            ToolbarLabel(title: "Scan Location", symbol: "internaldrive")
        }
        .menuIndicator(.hidden)
        .disabled(session.isChangingTarget)
        .help(Text("Choose the folder or disk to scan"))
        .accessibilityIdentifier("storage.target")
    }
}

extension StorageSession {
    /// A scan or cleanup is running, so the target cannot change.
    fileprivate var isChangingTarget: Bool {
        if case .scanning = phase { return true }
        return phase == .deleting
    }

    /// Choosing another target scans it at once.
    fileprivate func targetBinding(_ feedback: OperationFeedback) -> Binding<ScanTarget> {
        Binding(
            get: { self.target },
            set: { target in
                guard target != self.target else { return }
                self.select(target)
                Task { await feedback.scanStorage(self, section: .storage) }
            })
    }
}

private struct TargetLabel: View {
    let target: ScanTarget

    var body: some View {
        switch target.kind {
        case .home:
            Text("Home folder")
        case .startupVolume:
            Text("\(target.name) (whole disk)")
        case .volume:
            Text(verbatim: target.name)
        }
    }
}

struct VolumeRow: View {
    let volume: Volume
    var featured = false

    var body: some View {
        VStack(alignment: .leading, spacing: featured ? 12 : 6) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(verbatim: volume.name).font(featured ? .title2.bold() : .headline).lineLimit(1).truncationMode(
                        .middle)
                } icon: {
                    Image(systemName: volume.symbol).foregroundStyle(Color.instrument)
                }
                Spacer()
                if featured {
                    Text(volume.availableCapacity, format: .byteCount(style: .file))
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .feedbackMotion(value: volume.availableCapacity)
                    Text("free of \(volume.totalCapacity.formatted(.byteCount(style: .file)))")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text(
                        "\(volume.availableCapacity.formatted(.byteCount(style: .file))) available of \(volume.totalCapacity.formatted(.byteCount(style: .file)))"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
            // The legend below states the same numbers; the bar itself is decorative for assistive technologies.
            CapacityBar(volume: volume, graduated: featured)
                .frame(height: featured ? 20 : 10)
                .accessibilityHidden(true)
            HStack(spacing: 14) {
                legend(color: .instrument) {
                    Text("Used \(volume.usedExcludingPurgeable.formatted(.byteCount(style: .file)))")
                }
                if volume.purgeableEstimate > 0 {
                    legend(color: .orange) {
                        Text("Purgeable ≈ \(volume.purgeableEstimate.formatted(.byteCount(style: .file)))")
                    }
                }
                legend(color: .secondary.opacity(0.25)) {
                    Text("Free \(volume.availableCapacity.formatted(.byteCount(style: .file)))")
                }
            }
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    private func legend(color: Color, @ViewBuilder text: () -> Text) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            text()
        }
    }
}
