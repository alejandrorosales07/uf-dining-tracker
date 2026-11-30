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

    var officialURL: URL? {
        guard let url = URL(string: sourceUrl), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    var symbol: String {
        switch kind {
        case .foodTruck: return "truck.box"
        case .concessions: return "ticket"
        default: return "fork.knife"
        }
    }

    fileprivate var directoryKey: String {
        (name + "|" + group).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

struct VenueDirectory: Decodable, Sendable {
    let locations: [CampusVenue]

    static func merged(feed: [CampusVenue], additional: [CampusVenue]) -> [CampusVenue] {
        var ids = Set<String>()
        var names = Set<String>()
        var combined: [CampusVenue] = []
        for venue in feed + additional {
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
    private static let base = URL(string: "https://raw.githubusercontent.com/alejandrorosales07/uf-dining-tracker/menu-data/data/")!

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
        return menu
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw FeedError.unavailable }
        return data
    }

    enum FeedError: Error { case invalidDirectory, invalidDate, unavailable }
}
