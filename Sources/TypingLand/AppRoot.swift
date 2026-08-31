import SwiftUI
import TypingLandCore

/// 根视图：无活跃档案 → 档案选择；否则主界面
struct AppRoot: View {
    @Environment(AppModel.self) private var appModel
    @State private var showingProfileSelect = false

    var body: some View {
        Group {
            if appModel.current == nil || showingProfileSelect {
                ProfileSelectView {
                    showingProfileSelect = false
                }
            } else {
                MainView(onSwitchProfile: { showingProfileSelect = true })
            }
        }
        .frame(minWidth: 1180, minHeight: 780)
    }
}
