/// The university's own week numbers: from 1 when a semester's classes start, up
/// to 15, without counting breaks. The site doesn't say them, so they are worked
/// out from the events: a week counts if any course has its usual classes in it.
/// Breaks have none, and neither do the weeks of exams, which go without a number.
public struct SemesterWeeks: Sendable {
    private var numbers: [Day: Int] = [:]

    private static let fewest = 3
    private static let most = 15
    private static let semester = Pattern("^https://[^/]+/[^/]+/(\\d{4}/\\d+)/")

    public init(_ events: [CalendarEvent]) {
        var semesters: [String: Set<Day>] = [:]
        for (course, blocks) in Dictionary(grouping: events.filter(\.isSchedule), by: \.courseURL) {
            guard let semester = course.flatMap(Self.semester.find)?[1] else { continue }
            let all = Set(blocks.map(\.firstDay.monday))
            for ofKind in Dictionary(grouping: blocks, by: \.kind).values {
                // Usual classes are there most weeks; a control, a reclamo or an exam now and then.
                let weeks = Set(ofKind.map(\.firstDay.monday))
                if weeks.count >= Self.fewest && weeks.count * 2 > all.count { semesters[semester, default: []].formUnion(weeks) }
            }
        }
        for (_, weeks) in semesters.sorted(by: { $0.key < $1.key }) {
            for (i, monday) in weeks.sorted().prefix(Self.most).enumerated() { numbers[monday] = i + 1 }
        }
    }

    /// The number of the week with `day`; nil in breaks, exams and between semesters.
    public func number(of day: Day) -> Int? { numbers[day.monday] }
}
