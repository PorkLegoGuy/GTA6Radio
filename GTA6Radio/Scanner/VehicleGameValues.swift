import Foundation

/// Fictional amounts for the scanner HUD. The original estimate stays on the spec page.
struct VehicleGameValues: Equatable {
    let resale: Int
    let registration: Int

    init?(estimate: String) {
        // Fixed game scale so history never depends on today's rates or currency settings.
        var text = estimate.uppercased().filter { !$0.isWhitespace }
        let units: [(String, Double)] = [
            ("NT$", 30), ("TWD", 30), ("CNY", 7), ("RMB", 7), ("¥", 7), ("￥", 7),
            ("USD", 1), ("US$", 1), ("$", 1)
        ]
        let unit: Double
        if let (prefix, scale) = units.first(where: { text.hasPrefix($0.0) }) {
            text.removeFirst(prefix.count)
            unit = scale
        } else if text.hasSuffix("元") || text.hasSuffix("万") || text.hasSuffix("萬") {
            unit = 7
        } else {
            return nil
        }
        if text.hasSuffix("元") { text.removeLast() }
        let tenThousands = text.hasSuffix("万") || text.hasSuffix("萬")
        if tenThousands { text.removeLast() }
        // Do not concatenate range endpoints or mistake a model year for money.
        guard text.range(of: #"^([0-9]+|[0-9]{1,3}(,[0-9]{3})+)(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let price = Double(text.replacingOccurrences(of: ",", with: "")), price.isFinite, price > 0 else { return nil }
        let value = min(price * (tenThousands ? 10_000 : 1) / unit, 2_000_000)
        let base = min(value, 50_000)
        let mid = min(max(0, value - 50_000), 150_000)
        let premium = max(0, value - 200_000)
        // Apply marginal rates, then round to the increments used by the HUD counters.
        let sale = base * 0.06 + mid * 0.03 + premium * 0.01
        let fee = base * 0.20 + mid * 0.15 + premium * 0.06
        resale = min(25_000, max(50, Int((sale / 50).rounded()) * 50))
        registration = min(100_000, max(250, Int((fee / 250).rounded()) * 250))
    }

    static func display(_ amount: Int?) -> String {
        guard let amount else { return "—" }
        return "$" + amount.formatted(.number.locale(Locale(identifier: "en_US")))
    }
}
