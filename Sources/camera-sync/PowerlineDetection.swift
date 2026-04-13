import Foundation

// MARK: - Locale-based Frequency Detection

/// Countries that use 60Hz power grid
/// Source: https://en.wikipedia.org/wiki/Mains_electricity_by_country
let countries60Hz: Set<String> = [
    // North America
    "US", "CA", "MX",
    // Central America & Caribbean
    "AG", "AI", "AN", "AW", "BB", "BM", "BS", "BZ", "CR", "CU", "DM", "DO",
    "GD", "GT", "HN", "HT", "JM", "KN", "KY", "LC", "MS", "NI", "PA", "PR",
    "SV", "TC", "TT", "VC", "VG", "VI",
    // South America (60Hz countries)
    "BR", "CO", "EC", "GY", "PE", "SR", "VE",
    // Asia
    "KR", "PH", "SA", "TW",
    // Pacific
    "AS", "FM", "GU", "MH", "MP", "PW", "UM",
]

/// Detect powerline frequency based on the system's region setting
func detectPowerlineFrequency() -> PowerlineFrequency {
    let regionCode: String?
    if #available(macOS 13, *) {
        regionCode = Locale.current.region?.identifier
    } else {
        regionCode = Locale.current.regionCode
    }

    guard let region = regionCode?.uppercased() else {
        log("Could not determine system region, defaulting to 50Hz")
        return .hz50
    }

    // Japan is special: 50Hz in eastern Japan, 60Hz in western Japan.
    // Default to 50Hz since we can't determine the specific area.
    if region == "JP" {
        log("Region: JP (Japan uses mixed 50/60Hz, defaulting to 50Hz)")
        return .hz50
    }

    if countries60Hz.contains(region) {
        log("Region: \(region) -> 60Hz")
        return .hz60
    } else {
        log("Region: \(region) -> 50Hz")
        return .hz50
    }
}

/// Resolve frequency mode from a string preference
/// "detect" -> locale-based, "50" / "60" / "auto" -> explicit
func resolveFrequencyPreference(_ pref: String) -> PowerlineFrequency {
    switch pref.lowercased() {
    case "50": return .hz50
    case "60": return .hz60
    case "auto": return .auto
    default: return detectPowerlineFrequency()
    }
}
