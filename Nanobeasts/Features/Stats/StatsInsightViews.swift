import Charts
import SwiftUI

// MARK: - Shared chrome

/// Dark panel lit from the top by its tint, with a hairline edge that fades downward.
struct StatsPanelModifier: ViewModifier {
    var tint: Color = NanoTheme.teal
    var glow: Double = 0.16
    var radius: CGFloat = 28
    var padding: CGFloat = 18

    func body(content: Content) -> some View {
        let shape = PixelRect(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(NanoTheme.panel)
                    .overlay {
                        RadialGradient(colors: [tint.opacity(glow), .clear],
                                       center: .top, startRadius: 0, endRadius: 280)
                            .clipShape(shape)
                    }
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(colors: [NanoTheme.ink.opacity(0.13), NanoTheme.ink.opacity(0.03)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 1)
                    }
            }
    }
}

extension View {
    /// Renders shadowed content into one bitmap, so scrolling moves a finished
    /// image instead of recomputing every shadow each frame. The margin keeps
    /// the shadows from being clipped.
    func flattenedShadows(margin: CGFloat) -> some View {
        padding(margin).drawingGroup().padding(-margin)
    }

    func statsPanel(tint: Color = NanoTheme.teal, glow: Double = 0.16, padding: CGFloat = 18) -> some View {
        modifier(StatsPanelModifier(tint: tint, glow: glow, padding: padding))
    }
}

