import SwiftUI
import AppKit

enum DexStyle {
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.30, green: 0.77, blue: 0.70, alpha: 1)
            : NSColor(red: 0.06, green: 0.43, blue: 0.39, alpha: 1)
    })
    static let body = Font.system(size: 17)
    static let secondary = Font.system(size: 15)
    static let caption = Font.system(size: 13)
    static let heading = Font.system(size: 20, weight: .semibold)
    static let title = Font.system(size: 29, weight: .bold, design: .rounded)
    static let canvas = Color(nsColor: .textBackgroundColor)
    static let surface = Color.primary.opacity(0.035)
    static let border = Color.primary.opacity(0.08)
}

extension View {
    func dexCard() -> some View {
        background(DexStyle.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(DexStyle.border, lineWidth: 1))
    }
}

struct EmptyPanel: View {
    let title: String
    let symbol: String
    let description: String
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: symbol).font(.system(size: 36, weight: .light))
                .foregroundStyle(DexStyle.accent).frame(width: 88, height: 88)
                .background(DexStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
            Text(title).font(.system(size: 23, weight: .semibold))
            Text(description).font(DexStyle.body).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineSpacing(5).frame(maxWidth: 430)
        }.padding(36).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
