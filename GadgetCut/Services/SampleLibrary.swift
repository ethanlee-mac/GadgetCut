import Foundation

// MARK: - SampleLibrary

/// Offline sample used by "Explore with sample JSON". Media files live in
/// `GadgetCut/Resources/SampleMedia` so the first run needs no network.
enum SampleLibrary {
    static let fileName = "asometech-140w.json"

    static let payload = PickPayload(
        v: 2,
        url: "https://www.aliexpress.com/item/1005006842.html",
        marketplace: "aliexpress",
        title: "ASOMETECH 140W GaN 충전 스테이션",
        brand: "ASOMETECH",
        priceText: "USD 46.10",
        currency: "USD",
        images: [
            "sample://product-hero.jpg",
            "sample://cable.jpg",
            "sample://product-detail.jpg",
            "sample://lifestyle.jpg",
            "sample://phone-frame.jpg",
            "sample://video-hands.jpg",
            "sample://video-laptop.jpg",
            "sample://ugreen.jpg"
        ],
        features: [
            "140W total output with PD 3.1",
            "7 USB-C + 1 USB-A, 8-in-1",
            "Charges a 16-inch MacBook Pro at 96W",
            "TFT display shows live wattage",
            "GaN design, 40% smaller than the old brick",
            "8-layer overheat and overcurrent protection",
            "Travel adapter kit included",
            "1.5m 240W USB-C cable in the box"
        ],
        videos: [],
        description: "A desktop charging station with seven USB-C ports, one USB-A port, and a live TFT power display. 140W total output with PD 3.1. The $46 price includes a 240W cable and travel adapters.",
        hasVideoTag: false,
        rating: "4.9"
    )

    static let jsonText: String = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(payload), let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }()

    static let descriptionText = payload.description ?? ""
}