/// Numbered dex-style section label: `03  TRENDS ───────`.
struct StatsSectionHeader<Trailing: View>: View {
    let number: Int
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Text(String(format: "%02d", number))
                .font(NanoFont.Silk.spaceMono(11, bold: true))
                .foregroundStyle(NanoTheme.teal)
            Text(title)
                .font(NanoFont.Silk.aldrich(14))
                .tracking(1.4)
                .foregroundStyle(NanoTheme.text)
                .lineLimit(1)
                .fixedSize()
                .layoutPriority(1)
            Rectangle()
                .fill(LinearGradient(colors: [NanoTheme.ink.opacity(0.14), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)
                .frame(minWidth: 8)
            trailing
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension StatsSectionHeader where Trailing == EmptyView {
    init(number: Int, title: String) {
        self.init(number: number, title: title) { EmptyView() }
    }
}

/// Renders an `InsightLine`, coloring its highlighted runs.
struct InsightText: View {
    let line: InsightLine
    var tint: Color = NanoTheme.teal
    var base: Color = NanoTheme.text

    var body: some View {
        line.runs.reduce(Text(verbatim: "")) { partial, run in
            let piece = Text(verbatim: run.text).foregroundColor(run.isHighlighted ? tint : base)
            return Text("\(partial)\(piece)")
        }
    }
}

/// Opal-style segmented range control.
struct StatsRangePicker: View {
    @Binding var range: TrendRange

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TrendRange.allCases) { option in
                Button {
                    withAnimation(.snappy(duration: 0.25)) { range = option }
                } label: {
                    Text(option.rawValue.localizedForDisplay)
                        .font(NanoFont.Silk.aldrich(12))
                        .foregroundStyle(range == option ? NanoTheme.onAccent : NanoTheme.secondaryText)
                        .frame(width: 38, height: 30)
                        .background(PixelRect(cornerRadius: 8).fill(range == option ? NanoTheme.teal : .clear))
                        .contentShape(PixelRect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.accessibilityName)
                .accessibilityAddTraits(range == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(PixelRect(cornerRadius: 8).fill(NanoTheme.ink.opacity(0.06)))
    }
}

/// Four corner brackets, like a scanner viewfinder.
struct ScannerBrackets: Shape {
    var length: CGFloat = 14

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (corner, dx, dy) in [(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0),
                                 (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                                 (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0),
                                 (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0)] {
            path.move(to: CGPoint(x: corner.x + dx * length, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * length))
        }
        return path
    }
}

// MARK: - Trends

struct StatsTrendsCard: View {
    let trends: [TrendRange: TrendSnapshot]
    let dailyGoal: Int

    @State private var range: TrendRange = .week
    @State private var selectedDate: Date?

    var body: some View {
        if let snapshot = trends[range] {
            content(snapshot)
                .statsPanel()
                .onChange(of: range) { selectedDate = nil }
        }
    }

    private func content(_ snapshot: TrendSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("AVG / DAY")
                        .font(NanoFont.Silk.aldrich(9)).tracking(1.2)
                        .foregroundStyle(NanoTheme.secondaryText)
                    Text(snapshot.averageSteps.formatted())
                        .font(NanoFont.Silk.aldrich(30))
                        .foregroundStyle(NanoTheme.text)
                        .contentTransition(.numericText())
                }
                Spacer()
                StatsRangePicker(range: $range)
            }

            InsightText(line: snapshot.headline)
                .font(HomeV3Font.jersey(20))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            chart(snapshot)

            HStack(spacing: 0) {
                metric(String(localized: "GOAL DAYS"), "\(snapshot.goalDays)/\(snapshot.dayCount)", tint: NanoTheme.text)
                divider
                metric(String(localized: "\(range.dayCount)-DAY TOTAL"), snapshot.totalSteps.formatted(.number.notation(.compactName)),
                       tint: NanoTheme.text)
                divider
                if let delta = snapshot.deltaPercent {
                    metric(String(localized: "VS PREV"), "\(delta >= 0 ? "▲" : "▼") \(abs(delta))%",
                           tint: delta >= 0 ? NanoTheme.green : NanoTheme.orange)
                } else {
                    metric(String(localized: "VS PREV"), "—", tint: NanoTheme.secondaryText)
                }
            }
            .padding(.vertical, 12)
            .background(PixelRect(cornerRadius: 16, style: .continuous).fill(NanoTheme.ink.opacity(0.04)))
        }
    }

    private var divider: some View {
        Rectangle().fill(NanoTheme.ink.opacity(0.08)).frame(width: 1, height: 28)
    }

    private func metric(_ title: String, _ value: String, tint: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(NanoFont.Silk.aldrich(16))
                .foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(title)
                .font(NanoFont.Silk.aldrich(8)).tracking(1.1)
                .foregroundStyle(NanoTheme.mutedText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func highlighted(in snapshot: TrendSnapshot) -> TrendPoint? {
        guard let selectedDate else { return snapshot.best }
        let unit: Calendar.Component = snapshot.range == .year ? .month : .day
        return snapshot.points.first {
            Calendar.autoupdatingCurrent.isDate($0.date, equalTo: selectedDate, toGranularity: unit)
        } ?? snapshot.best
    }

    private func select(_ location: CGPoint, in bounds: CGRect, proxy: ChartProxy, unit: Calendar.Component) {
        guard bounds.contains(location),
              let date: Date = proxy.value(atX: location.x - bounds.minX) else { return }
        if let selectedDate, Calendar.current.isDate(date, equalTo: selectedDate, toGranularity: unit) { return }
        selectedDate = date
    }

    private func chart(_ snapshot: TrendSnapshot) -> some View {
        let focus = highlighted(in: snapshot)
        let unit: Calendar.Component = snapshot.range == .year ? .month : .day
        return Chart {
            ForEach(snapshot.points) { point in
                let isFocus = point.date == focus?.date
                BarMark(x: .value("Date", point.date, unit: unit),
                        y: .value("Steps", point.steps),
                        width: .ratio(snapshot.range == .month ? 0.7 : 0.55))
                    .clipShape(PixelRect(cornerRadius: snapshot.range == .month ? 3 : 6))
                    .foregroundStyle(isFocus
                        ? LinearGradient(colors: [NanoTheme.teal, NanoTheme.teal.opacity(0.35)],
                                         startPoint: .top, endPoint: .bottom)
                        : LinearGradient(colors: [NanoTheme.ink.opacity(0.24), NanoTheme.ink.opacity(0.06)],
                                         startPoint: .top, endPoint: .bottom))
                    .annotation(position: .top, spacing: 4) {
                        if isFocus, point.steps > 0 {
                            Text(point.steps.formatted(.number.notation(.compactName)))
                                .font(NanoFont.Silk.spaceMono(10, bold: true))
                                .foregroundStyle(NanoTheme.teal)
                        }
                    }
            }
            RuleMark(y: .value("Goal", dailyGoal))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                .foregroundStyle(NanoTheme.text.opacity(0.32))
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    Text("GOAL")
                        .font(NanoFont.Silk.aldrich(7)).tracking(1)
                        .foregroundStyle(NanoTheme.text.opacity(0.4))
                }
        }
        .chartYScale(domain: 0...snapshot.chartMaximum)
        .chartYAxis(.hidden)
        .chartXAxis {
            switch snapshot.range {
            case .week:
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            case .month:
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            case .year:
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.narrow), centered: true)
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame {
                    let bounds = geometry[plot]
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { location in
                            select(location, in: bounds, proxy: proxy, unit: unit)
                        }
                        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { drag in
                            // Leave vertical swipes to the page. During a scrub,
                            // only redraw when crossing into a different bar.
                            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
                            select(drag.location, in: bounds, proxy: proxy, unit: unit)
                        })
                }
            }
        }
        .font(NanoFont.Silk.aldrich(9))
        .foregroundStyle(NanoTheme.secondaryText)
        .frame(height: 170)
        .animation(.snappy(duration: 0.3), value: snapshot.range)
        .accessibilityLabel("\(snapshot.range.accessibilityName) steps chart")
        .accessibilityValue(snapshot.headline.plainText)
    }
}

