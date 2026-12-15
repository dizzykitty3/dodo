import Foundation
import WidgetKit

extension TodayWidgetData {
    func publish() {
        guard let defaults = UserDefaults(suiteName: TodayWidgetData.group),
              let data = try? JSONEncoder().encode(self),
              data != defaults.data(forKey: TodayWidgetData.storageKey) else { return }
        defaults.set(data, forKey: TodayWidgetData.storageKey)
        WidgetCenter.shared.reloadTimelines(ofKind: TodayWidgetData.kind)
    }
}
