import Quartz
import SwiftUI

final class PreviewController: NSViewController, QLPreviewingController {
  private let state = ViewerState()
  override func loadView() {
    view = NSHostingView(rootView: ModelPane(state: state, preview: true))
    preferredContentSize = NSSize(width: 800, height: 580)
  }
  func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
    DispatchQueue.main.async {
      self.loadViewIfNeeded()
      self.state.load(url, preview: true, completion: handler)
    }
  }
  override func viewDidDisappear() {
    super.viewDidDisappear()
    if state.loading { state.cancel() }
  }
}
