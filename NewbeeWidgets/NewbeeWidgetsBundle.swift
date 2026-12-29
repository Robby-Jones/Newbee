import SwiftUI
import WidgetKit

@main
struct NewbeeWidgetsBundle: WidgetBundle {
    var body: some Widget {
        FeedingLiveActivity()
        SleepLiveActivity()
        FeedingHomeWidget()
    }
}
