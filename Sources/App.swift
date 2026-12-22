import SwiftUI

@main struct Watchie: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  var body: some Scene {
    // SwiftUI needs a scene. Settings live in the popover, so Command-comma must not open this one.
    Settings { EmptyView() }.commands { CommandGroup(replacing: .appSettings) {} }
  }
}
