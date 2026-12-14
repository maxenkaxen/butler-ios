import Foundation
import simd

/// Himlens färger vid ett klockslag. Gryningen och skymningen tar var sin stor del av dygnet.
struct Daylight: Equatable {
    /// Rakt upp, mitt på himlen, vid horisonten, molnens ljusa sida, molnens skuggsida och ljuset på staden.
    var zenith, middle, horizon, lit, shade, town: SIMD3<Float>
    /// 0 = dag, 1 = natt med stjärnor och tända fönster.
    var night: Float
    /// Det varma ljuset längs horisonten. Det finns ingen sol i bild.
    var glow: Float
    /// Hur mycket av horisonten huvudchatten visar.
    var view: Float

    /// Varje rad: klockslaget och sedan egenskaperna ovan i ordning.
    private static let table: [[Float]] = [
        [0, 0.016, 0.034, 0.088, 0.034, 0.066, 0.145, 0.095, 0.135, 0.215, 0.13, 0.17, 0.26, 0.016, 0.026, 0.055, 0.2, 0.26, 0.42, 1, 0, 0],
        [4, 0.018, 0.038, 0.098, 0.042, 0.074, 0.165, 0.12, 0.14, 0.24, 0.14, 0.17, 0.27, 0.018, 0.028, 0.062, 0.21, 0.26, 0.42, 1, 0, 0.35],
        [5.2, 0.04, 0.085, 0.22, 0.15, 0.17, 0.36, 0.48, 0.3, 0.42, 0.38, 0.3, 0.46, 0.085, 0.095, 0.21, 0.32, 0.33, 0.5, 0.62, 0.35, 1],
        [6.6, 0.13, 0.22, 0.44, 0.46, 0.38, 0.56, 0.98, 0.56, 0.48, 1, 0.66, 0.62, 0.34, 0.28, 0.44, 0.76, 0.58, 0.6, 0.1, 0.85, 1],
        [8, 0.15, 0.31, 0.55, 0.5, 0.54, 0.66, 1, 0.76, 0.56, 1, 0.86, 0.74, 0.46, 0.46, 0.58, 1, 0.84, 0.72, 0, 0.65, 1],
        [9.6, 0.11, 0.27, 0.49, 0.36, 0.51, 0.66, 0.82, 0.78, 0.72, 1, 0.94, 0.87, 0.48, 0.54, 0.64, 1.06, 0.98, 0.9, 0, 0.15, 0.5],
        [11, 0.085, 0.235, 0.43, 0.26, 0.46, 0.63, 0.6, 0.7, 0.75, 0.97, 0.965, 0.95, 0.47, 0.565, 0.665, 1.06, 1.03, 0.98, 0, 0, 0],
        [14.2, 0.085, 0.235, 0.43, 0.26, 0.46, 0.63, 0.6, 0.7, 0.75, 0.97, 0.965, 0.95, 0.47, 0.565, 0.665, 1.06, 1.03, 0.98, 0, 0, 0],
        [16, 0.12, 0.27, 0.49, 0.42, 0.5, 0.6, 0.94, 0.76, 0.56, 1, 0.89, 0.74, 0.47, 0.48, 0.57, 1.08, 0.92, 0.76, 0, 0.35, 0.7],
        [17.6, 0.14, 0.24, 0.44, 0.56, 0.44, 0.48, 1, 0.62, 0.34, 1, 0.72, 0.5, 0.4, 0.33, 0.42, 1.08, 0.78, 0.6, 0, 0.9, 1],
        [19.2, 0.105, 0.15, 0.33, 0.48, 0.3, 0.42, 1, 0.46, 0.28, 0.98, 0.52, 0.42, 0.27, 0.2, 0.32, 0.84, 0.54, 0.5, 0.12, 1, 1],
        [20.6, 0.06, 0.085, 0.22, 0.25, 0.18, 0.36, 0.72, 0.34, 0.36, 0.58, 0.33, 0.43, 0.12, 0.1, 0.22, 0.46, 0.37, 0.48, 0.5, 0.6, 1],
        [21.8, 0.028, 0.05, 0.135, 0.075, 0.095, 0.215, 0.26, 0.19, 0.31, 0.23, 0.21, 0.34, 0.035, 0.042, 0.095, 0.28, 0.29, 0.46, 0.85, 0.2, 0.6],
        [23, 0.016, 0.034, 0.088, 0.034, 0.066, 0.145, 0.095, 0.135, 0.215, 0.13, 0.17, 0.26, 0.016, 0.026, 0.055, 0.2, 0.26, 0.42, 1, 0, 0],
        [24, 0.016, 0.034, 0.088, 0.034, 0.066, 0.145, 0.095, 0.135, 0.215, 0.13, 0.17, 0.26, 0.016, 0.026, 0.055, 0.2, 0.26, 0.42, 1, 0, 0],
    ]

