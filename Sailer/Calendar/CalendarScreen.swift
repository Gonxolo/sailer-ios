import SailerKit
import SwiftUI

/// A person's schedule or a course's calendar.
struct CalendarScreen: View {
    let address: CalendarAddress
    @Environment(AppModel.self) private var app
    @State private var calendar: CalendarModel?

    var body: some View {
        ZStack {
            Color.clear
            if let calendar { CalendarContent(calendar: calendar) }
        }
        .onAppear {
            app.pageShown()
            if calendar == nil { calendar = CalendarModel(address, client: app.client, activity: app.activity, host: app, cache: AppModel.calendars) }
        }
    }
}

private struct CalendarContent: View {
    @Bindable var calendar: CalendarModel
    @State private var shown: CalendarEvent?
    @State private var isPicking = false
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            modes
            period
            if calendar.mode != .summary && !calendar.kinds.isEmpty { filters }
            Color(palette.divider).frame(height: 0.5)
            content
        }
        .overlay(alignment: .top) { if calendar.isLoading { ProgressView().progressViewStyle(.linear).tint(Color(palette.accentText)) } }
        .toolbar { toolbar }
        .sailerBar(palette)
        .task(id: app.sessions) { await calendar.appear() }
        .sheet(item: $shown) { EventSheet(event: $0, isPersonal: calendar.isPersonal, name: kindName($0.kind)) }
        .sheet(isPresented: $isPicking) {
            DatePicker("", selection: Binding(get: { calendar.day.start(in: .current).addingTimeInterval(12 * 3600) }, set: { calendar.go(to: Day($0, in: .current)); isPicking = false }), displayedComponents: .date)
                .datePickerStyle(.graphical).padding().presentationDetents([.medium])
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) { BarTitle(title: tr(calendar.isPersonal ? "calendar_title_personal" : "calendar_title_course"), subtitle: calendar.name ?? "") }
        ToolbarItem(placement: .topBarTrailing) {
            if let add = calendar.addEvent { Button { app.open(add.url) } label: { Image(systemName: "plus") }.accessibilityLabel(add.label.isEmpty ? tr("calendar_add_event") : add.label) }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { Task { await calendar.refresh() } } label: { Label(tr("calendar_reload"), systemImage: "arrow.clockwise") }
                Button { app.openWeb(calendar.webURL) } label: { Label(tr("calendar_open_web"), systemImage: "safari") }
                ForEach(calendar.extraTabs, id: \.url) { tab in Button(tab.label) { app.openWeb(tab.url) } }
                ReportButton { (calendar.webURL, calendar.source?.html) }
            } label: { Image(systemName: "ellipsis.circle") }
        }
    }

    private var modes: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(CalendarAddress.Mode.allCases, id: \.self) { mode in
                    Button { calendar.show(mode) } label: {
                        Text(tr(mode.key)).font(.subheadline.weight(.semibold)).padding(.horizontal, 13).frame(minHeight: 44)
                            .foregroundStyle(Color(mode == calendar.mode ? palette.accentText : palette.onSurfaceMuted))
                            .overlay(alignment: .bottom) { if mode == calendar.mode { Capsule().fill(Color(palette.accentText)).frame(height: 3).padding(.horizontal, 10) } }
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(mode == calendar.mode ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var period: some View {
        let title = Texts.dates.period(calendar.mode, calendar.day, summary: tr("calendar_summary_title")) { days in
            calendar.semesterWeeks.number(of: calendar.day).map { tr("calendar_week_title", $0, days) } ?? days
        }
        HStack(spacing: 0) {
            if calendar.mode == .summary { Text(title).font(.headline).padding(.leading, 16); Spacer() } else {
                Button { calendar.move(-1) } label: { Image(systemName: "chevron.left").tappable() }.accessibilityLabel(tr("calendar_previous"))
                Button { isPicking = true } label: { Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                Button(tr("calendar_today")) { calendar.go(to: .today()) }.font(.subheadline.weight(.semibold)).foregroundStyle(Color(palette.accentText)).tappable()
                Button { calendar.move(1) } label: { Image(systemName: "chevron.right").tappable() }.accessibilityLabel(tr("calendar_next"))
            }
        }
        .buttonStyle(.plain).frame(minHeight: 44)
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(calendar.kinds, id: \.self) { kind in
                    let isOn = !calendar.hiddenKinds.contains(kind)
                    Button { calendar.toggle(kind: kind) } label: {
                        HStack(spacing: 6) {
                            // A course's calendar colours its blocks by type.
                            if !calendar.isPersonal { Circle().fill(Color(EventColors(palette, byCourse: false).of(kind: kind).text)).frame(width: 10, height: 10) }
                            Text(kindName(kind)).font(.footnote)
                        }
                        .padding(.horizontal, 10).frame(minHeight: 30).foregroundStyle(Color(isOn ? palette.onSurface : palette.onSurfaceMuted))
                        .background(isOn ? Color(palette.accent).opacity(0.33) : .clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(isOn ? .clear : Color(palette.onSurfaceMuted).opacity(0.33))).padding(.vertical, 6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func kindName(_ kind: String) -> String { kind == CalendarEvent.other ? tr("calendar_kind_other") : kind == CalendarEvent.holiday ? tr("calendar_kind_holiday") : kind }

    @ViewBuilder private var content: some View {
        if let failure = calendar.failure { FailureView(message: failure) { Task { await calendar.refresh() } } } else if !calendar.isLoaded { Color.clear } else {
            let colors = EventColors(palette, byCourse: calendar.isPersonal)
            if calendar.mode == .summary { list(calendar.summary(), colors) } else {
                Pages(calendar: calendar) { day in page(day, colors) }
            }
        }
    }

    @ViewBuilder private func page(_ day: Day, _ colors: EventColors) -> some View {
        switch calendar.mode {
        case .day, .threeDays, .week:
            TimeGrid(days: calendar.days(from: day), events: calendar.visible, colors: colors, isPersonal: calendar.isPersonal, open: { shown = $0 }, openDay: { calendar.show(.day, $0) })
        case .month: MonthGrid(month: day.firstOfMonth, events: calendar.visible, colors: colors, isPersonal: calendar.isPersonal, openDay: { calendar.show(.day, $0) })
        case .agenda, .summary: list(calendar.agenda(from: day), colors)
        }
    }

    private func list(_ groups: [CalendarModel.Group], _ colors: EventColors) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if calendar.mode == .summary {
                    Text(tr("calendar_summary_legend")).font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted)).padding(16)
                    Toggle(tr("calendar_show_past"), isOn: $calendar.showsPast).tint(Color(palette.accent)).padding(.horizontal, 16)
                }
                if groups.isEmpty { Text(tr("calendar_empty")).foregroundStyle(Color(palette.onSurfaceMuted)).frame(maxWidth: .infinity).padding(32) }
                ForEach(groups) { group in
                    Text(Texts.dates.full(group.day)).font(.subheadline.bold()).foregroundStyle(Color(palette.accentText)).padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                    ForEach(group.events) { event in row(event, colors.of(event)) }
                }
            }
            .padding(.bottom, 24)
        }
        .refreshable { await calendar.refresh() }
    }

    private func row(_ event: CalendarEvent, _ colors: EventColors.Set) -> some View {
        Button { shown = event } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2).fill(Color(colors.text)).frame(width: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                    Text([event.isAllDay ? nil : "\(event.start.time) – \(event.end.time)", event.isSchedule || event.kind == CalendarEvent.holiday ? kindName(event.kind) : nil, event.rooms, event.source].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted))
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8).padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private extension CalendarAddress.Mode {
    var key: String {
        switch self {
        case .summary: "calendar_mode_summary"
        case .agenda: "calendar_mode_agenda"
        case .day: "calendar_mode_day"
        case .threeDays: "calendar_mode_three_days"
        case .week: "calendar_mode_week"
        case .month: "calendar_mode_month"
        }
    }
}

private struct EventSheet: View {
    let event: CalendarEvent
    let isPersonal: Bool
    let name: String
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let colors = EventColors(palette, byCourse: false).of(kind: event.kind)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(name).font(.footnote.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 4).foregroundStyle(Color(colors.text)).background(Color(colors.background), in: Capsule())
                Text(event.title).font(.title2.bold())
                Label { Text(when) } icon: { Image(systemName: "clock") }
                let details = [event.rooms.map { tr("calendar_rooms", $0) }, event.source.map { tr("calendar_source", $0) }, event.isSchedule && isPersonal ? event.courseCode.map { tr("calendar_course", $0) } : nil].compactMap { $0 }
                if !details.isEmpty { Text(details.joined(separator: "\n")).foregroundStyle(Color(palette.onSurfaceMuted)) }
                if let url = event.url {
                    Button(tr(event.isSchedule ? "calendar_open_course" : "calendar_open_event")) {
                        dismiss()
                        app.open(url)
                    }
                    .buttonStyle(FilledButton()).padding(.top, 8)
                }
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(palette.surface)).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private var when: String {
        let dates = Texts.dates
        let days = event.firstDay == event.lastDay ? dates.full(event.firstDay) : "\(dates.full(event.firstDay)) – \(dates.full(event.lastDay))"
        return event.isAllDay ? days : "\(days)\n\(event.start.time) – \(event.end.time)"
    }
}

/// The periods side by side, following the finger from one to the next.
private struct Pages<Period: View>: View {
    let calendar: CalendarModel
    @ViewBuilder let period: (Day) -> Period
    @State private var shown: Int?

    init(calendar: CalendarModel, @ViewBuilder period: @escaping (Day) -> Period) {
        self.calendar = calendar
        self.period = period
        _shown = State(initialValue: calendar.page)
    }

    var body: some View {
        GeometryReader { room in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(CalendarModel.pages, id: \.self) { page in
                        period(calendar.day(at: page)).frame(width: room.size.width, height: room.size.height).clipped()
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $shown)
        }
        .onChange(of: shown) { if let shown { calendar.select(page: shown) } }
        .onChange(of: calendar.page) { if shown != calendar.page { withAnimation { shown = calendar.page } } }
    }
}

/// A column per day, with every hour stretched to fill the screen.
private struct TimeGrid: View {
    let days: [Day]
    let events: [CalendarEvent]
    let colors: EventColors
    let isPersonal: Bool
    let open: (CalendarEvent) -> Void
    let openDay: (Day) -> Void
    @Environment(\.palette) private var palette

    private static let gutter: CGFloat = 28

    var body: some View {
        let layouts = days.map { DayLayout($0, events) }
        let hours = DayLayout.hours(events, days[0], days[days.count - 1])
        let today = Day.today()
        VStack(spacing: 0) {
            GeometryReader { room in header(columns(layouts, room.size.width), today) }.frame(height: 42)
            let rows = min(layouts.map(\.allDay.count).max() ?? 0, 3)
            if rows > 0 {
                GeometryReader { room in
                    let places = columns(layouts, room.size.width)
                    ForEach(Array(layouts.enumerated()), id: \.offset) { i, layout in
                        ForEach(Array(layout.allDay.prefix(3).enumerated()), id: \.offset) { row, event in
                            block(event, isWide: false).frame(width: max(places[i].width - 2, 0), height: 18).offset(x: places[i].minX + 1, y: CGFloat(row) * 20 + 1)
                        }
                    }
                }
                .frame(height: CGFloat(rows) * 20 + 2)
            }
            Color(palette.divider).frame(height: 0.5)
            GeometryReader { room in
                let hour = max(34, room.size.height / CGFloat(hours.count))
                ScrollView { grid(layouts, hours, columns(layouts, room.size.width), hour, today).frame(width: room.size.width, height: hour * CGFloat(hours.count)) }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    /// Weekends without anything on them take less room.
    private func columns(_ layouts: [DayLayout], _ width: CGFloat) -> [CGRect] {
        let weights = layouts.map { $0.day.isWeekend && layouts.count > 1 && $0.allDay.isEmpty && $0.timed.isEmpty ? 0.55 : 1.0 }
        let unit = max(width - Self.gutter, 0) / weights.reduce(0, +)
        var x = Self.gutter
        return weights.map { weight in
            defer { x += unit * weight }
            return CGRect(x: x, y: 0, width: unit * weight, height: 0)
        }
    }

    private func header(_ columns: [CGRect], _ today: Day) -> some View {
        ForEach(Array(days.enumerated()), id: \.offset) { i, day in
            Button { if days.count > 1 { openDay(day) } } label: {
                VStack(spacing: 1) {
                    Text(days.count == 1 ? Texts.dates.weekdayInFull(day) : Texts.dates.weekday(day)).font(.system(size: 11)).foregroundStyle(Color(palette.onSurfaceMuted)).lineLimit(1)
                    Text("\(day.day)").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(day == today ? palette.onAccent : palette.onSurface)).frame(width: 24, height: 24).background(day == today ? Color(palette.accent) : .clear, in: Circle())
                }
                .frame(width: columns[i].width, height: 42).background(shade(day, today)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).offset(x: columns[i].minX).accessibilityLabel(Texts.dates.title(day))
        }
    }

    private func shade(_ day: Day, _ today: Day) -> Color {
        if days.count == 1 { return .clear }
        return day == today ? Color(palette.accent).opacity(0.08) : day.isWeekend ? Color(palette.stripe) : .clear
    }

    private func grid(_ layouts: [DayLayout], _ hours: Range<Int>, _ columns: [CGRect], _ hour: CGFloat, _ today: Day) -> some View {
        func y(_ minute: Int) -> CGFloat { (CGFloat(minute) / 60 - CGFloat(hours.lowerBound)) * hour }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                shade(day, today).frame(width: columns[i].width).overlay(alignment: .leading) { Color(palette.divider).frame(width: 0.5) }.offset(x: columns[i].minX)
            }
            ForEach(Array(hours), id: \.self) { at in
                Color(palette.divider).frame(height: 0.5).padding(.leading, Self.gutter).offset(y: y(at * 60))
                Text(String(format: "%02d", at)).font(.system(size: 10)).foregroundStyle(Color(palette.onSurfaceMuted)).offset(x: 6, y: y(at * 60) + 2)
            }
            .accessibilityHidden(true)
            ForEach(Array(layouts.enumerated()), id: \.offset) { i, layout in
                ForEach(Array(layout.timed.enumerated()), id: \.offset) { _, place in
                    let width = columns[i].width / CGFloat(place.columns)
                    block(place.event, isWide: days.count == 1 && place.columns == 1)
                        .frame(width: max(width - 2, 0), height: max(y(place.to) - y(place.from), 18) - 2, alignment: .topLeading)
                        .offset(x: columns[i].minX + CGFloat(place.column) * width + 1, y: y(place.from) + 1)
                }
            }
            if let i = days.firstIndex(of: today) {
                TimelineView(.everyMinute) { time in
                    let now = Moment(time.date, in: .current)
                    if hours.contains(now.minute / 60) {
                        ZStack(alignment: .topLeading) {
                            Color(palette.now).opacity(0.35).frame(height: 1.5).padding(.leading, Self.gutter)
                            Color(palette.now).frame(width: columns[i].width, height: 1.5).offset(x: columns[i].minX)
                            Text(now.time).font(.system(size: 9)).foregroundStyle(.white).frame(width: Self.gutter - 1, height: 13).background(Color(palette.now), in: RoundedRectangle(cornerRadius: 2)).offset(y: -6)
                        }
                        .offset(y: y(now.minute))
                    }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    /// The most important first, cut to what fits.
    private func block(_ event: CalendarEvent, isWide: Bool) -> some View {
        let tints = colors.of(event)
        let time = isWide ? "\(event.start.time) – \(event.end.time)" : event.start.time
        let lines: [String?] = event.isAllDay ? [event.title]
            : !event.isSchedule ? [event.title, isWide ? event.source : nil, time]
            : isPersonal && isWide ? [event.title, [event.kind, event.rooms].compactMap { $0 }.joined(separator: " · "), event.courseCode, time]
            : isPersonal ? [event.courseCode ?? event.title, event.kind, event.rooms, time]
            : isWide ? [event.kind, event.title, event.rooms, time] : [event.kind, event.rooms, time]
        return Button { open(event) } label: {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.compactMap { $0 }.enumerated()), id: \.offset) { i, line in
                    Text(line).fontWeight(i == 0 ? .bold : .regular).lineLimit(i == 0 && !event.isSchedule && !event.isAllDay ? 3 : 1)
                }
            }
            .font(.system(size: isWide ? 13 : 10)).foregroundStyle(Color(tints.text)).padding(.horizontal, 3).padding(.vertical, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(tints.background)).clipShape(RoundedRectangle(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(tints.border)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel([event.title, event.isSchedule ? event.kind : nil, event.isAllDay ? nil : "\(event.start.time) – \(event.end.time)", event.rooms].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The month, each day with as many of its events as fit.
private struct MonthGrid: View {
    let month: Day
    let events: [CalendarEvent]
    let colors: EventColors
    let isPersonal: Bool
    let openDay: (Day) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let first = month.monday
        let weeks = ((month.adding(months: 1) + -1).number - first.number) / 7 + 1
        let today = Day.today()
        // Holidays first, then all day, then by time.
        let near = events.filter { $0.overlaps(first, first + (weeks * 7 - 1)) }.sorted { a, b in
            let ranks = [a, b].map { ($0.kind == CalendarEvent.holiday ? 0 : 1, $0.isAllDay ? 0 : 1) }
            return ranks[0] != ranks[1] ? ranks[0] < ranks[1] : a.start < b.start
        }
        VStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(0..<7, id: \.self) { Text(Texts.dates.weekday(first + $0)).font(.system(size: 11)).foregroundStyle(Color(palette.onSurfaceMuted)).frame(maxWidth: .infinity) } }.frame(height: 24).accessibilityHidden(true)
            ForEach(0..<weeks, id: \.self) { week in
                Color(palette.divider).frame(height: 0.5)
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        let day = first + (week * 7 + i)
                        cell(day, near.filter { $0.occurs(on: day) }, isToday: day == today)
                            .overlay(alignment: .leading) { if i > 0 { Color(palette.divider).frame(width: 0.5) } }
                    }
                }
            }
        }
    }

    private func cell(_ day: Day, _ events: [CalendarEvent], isToday: Bool) -> some View {
        let isInMonth = day.month == month.month
        return Button { openDay(day) } label: {
            GeometryReader { room in
                let fit = max(Int((room.size.height - 24) / 15), 0)
                let shown = events.count <= fit ? events.count : max(fit - 1, 0)
                VStack(spacing: 1) {
                    Text("\(day.day)").font(.system(size: 12, weight: isToday ? .bold : .regular)).foregroundStyle(Color(isToday ? palette.onAccent : isInMonth ? palette.onSurface : palette.onSurfaceMuted)).opacity(isInMonth || isToday ? 1 : 0.5)
                        .frame(width: 20, height: 20).background(isToday ? Color(palette.accent) : .clear, in: Circle()).padding(.top, 1)
                    ForEach(Array(events.prefix(shown).enumerated()), id: \.offset) { _, event in
                        let tints = colors.of(event)
                        Text(event.isAllDay || !event.isSchedule ? event.title : isPersonal ? event.courseCode ?? event.title : event.kind).font(.system(size: 9.5)).lineLimit(1).foregroundStyle(Color(tints.text)).padding(.horizontal, 2)
                            .frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14, alignment: .leading).background(Color(tints.background), in: RoundedRectangle(cornerRadius: 3))
                    }
                    if shown < events.count { Text(tr("calendar_more", count: events.count - shown)).font(.system(size: 9.5)).foregroundStyle(Color(palette.onSurfaceMuted)).lineLimit(1) }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 1.5).frame(width: room.size.width, height: room.size.height)
            }
            .background(day.isWeekend || !isInMonth ? Color(palette.stripe) : .clear).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(([Texts.dates.title(day)] + events.map(\.title)).joined(separator: ", "))
    }
}
