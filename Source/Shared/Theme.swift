import SwiftUI
import AppKit

enum FocusTheme: String, CaseIterable {
    case dark = "Dark"
    case light = "Light"
    case system = "System"
    var scheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
}

func adaptiveColor(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
    })
}
let focusTopBackground = adaptiveColor(light: NSColor(red: 0.95, green: 0.93, blue: 0.99, alpha: 1), dark: NSColor(red: 0.14, green: 0.12, blue: 0.21, alpha: 1))
let focusInputBackground = adaptiveColor(light: .white, dark: NSColor(red: 0.098, green: 0.11, blue: 0.157, alpha: 1))
let focusButtonText = adaptiveColor(light: .white, dark: NSColor(red: 0.125, green: 0.106, blue: 0.208, alpha: 1))

struct FocusThemeModifier: ViewModifier {
    @AppStorage("focusTheme") private var selection = FocusTheme.dark.rawValue
    func body(content: Content) -> some View {
        content.preferredColorScheme((FocusTheme(rawValue: selection) ?? .dark).scheme)
    }
}

struct FocusThemePicker: View {
    @AppStorage("focusTheme") private var selection = FocusTheme.dark.rawValue
    var body: some View {
        Menu {
            Picker("Appearance", selection: $selection) {
                ForEach(FocusTheme.allCases, id: \.rawValue) { theme in Text(theme.rawValue).tag(theme.rawValue) }
            }
        } label: {
            Image(systemName: "circle.lefthalf.filled").font(.system(size: 16))
                .frame(width: 30, height: 36)
        }.menuStyle(.borderlessButton).fixedSize().help("Appearance: Light, Dark or System")
            .accessibilityLabel("Appearance")
    }
}
