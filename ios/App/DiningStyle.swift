import SwiftUI
import UIKit

enum DiningStyle {
    static let canvas = adaptive(0xF4F6F9, 0x10151E)
    static let surface = adaptive(0xFFFFFF, 0x1B2432)
    static let line = adaptive(0xE0E6ED, 0x344052)
    static let primary = adaptive(0x122037, 0xF1F6FC)
    static let secondary = adaptive(0x516176, 0xBAC8D9)
    static let blue = adaptive(0x1952AB, 0x8DB9FF)
    static let green = adaptive(0x12694E, 0x81DEBC)
    static let orange = adaptive(0x954318, 0xFFBB8A)
    static let violet = adaptive(0x653EA3, 0xD1B8FF)
    static let heroStart = Color(red: 0.05, green: 0.12, blue: 0.26)
    static let heroEnd = Color(red: 0.10, green: 0.25, blue: 0.53)
    static let heroHighlight = Color(red: 1, green: 0.67, blue: 0.40)

    static func nutrient(_ nutrient: Nutrient) -> Color {
        switch nutrient {
        case .protein: return green
        case .carbs: return orange
        case .fat: return violet
        default: return blue
        }
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

extension View {
    func diningWidth() -> some View {
        self
            .frame(maxWidth: 712, alignment: .leading)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .top)
    }

    func diningPanel(radius: CGFloat = 20) -> some View {
        self
            .background(DiningStyle.surface, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(DiningStyle.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    func diningList() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(DiningStyle.canvas)
    }
}

struct DiningSymbol: View {
    let name: String
    var tint: Color = DiningStyle.blue
    var size: CGFloat = 44

    @ScaledMetric(relativeTo: .body) private var symbolSize = 17.0

    var body: some View {
        Image(systemName: name)
            .font(.system(size: symbolSize, weight: .semibold))
            .foregroundStyle(tint)
            .frame(minWidth: size, minHeight: size)
            .padding(2)
            .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 13))
            .accessibilityHidden(true)
    }
}

struct StatusLabel: View {
    let title: String
    let symbol: String
    var tint: Color = DiningStyle.secondary

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .labelStyle(.titleAndIcon)
    }
}

struct SectionTitle: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Spacer()
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(DiningStyle.secondary)
            }
        }
        .foregroundStyle(DiningStyle.primary)
    }
}

struct DiningEmpty: View {
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            DiningSymbol(name: symbol, size: 39)
            Text(title).font(.headline).foregroundStyle(DiningStyle.primary)
            Text(message).font(.subheadline).foregroundStyle(DiningStyle.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .diningPanel()
    }
}

struct DiningButton: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(filled ? .white : DiningStyle.blue)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(
                filled ? Color(red: 0.10, green: 0.30, blue: 0.65) : DiningStyle.blue.opacity(0.09),
                in: RoundedRectangle(cornerRadius: 15)
            )
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct DiningRowButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.60 : 1)
    }
}

enum MenuDay: String, CaseIterable, Identifiable {
    case today = "Today"
    case tomorrow = "Tomorrow"

    var id: Self { self }

    @MainActor
    func key(in model: DiningModel) -> String { self == .today ? model.today : model.tomorrow }
}

struct MenuDayPicker: View {
    @Binding var day: MenuDay
    let date: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(CampusDay.label(date), systemImage: "calendar")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DiningStyle.secondary)
            if typeSize.isAccessibilitySize {
                picker.pickerStyle(.menu)
            } else {
                picker.pickerStyle(.segmented)
            }
        }
    }

    private var picker: some View {
        Picker("Menu date", selection: $day) {
            ForEach(MenuDay.allCases) { day in
                Text(day.rawValue).tag(day)
            }
        }
        .accessibilityIdentifier("menu-day")
    }
}

struct DiningSearchField: View {
    let prompt: String
    let identifier: String
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(DiningStyle.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .font(.body)
                .foregroundStyle(DiningStyle.primary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)
                .onSubmit { isFocused = false }
                .accessibilityIdentifier(identifier)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DiningStyle.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, text.isEmpty ? 14 : 0)
        .frame(minHeight: 46)
        .diningPanel(radius: 14)
    }
}

func formatAmount(_ number: Double) -> String {
    number.formatted(.number.precision(.fractionLength(0...2)))
}

func nutrientAmount(_ nutrient: Nutrient, value: Double, qualifiers: [String: String]) -> String {
    qualifiers[nutrient.rawValue] ?? formatAmount(value)
}

func nutritionLine(_ nutrition: Nutrition, qualifiers: [String: String] = [:]) -> String {
    let values = Nutrient.macros.compactMap { nutrient -> String? in
        guard let value = nutrition[nutrient] else { return nil }
        let text = "\(nutrientAmount(nutrient, value: value, qualifiers: qualifiers)) \(nutrient.unit)"
        return nutrient == .calories ? text : text + " " + nutrient.title.lowercased()
    }
    return values.isEmpty ? (nutrition.hasValues ? "Additional nutrients logged" : "Nutrition unavailable")
        : values.joined(separator: " · ")
}

func scaledQualifiers(_ qualifiers: [String: String], nutrition: Nutrition, servings: Double) -> [String: String] {
    var result: [String: String] = [:]
    for nutrient in Nutrient.allCases {
        guard let original = qualifiers[nutrient.rawValue], let amount = nutrition[nutrient] else { continue }
        let bound = formatAmount(amount * servings)
        if original.hasPrefix("<") { result[nutrient.rawValue] = "<" + bound }
        if original.hasSuffix("+") { result[nutrient.rawValue] = bound + "+" }
    }
    return result
}
