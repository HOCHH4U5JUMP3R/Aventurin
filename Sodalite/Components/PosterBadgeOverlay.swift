import SwiftUI

/// The pills in a card's top-left corner (Sodalite#79).
///
/// A leaf on purpose: it, not `MediaCard`, reads the badge store, so a batch of enrichment landing
/// invalidates the overlays and not the two hundred cards around them. The top right belongs to the
/// watched checkmark and the bottom edge to the resume bar, so the corner is free.
struct PosterBadgeOverlay: View {
    let item: MediaItem
    let fontSize: CGFloat
    /// The watched check's diameter and inset, which the rating pill mirrors (`PosterBadgePills`).
    var markSize: CGFloat? = nil
    var markInset: CGFloat? = nil

    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let appearance = dependencies.appearancePreferences
        let pills = appearance.showPosterBadges ? dependencies.posterBadgeStore.badges(for: item).pills : []
        let rating = appearance.showPosterRating ? displayedRating : nil
        if !pills.isEmpty || rating != nil {
            PosterBadgePills(pills: pills, fontSize: fontSize, rating: rating, markSize: markSize, markInset: markInset)
        }
    }

    /// A show's and a season's score is derived from their children and shows whole, also when the
    /// server still holds an older fractional mirror.
    private var displayedRating: Double? {
        guard item.kind == .series || item.kind == .season else { return item.userState?.rating }
        // The app-wide sweep's value first: it covers shows whose page was never opened.
        if let derived = dependencies.derivedRatingStore.rating(for: item.id), let value = derived { return value }
        return item.userState?.rating.map { $0.rounded() }
    }
}
