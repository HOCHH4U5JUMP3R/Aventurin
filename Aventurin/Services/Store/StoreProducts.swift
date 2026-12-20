import Foundation

/// IAP product identifiers; must match App Store Connect for `de.sirphil.Aventurin`. Tips are consumables (buy repeatedly); Supporter Pack is non-consumable (one-time, restored across devices).
enum StoreProducts {

    // MARK: - Tip Jar (consumables)

    static let tipCoffee = "de.sirphil.Aventurin.tip.coffee"
    static let tipBeer   = "de.sirphil.Aventurin.tip.beer"
    static let tipPizza  = "de.sirphil.Aventurin.tip.pizza"

    // MARK: - Supporter Pack (non-consumable)

    static let supporterPack = "de.sirphil.Aventurin.supporter.pack"

    // MARK: - Groups

    static let allTipIDs: [String] = [tipCoffee, tipBeer, tipPizza]
    static let allNonConsumableIDs: [String] = [supporterPack]
    static let allProductIDs: [String] = allTipIDs + allNonConsumableIDs

    static func isTipJar(_ id: String) -> Bool {
        allTipIDs.contains(id)
    }

    static func isSupporterPack(_ id: String) -> Bool {
        id == supporterPack
    }
}
