import SamaraCore
import SwiftUI

/// "How Sámara Waves Work" (info spec section 3): seven parts, each diagram before its words.
/// Pushed from the `i` sheet's first hero card.
struct WavesExplainerView: View {
    var body: some View {
        ExplainerPageView(page: UILogicInfoExplainers.waves)
    }
}
