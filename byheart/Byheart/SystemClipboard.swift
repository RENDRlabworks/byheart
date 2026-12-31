import ByheartCore
import UIKit

extension Clipboard {
    static let system = Clipboard { UIPasteboard.general.string = $0 }
}
