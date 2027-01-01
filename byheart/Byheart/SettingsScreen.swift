import ByheartCore
import ByheartKit
import SwiftData
import SwiftUI
import UIKit

struct SettingsScreen: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.openURL) private var openURL
    let theme: ByheartTheme
    let daily: DailyQuote
    let refreshDaily: () -> Void

    @Query(Library.recentlyDeleted) private var deleted: [Quote]
    @AppStorage(DailyQuote.isShownKey, store: ByheartTheme.defaults) private var showsDaily = true
    @AppStorage(DailyQuote.sourceKey, store: ByheartTheme.defaults) private var source: DailySource = .new
    @AppStorage(DailyQuote.topicsKey, store: ByheartTheme.defaults) private var topics = TopicPicks()
    @AppStorage(DailyQuote.notifiesKey, store: ByheartTheme.defaults) private var notifies = false
    @AppStorage(DailyQuote.minutesKey, store: ByheartTheme.defaults) private var minutes = DailyQuote.defaultMinutes
    @AppStorage(BackupReminder.lastExportKey, store: ByheartTheme.defaults) private var lastExport = 0.0
    @State private var isRefused = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                section("Appearance") {
                    link("Theme", theme.name, to: .themes)
                }
                section("Quote of the day") {
                    toggle("Show in library", isOn: $showsDaily).accessibilityIdentifier("daily-shown")
                    sourcePicker
                    if source != .library { link("Topics", topicsLabel, to: .topics) }
                    toggle("Daily notification", isOn: $notifies).accessibilityIdentifier("daily-notifies")
                    if notifies { timePicker }
                    if isRefused { refusal }
                    if notifies, !isRefused, daily.missesNotifications { incomplete }
                    link("Widgets", "", to: .widgets)
                }
                section("Library") {
                    link("Export and import", lastExportLabel, to: .transfer)
                    link("Recently Deleted", deleted.isEmpty ? "" : "\(deleted.count)", to: .trash)
                }
                section("Help") {
                    link("Save from Safari and Books", "", to: .help)
                }
                section("About") {
                    fact("Quotes are stored", LibraryStorage.syncs ? "In your iCloud" : "On this iPhone")
                    fact("Version", version)
                }
            }
            .padding(16)
        }
        .primerScreen()
        .navigationTitle("Settings")
        // Notifications may have been turned off in the iPhone's settings since.
        .task { if notifies { await notifiesChanged(to: true) } }
        .onChange(of: notifies) { _, isOn in Task { await notifiesChanged(to: isOn) } }
        .onChange(of: minutes) { refreshDaily() }
        .onChange(of: source) { refreshDaily() }
    }

    // MARK: Rows

    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.geist(13, .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .background(palette.header)
                .accessibilityAddTraits(.isHeader)
            rows()
        }
        .primerBox()
    }

    private func link(_ title: String, _ value: String, to route: Route) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 8) {
                line(title, value)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textMuted)
            }
            .settingsRow()
        }
        .buttonStyle(.row)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityIdentifier("settings-\(title)")
    }

    private func fact(_ title: String, _ value: String) -> some View {
        line(title, value)
            .settingsRow()
            .overlay(alignment: .top) { Hairline() }
            .accessibilityElement(children: .combine)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(value).font(.geist(14)).monospacedDigit().foregroundStyle(palette.textMuted).multilineTextAlignment(.trailing)
        }
        .font(.geist(15))
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).font(.geist(15)) }
            .settingsRow()
            .overlay(alignment: .top) { Hairline() }
    }

    private var sourcePicker: some View {
        Menu {
            Picker("Quotes from", selection: $source) {
                ForEach(DailySource.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 8) {
                line("Quotes from", source.title)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textMuted)
            }
            .foregroundStyle(palette.text)
            .settingsRow()
            .contentShape(Rectangle())
        }
        .overlay(alignment: .top) { Hairline() }
        .accessibilityLabel("Quotes from, \(source.title)")
        .accessibilityIdentifier("daily-source")
    }

    private var timePicker: some View {
        DatePicker(selection: time, displayedComponents: .hourAndMinute) { Text("Time").font(.geist(15)) }
            .settingsRow()
            .overlay(alignment: .top) { Hairline() }
            .accessibilityIdentifier("daily-time")
    }

    private var refusal: some View {
        problem("Notifications are off for Byheart. Turn them on in your iPhone\u{2019}s settings, then try again.", "Open iPhone settings") {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        }
    }

    private var incomplete: some View {
        problem("Some of the coming notifications could not be set.", "Try again", action: refreshDaily)
    }

    private func problem(_ text: String, _ button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.geist(14))
                .lineSpacing(2)
                .foregroundStyle(palette.textMuted)
            Button(button, action: action)
                .buttonStyle(PrimerButtonStyle())
        }
        .settingsRow()
        .overlay(alignment: .top) { Hairline() }
    }

    // MARK: Values

    /// Only the hour and minute count, so any day will do.
    private var time: Binding<Date> {
        let calendar = DailyPlan.calendar()
        let today = DailyPlan.day(of: .now, in: calendar)
        return Binding {
            DailyPlan.date(of: today, minutes: minutes, in: calendar) ?? .now
        } set: { date in
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    private var topicsLabel: String { topics.ids.isEmpty ? "All" : "\(topics.ids.count) of \(daily.catalog.topics.count)" }

    private var lastExportLabel: String {
        guard let date = Date(stamp: lastExport) else { return "Never exported" }
        return "Exported \(date.formatted(.dateTime.day().month()))"
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let number = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "\(number) (\(build))"
    }

    private func notifiesChanged(to isOn: Bool) async {
        if isOn {
            isRefused = !(await DailyQuote.askToNotify())
            if isRefused { return notifies = false }
        }
        refreshDaily()
    }
}

private extension View {
    func settingsRow() -> some View {
        padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
    }
}
