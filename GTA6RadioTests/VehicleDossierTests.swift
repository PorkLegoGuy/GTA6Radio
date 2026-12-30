import SwiftUI
import XCTest
@testable import GTA6Radio

final class VehicleDossierTests: XCTestCase {
    func testCurrencyAndLocalUnitsUseTheSameGameScale() throws {
        let compact = try XCTUnwrap(VehicleGameValues(estimate: "$20,000"))
        XCTAssertEqual(compact.resale, 1200)
        XCTAssertEqual(compact.registration, 4000)
        for value in ["¥140,000", "￥14万元", "NT$600,000", "TWD 600000", "USD 20000.00", "14萬", "CNY 140,000"] {
            XCTAssertEqual(VehicleGameValues(estimate: value), compact, value)
        }
        XCTAssertEqual(VehicleGameValues.display(compact.registration), "$4,000")
    }

    func testNoGuessForUnknownOrAmbiguousPrices() {
        for input in ["", "—", "$0", "2005", "¥-22000", "¥12-15万", "$10,000–$12,000", "$1,2", "EUR 20,000"] {
            XCTAssertNil(VehicleGameValues(estimate: input), input)
        }
        XCTAssertEqual(VehicleGameValues.display(nil), "—")
    }

    func testRangesStayMonotoneRoundedAndCapped() throws {
        var previous = try XCTUnwrap(VehicleGameValues(estimate: "$1"))
        for price in [49_999, 50_000, 50_001, 102_500, 199_999, 200_000, 200_001, 262_000, 10_000_000] {
            let values = try XCTUnwrap(VehicleGameValues(estimate: "$\(price)"))
            XCTAssertGreaterThanOrEqual(values.registration, previous.registration)
            XCTAssertGreaterThanOrEqual(values.resale, previous.resale)
            XCTAssertEqual(values.registration % 250, 0)
            XCTAssertEqual(values.resale % 50, 0)
            previous = values
        }
        XCTAssertEqual(previous.registration, 100_000)
        XCTAssertEqual(previous.resale, 25_000)
    }

    func testBarePriceUsesRequestedUnitAndMissingPriceDoesNotGetAFakeValue() throws {
        guard case let .vehicle(scan) = VehicleIdentifierService.decodeScanOutcome(
            fromRawModelText: #"{"mk":"TOYOTA","md":"CAMRY","pr":20000}"#, currency: .usd
        ) else { return XCTFail("Expected vehicle") }
        let stored = try JSONDecoder().decode(VehicleScanResult.self, from: JSONEncoder().encode(scan))
        XCTAssertEqual(stored.estimatedPrice, "$20000")
        XCTAssertEqual(VehicleGameValues(estimate: stored.estimatedPrice)?.registration, 4000)
        XCTAssertEqual(VehicleIdentifierService.decodeScanResult(fromRawModelText: #"{"mk":"FORD"}"#)?.estimatedPrice, "—")
    }

    @MainActor
    func testCardAndControlsFitSmallScreensAndExportBothPages() throws {
        for size in [CGSize(width: 320, height: 548), CGSize(width: 568, height: 320),
                     CGSize(width: 390, height: 763), CGSize(width: 750, height: 369)] {
            let width = VehicleDossierPage.cardWidth(in: size)
            XCTAssertLessThan(width + 14, size.width)
            XCTAssertLessThanOrEqual(width * 0.778 + 88 + 4 + 44, size.height)
        }
        for page in [VehicleDossierPage.status, .specs] {
            let card = VehicleDossierCard(result: .demoSample(isChinese: true, currency: .cny),
                                          style: .gtaParody, chinese: true, width: 280, page: page, exporting: true)
            let image = try XCTUnwrap(ImageRenderer(content: card).uiImage)
            XCTAssertEqual(image.size.width, 280, accuracy: 1)
            XCTAssertEqual(image.size.height, 218, accuracy: 1)
        }
    }
}
