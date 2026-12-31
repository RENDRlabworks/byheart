import ByheartCore
import ByheartKit
import SwiftUI

/// What the widget looks like in the theme that is picked, and how to add it.
struct WidgetScreen: View {
    @Environment(\.byheartPalette) private var palette
    private let page = DailyPages.saved()?.page(on: DailyPlan.day(of: .now))
    private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                Steps("On the Home Screen", [
                    "Touch and hold an empty spot on the Home Screen until the apps move.",
                    "Tap Edit at the top, then Add Widget.",
                    "Search for Byheart, swipe to the size you want and tap Add Widget.",
                ]) { home }
                Steps("On the Lock Screen", [
                    "Touch and hold the Lock Screen, tap Customize and pick Lock Screen.",
                    "Tap the date above the clock, or the space for widgets.",
                    "Pick Byheart from the list.",
                ]) { lock }
            }
            .padding(16)
        }
        .primerScreen()
        .navigationTitle("Widgets")
    }

    private var home: some View {
        let margins = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        return DailyWidgetView(page, .medium, margins: margins)
            .background { DailyWidgetBackground(page, .medium, margins: margins) }
            .frame(maxWidth: 364)
            .frame(height: 158)
            .clipShape(shape)
            .overlay { shape.strokeBorder(palette.border) }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)
    }

    /// The top of a Lock Screen, with a wallpaper in the theme's colour.
    private var lock: some View {
        VStack(spacing: 0) {
            DailyWidgetView(page, .aboveClock, margins: EdgeInsets())
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1)
            Text("9:41").font(.system(size: 72, weight: .medium)).accessibilityHidden(true)
            DailyWidgetView(page, .underClock, margins: EdgeInsets())
                .frame(width: 160, height: 72)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white.opacity(0.92))
        .padding(20)
        .frame(maxWidth: 364)
        .background { Color.black.overlay(palette.primary.opacity(0.24)) }
        .clipShape(shape)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }
}
