import AppKit
import SwiftUI

/// `Spotter --snapshot out.png` renders every state to one
/// image, so the look can be checked without screen-recording permission.
@MainActor
enum Snapshot {
    static func write(to path: String) -> Bool {
        let goal = "Make my allergy check ignore capital letters"
        let phases: [(String, String, Phase)] = [
            ("Activated", "", .idle),
            ("Typing", goal, .idle),
            ("Thinking", goal, .thinking),
            ("Starter", "Teach me Python loops", .starter),
            ("Step", goal, .step(1)),
        ]
        let sheet = VStack(spacing: 24) {
            ForEach(phases, id: \.0) { name, text, phase in
                HStack(spacing: 24) {
                    ForEach(Direction.allCases) { direction in
                        tile(label: "\(direction.title) · \(name)",
                             session: Session(
                                 direction: direction, goal: text, phase: phase,
                                 pointer: phase == .step(1)
                                     ? Planner.Target(rect: CGRect(x: 0.06, y: 0.72, width: 0.16, height: 0.1), label: "has_allergy function")
                                     : nil))
                    }
                }
            }
        }
        .padding(24)
        .background(Color(hex: 0xE9E7E2))
        .environment(\.isSnapshot, true)

        let renderer = ImageRenderer(content: AnyView(sheet))
        renderer.scale = 0.75
        if CommandLine.arguments.contains("--settings") {
            renderer.content = AnyView(SettingsView(updater: nil).environmentObject(Session(direction: .signal)).environmentObject(AISettings()).environmentObject(EditorSettings(observe: false)).environmentObject(PracticeSettings()).environmentObject(ExtrasSettings()).environmentObject(Narrator()))
            renderer.scale = 1
        }
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }

    private static func tile(label: String, session: Session) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 15, weight: .medium)).foregroundStyle(Color(hex: 0x3B4048))
            ZStack(alignment: .top) {
                Color(hex: 0x12161C)
                Color(hex: 0x0C0E12).frame(height: 32)
                EdgeGlowView()
                PointerView()
                CoachBar().padding(.top, 44)
            }
            .frame(width: 860, height: 270)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .environmentObject(session)
            .environmentObject(EditorSettings(observe: false))
            .environmentObject(PracticeSettings())
            .environmentObject(ExtrasSettings())
        }
    }
}
