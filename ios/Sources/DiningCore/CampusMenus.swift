import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum CampusDay {
    static let timeZone = TimeZone(identifier: "America/New_York") ?? .gmt

    static func key(_ date: Date = .now, offset: Int = 0) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.date(byAdding: .day, value: offset, to: date) ?? date
        return formatter().string(from: day)
    }

    static func date(_ key: String) -> Date? {
        let formatter = formatter()
        guard let date = formatter.date(from: key), formatter.string(from: date) == key else { return nil }
        return date
    }

    static func label(_ key: String, includeYear: Bool = false) -> String {
        guard let date = date(key) else { return key }
        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate(includeYear ? "EEE MMM d yyyy" : "EEE MMM d")
        return formatter.string(from: date)
    }

    private static func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }
}

enum VenueKind: String, Codable, Sendable {
    case restaurant
    case foodTruck
    case concessions
}

struct CampusVenue: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let building: String
    let sourceUrl: String
    var kind: VenueKind?
    var detail: String?

    var group: String { building.isEmpty ? "Other campus locations" : building }
    var title: String { name.components(separatedBy: " @ ").first ?? name }

    var officialURL: URL? {
        guard let url = URL(string: sourceUrl), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    var symbol: String {
        switch kind {
        case .foodTruck: return "truck.box"
        case .concessions: return "ticket"
        default:
            if group == "Dining Halls" { return "tray" }
            if name.hasPrefix("The Market") { return "basket" }
            if ["cafe", "café", "coffee", "starbucks"].contains(where: name.localizedCaseInsensitiveContains) {
                return "cup.and.saucer"
            }
            return "fork.knife"
        }
    }

    fileprivate var directoryKey: String {
        (name + "|" + group).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

struct VenueDirectory: Decodable, Sendable {
    let locations: [CampusVenue]

    static func merged(feed: [CampusVenue], additional: [CampusVenue]) -> [CampusVenue] {
        let details = Dictionary(additional.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let primary = feed.map { venue in
            guard let extra = details[venue.id] else { return venue }
            return CampusVenue(id: venue.id, name: venue.name,
                               building: venue.building.isEmpty ? extra.building : venue.building,
                               sourceUrl: venue.sourceUrl, kind: venue.kind ?? extra.kind,
                               detail: venue.detail ?? extra.detail)
        }
        var ids = Set<String>()
        var names = Set<String>()
        var combined: [CampusVenue] = []
        for venue in primary + additional {
            guard !ids.contains(venue.id), !names.contains(venue.directoryKey) else { continue }
            ids.insert(venue.id)
            names.insert(venue.directoryKey)
            combined.append(venue)
        }
        return combined.sorted { left, right in
            let groups = left.group.localizedStandardCompare(right.group)
            if groups != .orderedSame { return groups == .orderedAscending }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }
}

struct MenuQuery {
    let terms: [String]

    init(_ query: String) {
        terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    var isEmpty: Bool { terms.isEmpty }

    func matches(_ text: String) -> Bool {
        terms.allSatisfy { text.localizedStandardContains($0) }
    }
}

struct CampusMenu: Decodable, Sendable {
    let date: String
    let venues: [String: VenueMenu]
}

struct VenueMenu: Decodable, Sendable {
    let status: String
    let hours: [String]?
    let checkedAt: String?
    private let postedPeriods: [MealPeriod]?

    var periods: [MealPeriod] { postedPeriods ?? [] }
    var hasFood: Bool { periods.contains { !$0.items.isEmpty } }

    init(status: String, periods: [MealPeriod]) {
        self.status = status
        hours = nil
        checkedAt = nil
        postedPeriods = periods
    }

    private enum CodingKeys: String, CodingKey {
        case status, hours, checkedAt
        case postedPeriods = "periods"
    }
}

struct MealPeriod: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let items: [MenuItem]
    let stale: Bool?
    let unavailable: Bool?
}

struct MenuItem: Decodable, Sendable {
    let name: String
    let station: String
    let portion: String
    let nutrition: Nutrition
    let qualifiers: [String: String]

    private enum CodingKeys: String, CodingKey { case name, station, portion, qualifiers }

    init(name: String, station: String, portion: String, nutrition: Nutrition, qualifiers: [String: String]) {
        self.name = name
        self.station = station
        self.portion = portion
        self.nutrition = nutrition
        self.qualifiers = qualifiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        station = try container.decodeIfPresent(String.self, forKey: .station) ?? ""
        portion = try container.decodeIfPresent(String.self, forKey: .portion) ?? ""
        qualifiers = try container.decodeIfPresent([String: String].self, forKey: .qualifiers) ?? [:]
        nutrition = try Nutrition(from: decoder)
    }
}

struct MenuFeed: Sendable {
    private static let base = URL(string: "https://raw.githubusercontent.com/alejandrorosales07/uf-dining-tracker/refs/heads/menu-data/data/")!
    private static let session = URLSession(configuration: .ephemeral)

    func directory() async throws -> (VenueDirectory, Data) {
        let bytes = try await get(Self.base.appendingPathComponent("locations.json"))
        return (try Self.decodeDirectory(bytes), bytes)
    }

    func menu(_ day: String) async throws -> (CampusMenu, Data) {
        guard CampusDay.date(day) != nil else { throw FeedError.invalidDate }
        let path = Self.base.appendingPathComponent("menus").appendingPathComponent(day + ".json")
        let bytes = try await get(path)
        return (try Self.decodeMenu(bytes, for: day), bytes)
    }

    func truckMenu(locationID: String, day: String) async throws -> (VenueMenu, Data) {
        guard locationID.count == 24, locationID.allSatisfy(\.isHexDigit),
              CampusDay.date(day) != nil else { throw FeedError.invalidDate }
        let root = URL(string: "https://apiv4.dineoncampus.com/locations/")!
        let path = root.appendingPathComponent(locationID).appendingPathComponent("periods", isDirectory: true)
        var components = URLComponents(url: path, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "date", value: day)]
        guard let url = components?.url else { throw FeedError.unavailable }
        let bytes = try await get(url)
        return (try Self.decodeTruckMenu(bytes, locationID: locationID, day: day), bytes)
    }

    static func decodeTruckMenu(_ bytes: Data, locationID: String, day: String) throws -> VenueMenu {
        let payload = try JSONDecoder().decode(TruckPayload.self, from: bytes)
        guard payload.date == day, payload.locationId == locationID else { throw FeedError.invalidDate }
        if payload.closed == true { return VenueMenu(status: "closed", periods: []) }
        guard let menu = payload.menu else { return VenueMenu(status: "unpublished", periods: []) }
        guard menu.date == day else { throw FeedError.invalidDate }
        guard let period = menu.period else { return VenueMenu(status: "unpublished", periods: []) }
        let items = (period.categories ?? []).flatMap { category in
            (category.items ?? []).map { $0.normalized(station: category.name ?? "") }
        }
        let entry = MealPeriod(id: period.id, name: period.name, items: items, stale: nil, unavailable: nil)
        return VenueMenu(status: items.isEmpty ? "unpublished" : "ready", periods: [entry])
    }

    static func decodeDirectory(_ bytes: Data) throws -> VenueDirectory {
        let directory = try JSONDecoder().decode(VenueDirectory.self, from: bytes)
        let ids = Set(directory.locations.map(\.id))
        guard !ids.isEmpty, !ids.contains(""), ids.count == directory.locations.count else {
            throw FeedError.invalidDirectory
        }
        return directory
    }

    static func decodeMenu(_ bytes: Data, for day: String) throws -> CampusMenu {
        let menu = try JSONDecoder().decode(CampusMenu.self, from: bytes)
        guard menu.date == day, CampusDay.date(day) != nil else { throw FeedError.invalidDate }
        guard !menu.venues.isEmpty else { throw FeedError.unavailable }
        return menu
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if url.host == "apiv4.dineoncampus.com" {
            request.setValue("UF-Dining-Tracker/1.0 (+https://github.com/alejandrorosales07/uf-dining-tracker)", forHTTPHeaderField: "User-Agent")
        }
        let (data, response) = try await Self.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { throw FeedError.notPublished }
        guard status == 200 else { throw FeedError.unavailable }
        return data
    }

    enum FeedError: Error, Equatable { case invalidDirectory, invalidDate, notPublished, unavailable }
}

private struct TruckPayload: Decodable {
    struct PublishedMenu: Decodable {
        struct Period: Decodable {
            struct Category: Decodable {
                let name: String?
                let items: [TruckItem]?
            }
            let id: String
            let name: String
            let categories: [Category]?
        }
        let date: String
        let period: Period?
    }
    let locationId: String
    let date: String
    let closed: Bool?
    let menu: PublishedMenu?
}

private struct TruckItem: Decodable {
    let name: String
    let portion: String?
    let calories: Double?
    let nutrients: [SourceNutrient]?

    func normalized(station: String) -> MenuItem {
        var nutrition = Nutrition()
        var qualifiers: [String: String] = [:]
        for item in nutrients ?? [] {
            guard let field = item.field, let (value, qualifier) = item.number else { continue }
            nutrition[field] = value
            qualifiers[field.rawValue] = qualifier
        }
        if nutrition.calories == nil, let calories, calories.isFinite, calories >= 0 {
            nutrition.calories = calories
        }
        return MenuItem(name: name, station: station, portion: portion ?? "", nutrition: nutrition, qualifiers: qualifiers)
    }
}

private struct SourceNutrient: Decodable {
    let name: String
    let raw: String?
    let numeric: String?
    private enum CodingKeys: String, CodingKey { case name, value, valueNumeric }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        raw = (try? values.decode(String.self, forKey: .value)) ??
            (try? values.decode(Double.self, forKey: .value)).map { String($0) }
        numeric = (try? values.decode(String.self, forKey: .valueNumeric)) ??
            (try? values.decode(Double.self, forKey: .valueNumeric)).map { String($0) }
    }

    var field: Nutrient? {
        let key = name.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "total carbohydrate", "total carbohydrates", "carbohydrates": return .carbs
        case "total fat": return .fat
        case "dietary fiber": return .fiber
        case "total sugars": return .sugar
        default: return Nutrient(rawValue: key)
        }
    }

    var number: (Double, String?)? {
        let label = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let locale = Locale(identifier: "en_US_POSIX")
        if label.hasPrefix("<") || label.lowercased().hasPrefix("less than ") {
            let first = label.dropFirst(label.hasPrefix("<") ? 1 : "less than ".count)
                .split(whereSeparator: \.isWhitespace).first.map(String.init)
            guard let first, let limit = FoodInput.nonnegative(first, locale: locale) else { return nil }
            return (limit, "<" + first)
        }
        if label.hasSuffix("+") {
            let number = String(label.dropLast())
            guard let minimum = FoodInput.nonnegative(number, locale: locale) else { return nil }
            return (minimum, label)
        }
        if ["-", "–", "—", "n/a"].contains(label.lowercased()) { return nil }
        guard let value = FoodInput.nonnegative(label, locale: locale) ??
                FoodInput.nonnegative(numeric ?? "", locale: locale) else { return nil }
        return (value, nil)
    }
}