    private init(_ row: [Float]) {
        func color(_ i: Int) -> SIMD3<Float> { SIMD3(row[i], row[i + 1], row[i + 2]) }
        zenith = color(1)
        middle = color(4)
        horizon = color(7)
        lit = color(10)
        shade = color(13)
        town = color(16)
        night = row[19]
        glow = row[20]
        view = row[21]
    }

    static func at(_ hour: Double) -> Daylight {
        let hour = Float(min(23.999, max(0, hour)))
        let next = table.firstIndex { $0[0] > hour } ?? table.count - 1
        let from = table[next - 1]
        let to = table[next]
        let x = (hour - from[0]) / (to[0] - from[0])
        let k = x * x * (3 - 2 * x)
        return Daylight(zip(from, to).map { $0 + ($1 - $0) * k })
    }

    /// Klockan som ett tal, 18.5 är halv sju på kvällen. Bygget kan ställa den med -klockan.
    static func hour(_ date: Date = .now, calendar: Calendar = .current) -> Double {
        if UserDefaults.standard.object(forKey: "klockan") != nil { return UserDefaults.standard.double(forKey: "klockan") }
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600
    }
}

/// Städerna i sidochattarna.
enum City: String, CaseIterable, Codable {
    case rome = "rom", stockholm, paris, tokyo, newYork = "newyork"

    var name: String {
        switch self {
        case .rome: "Rom"
        case .stockholm: "Stockholm"
        case .paris: "Paris"
        case .tokyo: "Tokyo"
        case .newYork: "New York"
        }
    }

    /// Under den här höjden i bilden, räknat nerifrån, är det vatten eller förgrund utan fönster.
    var ground: Float {
        switch self {
        case .stockholm: 0.318
        case .newYork: 0.31
        default: 0.06
        }
    }

    /// Samma chatt får alltid samma stad, även om den skapades på ett annat ställe.
    static func of(_ thread: String) -> City {
        let sum = thread.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return allCases[Int(sum % UInt32(allCases.count))]
    }
}

/// Alla bakgrunder som en chatt kan få: himmel och hav plus de fem städerna.
enum Backdrop: String, CaseIterable, Codable, Equatable {
    case sky = "himmel"
    case rome = "rom", stockholm, paris, tokyo, newYork = "newyork"

    var name: String {
        switch self {
        case .sky: "Himmel & hav"
        case .rome: City.rome.name
        case .stockholm: City.stockholm.name
        case .paris: City.paris.name
        case .tokyo: City.tokyo.name
        case .newYork: City.newYork.name
        }
    }

    var city: City? {
        switch self {
        case .sky: nil
        case .rome: .rome
        case .stockholm: .stockholm
        case .paris: .paris
        case .tokyo: .tokyo
        case .newYork: .newYork
        }
    }

    /// Samma chatt får alltid samma bakgrund om ingen sparats, även om den skapades på servern.
    static func of(_ thread: String) -> Backdrop {
        let sum = thread.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return allCases[Int(sum % UInt32(allCases.count))]
    }
}
