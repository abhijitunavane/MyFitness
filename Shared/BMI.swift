import Foundation

/// Body-mass index from the latest weight and the height, with the WHO adult ranges.
enum BMI {
    static let heightRange = 100.0...250.0
    /// The healthy range's ends (WHO): under 18.5 is underweight, 25 and over overweight.
    static let healthyLow = 18.5
    static let healthyHigh = 24.9

    enum Category: Equatable {
        case under, healthy, over, obese

        init(_ bmi: Double) {
            switch bmi {
            case ..<18.5: self = .under
            case ..<25: self = .healthy
            case ..<30: self = .over
            default: self = .obese
            }
        }

        var title: String {
            switch self {
            case .under: "Underweight"
            case .healthy: "Healthy"
            case .over: "Overweight"
            case .obese: "Obese"
            }
        }
    }

    private static func exact(weightKg: Double, heightCm: Double) -> Double {
        let m = heightCm / 100
        return weightKg / (m * m)
    }

    static func value(weightKg: Double, heightCm: Double) -> Double {
        exact(weightKg: weightKg, heightCm: heightCm).rounded(toPlaces: 1)
    }

    /// The weights that give a healthy BMI at this height.
    static func healthyWeight(heightCm: Double) -> ClosedRange<Double> {
        let m2 = (heightCm / 100) * (heightCm / 100)
        return (healthyLow * m2).rounded(toPlaces: 1)...(healthyHigh * m2).rounded(toPlaces: 1)
    }

    /// Kilos to lose (positive) or gain (negative) to reach the healthy range; nil when the BMI
    /// as shown (to one decimal) is healthy, so the advice never contradicts the category.
    static func toHealthy(weightKg: Double, heightCm: Double) -> Double? {
        let range = healthyWeight(heightCm: heightCm)
        switch Category(value(weightKg: weightKg, heightCm: heightCm)) {
        case .healthy: return nil
        case .under: return min((weightKg - range.lowerBound).rounded(toPlaces: 1), -0.1)
        case .over, .obese: return max((weightKg - range.upperBound).rounded(toPlaces: 1), 0.1)
        }
    }

    /// The BMI's change from the first weight entry to the latest; nil with fewer than two.
    static func change(_ weights: [BodyEntry], heightCm: Double) -> Double? {
        let sorted = weights.sorted { $0.date < $1.date }
        guard sorted.count >= 2, let first = sorted.first, let last = sorted.last else { return nil }
        return (exact(weightKg: last.value, heightCm: heightCm) - exact(weightKg: first.value, heightCm: heightCm))
            .rounded(toPlaces: 1)
    }
}
