import SamaraCore
import SwiftUI

/// "How Heat (WBGT) Works" (info spec section 4): four parts. Weather context, not a medical
/// or safety score. Pushed from the `i` sheet's second hero card.
struct HeatExplainerView: View {
    var body: some View {
        ExplainerPageView(page: UILogicInfoExplainers.heat)
    }
}
