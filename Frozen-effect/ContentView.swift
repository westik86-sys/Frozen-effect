import SwiftUI

struct ContentView: View {
    var body: some View {
        ZStack {
            Image("BaseScreenshot")
                .resizable()
                .scaledToFill()
                .ignoresSafeArea()

            FrozenMetalView()
                .ignoresSafeArea()
        }
    }
}

#Preview {
    ContentView()
}
