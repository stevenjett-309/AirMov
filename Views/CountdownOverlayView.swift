import AirMovKit
import SwiftUI

struct CountdownOverlayView: View {
    @EnvironmentObject private var recorder: Recorder

    var body: some View {
        Group {
            if case .countdown(let count) = recorder.phase {
                CountdownView(count: count)
            } else {
                Color.clear.frame(width: 200, height: 200)
            }
        }
    }
}
