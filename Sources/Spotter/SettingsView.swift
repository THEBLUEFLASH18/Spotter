import SwiftUI

/// The Settings window: pick the overlay style.
struct SettingsView: View {
    @EnvironmentObject var session: Session
    var updater: Updater?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Style")
                    .font(Theme.ui(20, .semibold))
                    .foregroundStyle(Theme.paper)
                Text("How Spotter looks when it's on. Changes apply right away.")
                    .font(Theme.ui(13))
                    .foregroundStyle(Theme.slate)
            }

            HStack(alignment: .top, spacing: 16) {
                ForEach(Direction.allCases) { direction in
                    StyleCard(direction: direction, selected: session.direction == direction) {
                        session.direction = direction
                    }
                }
            }

            HStack(spacing: 6) {
                Keycap("⌃")
                Keycap("⌥")
                Keycap("S")
                Text("shows or hides Spotter")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate2)
                    .padding(.leading, 4)
            }

            Rectangle().fill(Theme.line).frame(height: 1)

            if let updater {
                UpdatesRow(updater: updater)
            } else {
                Text("Version \(Updater.version) · updates are off in this development build")
                    .font(Theme.ui(12))
                    .foregroundStyle(Theme.slate2)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 28)
        .frame(width: 660)
        .background(Theme.ink)
    }
}

private struct StyleCard: View {
    let direction: Direction
    let selected: Bool
    let pick: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        Button(action: pick) {
            VStack(alignment: .leading, spacing: 14) {
                StylePreview(direction: direction)

                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        Circle().strokeBorder(selected ? Theme.mint : Theme.slate2, lineWidth: 1.5)
                        if selected { Circle().fill(Theme.mint).frame(width: 8, height: 8) }
                    }
                    .frame(width: 16, height: 16)
                    .padding(.top, 2)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(direction.title)
                            .font(Theme.ui(15, .semibold))
                            .foregroundStyle(Theme.paper)
                        Text(direction.blurb)
                            .font(Theme.ui(12))
                            .foregroundStyle(Theme.slate)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.ink2, in: shape)
            .overlay {
                if selected {
                    shape.strokeBorder(Theme.glow, lineWidth: 1.5)
                } else {
                    shape.strokeBorder(Theme.line, lineWidth: 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(direction.title) style")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A miniature screen showing the edge and bar of one style.
private struct StylePreview: View {
    let direction: Direction

    var body: some View {
        let signal = direction == .signal
        let screen = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let bar = RoundedRectangle(cornerRadius: signal ? 9 : 7, style: .continuous)

        ZStack(alignment: .top) {
            Color(hex: 0x12161C)

            if signal {
                screen.stroke(Theme.mint.opacity(0.30), lineWidth: 14).blur(radius: 8)
            }
            screen.strokeBorder(
                LinearGradient(
                    colors: [Theme.mint.opacity(signal ? 1 : 0.6), Theme.cyan.opacity(signal ? 1 : 0.6)],
                    startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: signal ? 2 : 1
            )

            HStack(spacing: signal ? 8 : 7) {
                if signal {
                    SpotMark().scaleEffect(0.5).frame(width: 12, height: 12)
                } else {
                    Circle().fill(Theme.glow).frame(width: 5, height: 5)
                }
                Capsule().fill(Theme.slate2).frame(width: signal ? 96 : 80, height: 4)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, signal ? 9 : 8)
            .frame(width: signal ? 190 : 158, height: signal ? 28 : 23)
            .background(signal ? Theme.signalSurface : Theme.ink2, in: bar)
            .overlay {
                if signal {
                    bar.strokeBorder(Theme.glow, lineWidth: 1)
                } else {
                    bar.strokeBorder(Theme.line2, lineWidth: 1)
                }
            }
            .shadow(color: signal ? Theme.mint.opacity(0.25) : .black.opacity(0.4), radius: 8, y: signal ? 0 : 4)
            .padding(.top, 18)
        }
        .frame(height: 120)
        .clipShape(screen)
    }
}

private struct UpdatesRow: View {
    @ObservedObject var updater: Updater

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Updates")
                    .font(Theme.ui(15, .semibold))
                    .foregroundStyle(Theme.paper)
                Text("Version \(Updater.version)")
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.slate)
            }
            Spacer()
            Toggle("Check automatically", isOn: $updater.automatic)
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Theme.mint)
                .font(Theme.ui(12))
                .foregroundStyle(Theme.slate)
            Button("Check Now") { updater.checkForUpdates() }
                .buttonStyle(.plain)
                .font(Theme.ui(13, .medium))
                .foregroundStyle(Theme.paper)
                .padding(.vertical, 7)
                .padding(.horizontal, 14)
                .background(Theme.ink3, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line2, lineWidth: 1))
                .opacity(updater.canCheck ? 1 : 0.4)
                .disabled(!updater.canCheck)
        }
    }
}
