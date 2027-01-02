import SwiftUI

/// App shell: the shared top bar (`Today | Week` · `✎ Note` · `i`), the layout metrics for the
/// current device class, and the sheets. Day and Week content sit below the top bar.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var notes: FieldNoteStore
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    /// On phones with a home indicator the Day stack may run this far into the bottom safe
    /// area (staying clear of the indicator itself) so all four plots fit at their budgets.
    private static let bottomOverflow: CGFloat = 18

    var body: some View {
        GeometryReader { proxy in
            let metrics: LayoutMetrics = LayoutMetrics.resolve(
                width: proxy.size.width,
                height: proxy.size.height,
                dynamicType: model.dynamicTypeOverride ?? systemTypeSize
            )
            let extra: CGFloat = proxy.safeAreaInsets.bottom >= 30 ? RootView.bottomOverflow : 0
            let fullHeight: CGFloat = proxy.size.height + extra
            let contentHeight: CGFloat = max(0, fullHeight - metrics.topBarH - metrics.topBarGap)
            VStack(spacing: 0) {
                TopBar()
                    .frame(height: metrics.topBarH)
                    .padding(.bottom, metrics.topBarGap)
                content(height: contentHeight)
                    .frame(height: contentHeight, alignment: .top)
            }
            .padding(.horizontal, metrics.sidePad)
            .frame(width: proxy.size.width, height: fullHeight, alignment: .top)
            .environment(\.layoutMetrics, metrics)
        }
        .background(Palette.night.ignoresSafeArea())
        .sheet(isPresented: $model.showSources) {
            SourcesSheet()
                .environmentObject(model)
                .environmentObject(notes)
        }
        .sheet(isPresented: $model.showHistory) {
            WeatherHistorySheet()
                .environmentObject(model)
                .environmentObject(notes)
        }
        .sheet(item: $model.noteContext) { context in
            FieldNoteSheet(context: context)
                .environmentObject(model)
                .environmentObject(notes)
        }
        .sheet(item: $model.selectedAlert) { alert in
            AlertSheet(alert: alert)
        }
        .dynamicTypeSize(model.dynamicTypeOverride ?? systemTypeSize)
    }

    @ViewBuilder
    private func content(height: CGFloat) -> some View {
        switch model.phase {
        case .loading:
            DaySkeleton(availableHeight: height)
        case .empty:
            EmptyStateView()
        case .loaded:
            if model.section == .today {
                TodayView(availableHeight: height)
            } else {
                WeekView()
            }
        }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        HStack(spacing: 8) {
            segments
            Spacer(minLength: 4)
            noteButton
            sourcesButton
        }
    }

    private var segments: some View {
        HStack(spacing: 0) {
            segment("Today", .today)
            segment("Week", .week)
        }
        .padding(2)
        .frame(width: metrics.isAccessibility ? 210 : (metrics.isCompact ? 130 : 152), height: metrics.topBarH)
        .background(Palette.track, in: Capsule())
    }

    private func segment(_ title: String, _ section: AppModel.Section) -> some View {
        let selected: Bool = model.section == section
        return Button {
            if section == .today { model.goToday() } else { model.showWeek() }
        } label: {
            Text(title)
                .font(.system(size: metrics.tabFont, weight: .semibold))
                .foregroundStyle(selected ? Palette.text : Palette.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(selected ? Palette.activeFill : Color.clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("section-\(section.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var noteButton: some View {
        Button {
            model.startNote()
        } label: {
            Text("✎ Note")
                .font(.system(size: metrics.tabFont - 1, weight: .semibold))
                .foregroundStyle(Palette.text)
                .frame(width: metrics.isAccessibility ? 110 : (metrics.isCompact ? 62 : 78), height: metrics.topBarH)
                .background(Palette.surface, in: Capsule())
                .overlay(Capsule().stroke(Palette.border, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.phase != .loaded)
        .opacity(model.phase == .loaded ? 1 : 0.45)
        .accessibilityIdentifier("note-button")
        .accessibilityLabel("Add field note")
    }

    private var sourcesButton: some View {
        Button {
            model.showSources = true
        } label: {
            Text("i")
                .font(.system(size: metrics.tabFont + 1, weight: .bold, design: .serif))
                .italic()
                .foregroundStyle(Palette.text)
                .frame(width: metrics.topBarH, height: metrics.topBarH)
                .background(Palette.surface, in: Circle())
                .overlay(Circle().stroke(Palette.border, lineWidth: 1))
                .padding(7)
                .contentShape(Rectangle())
                .padding(-7)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sources-button")
        .accessibilityLabel("Sources")
    }
}

// MARK: - States (spec section 11)

/// First launch with no cache and no connection.
struct EmptyStateView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics
    @State private var retrying = false

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("No cached forecast — connect to refresh")
                .font(.system(size: 15 * metrics.scale, weight: .medium))
                .foregroundStyle(Palette.text)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("empty-state")
            Button {
                retrying = true
                Task {
                    await model.refresh()
                    retrying = false
                }
            } label: {
                Text(retrying ? "Retrying…" : "Retry")
                    .font(.system(size: 15 * metrics.scale, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 44)
                    .background(Palette.activeFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(retrying)
            .accessibilityIdentifier("retry-button")
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// Loading silhouettes at the exact Day row heights, so nothing shifts when data arrives.
struct DaySkeleton: View {
    @Environment(\.layoutMetrics) private var metrics
    let availableHeight: CGFloat

    var body: some View {
        let heights: [CGFloat] = DayFit.plotHeights(metrics: metrics, availableHeight: availableHeight, showsMap: true)
        VStack(spacing: 0) {
            block(metrics.headerH, radius: 6).padding(.bottom, metrics.headerGap)
            block(metrics.stripH, radius: 6).padding(.bottom, metrics.stripGap)
            Color.clear.frame(height: metrics.alertH).padding(.bottom, metrics.alertGap)
            block(metrics.mapH, radius: 10)
            block(metrics.pinBarH, radius: 6).padding(.bottom, metrics.pinBarGap)
            Color.clear.frame(height: metrics.timeChipH + metrics.timeChipGap)
            ForEach(0..<4, id: \.self) { index in
                Color.clear.frame(height: metrics.plotHeaderH)
                block(heights[index], radius: 8)
            }
            Color.clear.frame(height: metrics.timeAxisH)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading conditions")
        .accessibilityIdentifier("skeleton")
    }

    private func block(_ height: CGFloat, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Palette.track)
            .frame(height: max(0, height - 2))
            .padding(.vertical, 1)
    }
}

/// Official IMN notice, shown unchanged.
struct AlertSheet: View {
    let alert: AlertVM
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Official notice")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.amber)
                    Text(alert.summary.isEmpty ? alert.title : alert.summary)
                        .font(.system(size: 17))
                        .foregroundStyle(Palette.text)
                    if !alert.url.isEmpty, let url = URL(string: alert.url) {
                        Link("Open the IMN notice", destination: url)
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Palette.night)
            .navigationTitle(alert.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
