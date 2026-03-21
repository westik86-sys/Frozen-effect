import SwiftUI

struct ContentView: View {
    var body: some View {
        ZStack {
            Color.white
                .ignoresSafeArea()

            Text("Hello, world!")
                .font(.title)
                .foregroundStyle(.black)

            FrozenMetalView()
                .ignoresSafeArea()
        }
    }
}

#Preview {
    ContentView()
}