// MARK: - Rhythm

struct StatsRhythmCard: View {
    let rhythm: RhythmSnapshot?

    var body: some View {
        Group {
            if let rhythm {
                content(rhythm)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(NanoTheme.teal)
                    Text("Your daily rhythm appears after about a week of walking.")
                        .font(NanoFont.Silk.spaceMono(12))
                        .foregroundStyle(NanoTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
        }
        .statsPanel(tint: NanoTheme.cyan, glow: 0.18)
    }

    private func content(_ rhythm: RhythmSnapshot) -> some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                InsightText(line: rhythm.headline)
                    .font(NanoFont.Silk.aldrich(20))
                if let pace = rhythm.todayPace {
                    InsightText(line: pace, tint: rhythm.todayIsAhead ? NanoTheme.green : NanoTheme.orange,
                                base: NanoTheme.secondaryText)
                        .font(NanoFont.Silk.spaceMono(12))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(PixelRect(cornerRadius: 8).fill(NanoTheme.ink.opacity(0.05)))
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)

            VStack(spacing: 6) {
                let peak = max(rhythm.hourlyAverages.max() ?? 1, 1)
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<24, id: \.self) { hour in
                        let isPeak = rhythm.peakHours.contains(hour)
                        let fraction = CGFloat(rhythm.hourlyAverages[hour]) / CGFloat(peak)
                        PixelRect(cornerRadius: 8)
                            .fill(isPeak
                                  ? AnyShapeStyle(LinearGradient(colors: [NanoTheme.teal, NanoTheme.cyan],
                                                                 startPoint: .bottom, endPoint: .top))
                                  : AnyShapeStyle(NanoTheme.ink.opacity(0.13)))
                            .frame(height: max(4, 74 * fraction))
                            .shadow(color: isPeak ? NanoTheme.teal.opacity(0.7) : .clear, radius: isPeak ? 6 : 0)
                    }
                }
                .frame(height: 74, alignment: .bottom)
                .flattenedShadows(margin: 12)
                HStack {
                    let labels = ["12A", "6A", "12P", "6P", "12A"]
                    ForEach(labels.indices, id: \.self) { index in
                        Text(labels[index])
                        if index < labels.count - 1 { Spacer(minLength: 0) }
                    }
                }
                .font(NanoFont.Silk.spaceMono(9))
                .foregroundStyle(NanoTheme.mutedText)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Average steps by hour of day")
            .accessibilityValue(rhythm.headline.plainText)

            HStack(spacing: 10) {
                weekdayTile(rhythm)
                weekendTile(rhythm)
            }

            Text("Based on your last \(rhythm.sampledDays) days")
                .font(NanoFont.Silk.spaceMono(10))
                .foregroundStyle(NanoTheme.mutedText)
        }
    }

    private func weekdayTile(_ rhythm: RhythmSnapshot) -> some View {
        let symbols = Calendar.autoupdatingCurrent.veryShortWeekdaySymbols
        let peak = max(rhythm.weekdayAverages.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text("STRONGEST DAY")
                .font(NanoFont.Silk.aldrich(8)).tracking(1.2)
                .foregroundStyle(NanoTheme.secondaryText)
            Text(Calendar.autoupdatingCurrent.weekdaySymbols[rhythm.bestWeekday])
                .font(NanoFont.Silk.aldrich(17))
                .foregroundStyle(NanoTheme.text)
                .lineLimit(1).minimumScaleFactor(0.7)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<7, id: \.self) { day in
                    VStack(spacing: 4) {
                        PixelRect(cornerRadius: 2)
                            .fill(day == rhythm.bestWeekday ? NanoTheme.teal : NanoTheme.ink.opacity(0.14))
                            .frame(height: max(3, 30 * CGFloat(rhythm.weekdayAverages[day]) / CGFloat(peak)))
                        Text(symbols[day])
                            .font(NanoFont.Silk.spaceMono(8))
                            .foregroundStyle(day == rhythm.bestWeekday ? NanoTheme.teal : NanoTheme.mutedText)
                    }
                }
            }
            .frame(height: 44, alignment: .bottom)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PixelRect(cornerRadius: 18, style: .continuous).fill(NanoTheme.ink.opacity(0.04)))
        .accessibilityElement(children: .combine)
    }

    private func weekendTile(_ rhythm: RhythmSnapshot) -> some View {
        let lift = rhythm.weekendLiftPercent
        let tint = lift >= 0 ? NanoTheme.green : NanoTheme.orange
        return VStack(alignment: .leading, spacing: 10) {
            Text("WEEKENDS")
                .font(NanoFont.Silk.aldrich(8)).tracking(1.2)
                .foregroundStyle(NanoTheme.secondaryText)
            Text("\(lift >= 0 ? "+" : "−")\(abs(lift))%")
                .font(NanoFont.Silk.aldrich(26))
                .foregroundStyle(tint)
            Text(lift >= 0 ? "more than weekdays" : "less than weekdays")
                .font(NanoFont.Silk.spaceMono(10))
                .foregroundStyle(NanoTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(PixelRect(cornerRadius: 18, style: .continuous).fill(NanoTheme.ink.opacity(0.04)))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Records

struct StatsRecordsGrid: View {
    let records: [PersonalRecord]
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(record.title)
                            .font(NanoFont.Silk.aldrich(8)).tracking(1.2)
                            .foregroundStyle(NanoTheme.teal)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if record.isNew {
                            Text("NEW")
                                .font(NanoFont.Silk.aldrich(8)).tracking(1)
                                .foregroundStyle(NanoTheme.onAccent)
                                .padding(.horizontal, 6).frame(height: 16)
                                .background(PixelRect(cornerRadius: 8).fill(NanoTheme.teal))
                        } else {
                            Text(String(format: "#%02d", index + 1))
                                .font(NanoFont.Silk.spaceMono(9))
                                .foregroundStyle(NanoTheme.mutedText)
                        }
                    }
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text(record.value)
                            .font(NanoFont.Silk.aldrich(22))
                            .foregroundStyle(NanoTheme.text)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        if !record.unit.isEmpty {
                            Text(record.unit)
                                .font(NanoFont.Silk.aldrich(10))
                                .foregroundStyle(NanoTheme.secondaryText)
                        }
                    }
                    Text(record.caption)
                        .font(NanoFont.Silk.spaceMono(10))
                        .foregroundStyle(NanoTheme.mutedText)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    PixelRect(cornerRadius: 20, style: .continuous)
                        .fill(NanoTheme.panel)
                        .overlay(alignment: .topLeading) {
                            // A notched accent along the top edge, like a dex data plate.
                            PixelRect(cornerRadius: 8).fill(NanoTheme.teal.opacity(0.7))
                                .frame(width: 22, height: 2)
                                .padding(.leading, 14)
                        }
                        .overlay {
                            PixelRect(cornerRadius: 20, style: .continuous)
                                .strokeBorder(NanoTheme.ink.opacity(0.07), lineWidth: 1)
                        }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Recap entry

private extension MonthRecap {
    var archiveTitle: String {
        if isInProgress { return String(localized: "\(label) · In progress") }
        if isPartial { return String(localized: "\(label) · Partial history") }
        return label
    }
}

/// The archive is newest first. Skip gaps in recorded history when moving by one recap.
private struct RecapMonthPicker: View {
    let months: [MonthRecap]
    let selected: MonthRecap
    let choose: (Date) -> Void

    var body: some View {
        let index = months.firstIndex { $0.id == selected.id } ?? 0
        HStack(spacing: 4) {
            if months.count > 1 {
                arrow(index + 1, previous: true)
                Menu {
                    let byYear = Dictionary(grouping: months) { Calendar.current.component(.year, from: $0.month) }
                    ForEach(byYear.keys.sorted(by: >), id: \.self) { year in
                        Section(String(year)) {
                            ForEach(byYear[year] ?? []) { month in
                                Button { choose(month.month) } label: {
                                    if month.id == selected.id { Label(month.archiveTitle, systemImage: "checkmark") }
                                    else { Text(month.archiveTitle) }
                                }
                                .accessibilityAddTraits(month.id == selected.id ? .isSelected : [])
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        title
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Choose month")
                .accessibilityValue(selected.archiveTitle)
                .accessibilityIdentifier("recap.month")
                arrow(index - 1, previous: false)
            } else {
                title.frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.black.opacity(0.48))
    }

    private var title: some View {
        Text(selected.label).font(HomeV3Font.jersey(28)).lineLimit(1).minimumScaleFactor(0.65)
    }

    private func arrow(_ index: Int, previous: Bool) -> some View {
        let available = months.indices.contains(index)
        return Button {
            if available { choose(months[index].month) }
        } label: {
            Image(systemName: previous ? "chevron.left" : "chevron.right")
                .font(.system(size: 15, weight: .bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.3)
        .accessibilityLabel(previous ? "Previous month" : "Next month")
        .accessibilityIdentifier(previous ? "recap.previous" : "recap.next")
    }
}

struct StatsRecapCard: View {
    let recap: MonthRecap
    let months: [MonthRecap]
    let choose: (Date) -> Void
    let onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Match the opening frame, including egg-only and activity-only months.
    private var cover: CreatureStage? {
        recap.team.first ?? recap.discoveries.first(where: { $0.kind == .eggAcquired })?.stage
    }

    private var detail: String {
        if recap.team.count > 1 { return String(localized: "\(recap.team.count) Nanobeasts") }
        if let stage = recap.team.first { return stage.name }
        if let egg = cover { return String(localized: "\(egg.name) collected") }
        let active = recap.days.filter { $0.steps > 0 }.count
        return active == 1 ? String(localized: "1 active day") : String(localized: "\(active) active days")
    }

    var body: some View {
        let habitat = cover.map { NanoHabitat.of($0) } ?? .wildflowerMeadow
        let content = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 4))
        VStack(spacing: 0) {
            RecapMonthPicker(months: months, selected: recap, choose: choose)
            content {
                VStack(alignment: .leading, spacing: 3) {
                    if recap.isPartial {
                        Text(recap.isInProgress ? "IN PROGRESS" : "PARTIAL HISTORY")
                            .font(HomeV3Font.tiny(15)).tracking(1)
                            .foregroundStyle(Color(hex: "FFDC76"))
                    }
                    if recap.totalSteps > 0 {
                        Text(recap.totalSteps == 1 ? "1 step" : "\(recap.totalSteps.formatted()) steps")
                            .font(HomeV3Font.jersey(30)).lineLimit(1).minimumScaleFactor(0.68)
                    }
                    Text(detail).font(.subheadline.weight(.medium))
                    Button(action: onOpen) {
                        Label("Play recap", systemImage: "play.fill")
                            .font(HomeV3Font.jersey(22))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(.white, in: PixelRect(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play \(recap.archiveTitle) recap")
                    .accessibilityIdentifier("recap.play")
                    .padding(.top, 10)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                if let cover {
                    CreatureArtworkView(stage: cover, maxPixel: 384)
                        .id(cover.id)
                        .frame(minWidth: 80, maxWidth: 128, minHeight: 96, maxHeight: 128)
                        .shadow(color: .black.opacity(0.6), radius: 1, y: 4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            // Portrait art extends well above this landscape crop. It must never
            // intercept taps meant for the month selector or the preceding report.
            UpdateArt.view(habitat.imageName)
                .resizable().interpolation(.none).scaledToFill()
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.84), .black.opacity(0.6), .black.opacity(0.06)],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .clipShape(PixelRect(cornerRadius: 22))
    }
}

struct StatsRecapTeaser: View {
    var body: some View {
        Label("Log steps or discover a Nanobeast to start your monthly story.", systemImage: "figure.walk")
            .font(HomeV3Font.jersey(21)).foregroundStyle(NanoTheme.text)
            .statsPanel()
    }
}
