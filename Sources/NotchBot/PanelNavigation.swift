import Combine

enum ActivityPage: Equatable, Sendable {
    case queue
    case today
    case wardrobe
}

/// Owned by each `DisplayPanelController` rather than by `ActivityModel`, so a user reading Today on
/// one display does not move the panel on every other display out from under itself.
@MainActor
final class PanelNavigationModel: ObservableObject {
    @Published private(set) var page: ActivityPage = .queue

    init(page: ActivityPage = .queue) {
        self.page = page
    }

    func select(_ page: ActivityPage) {
        guard self.page != page else { return }
        self.page = page
    }

    func reset() {
        select(.queue)
    }
}
