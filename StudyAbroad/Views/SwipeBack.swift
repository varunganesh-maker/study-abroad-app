import UIKit

/// The journal screens hide the navigation bar (they draw their own "‹ Back" button), and iOS turns
/// off the swipe-from-the-left-edge back gesture when the bar is hidden. This turns it back on for
/// every navigation stack, as long as there's a screen to go back to.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer == interactivePopGestureRecognizer ? viewControllers.count > 1 : true
    }
}
