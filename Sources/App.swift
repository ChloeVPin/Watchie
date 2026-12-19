import SwiftUI

@main struct Watchie: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  var body: some Scene { Settings { EmptyView() } }
}
