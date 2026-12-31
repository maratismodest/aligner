import SwiftUI

/// Renders a `ComplianceReport` into a paginated A4 PDF.
enum ReportPDF {
    static let pageSize = CGSize(width: 595, height: 842)
    private static let rowsOnFirstPage = 16
    private static let rowsPerPage = 30

    /// Writes the PDF to a temporary file and returns its URL.
    @MainActor
    static func make(report: ComplianceReport, patientName: String) -> URL? {
        let date = report.generatedAt.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appending(path: "SmileTrack Report \(date).pdf")

        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let pdf = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { return nil }

        let pages = paginate(report.rows)
        for (index, rows) in pages.enumerated() {
            let page = ReportPage(
                report: report,
                patientName: patientName,
                rows: rows,
                pageNumber: index + 1,
                pageCount: pages.count
            )
            let renderer = ImageRenderer(content: page)
            renderer.proposedSize = ProposedViewSize(pageSize)
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return url
    }

    /// Splits table rows into pages; always returns at least one page for the summary.
    private static func paginate(_ rows: [ComplianceReport.Row]) -> [[ComplianceReport.Row]] {
        var pages = [Array(rows.prefix(rowsOnFirstPage))]
        var rest = rows.dropFirst(rowsOnFirstPage)
        while !rest.isEmpty {
            pages.append(Array(rest.prefix(rowsPerPage)))
            rest = rest.dropFirst(rowsPerPage)
        }
        return pages
    }
}

/// One A4 page: the header and summary on the first page, then the table.
private struct ReportPage: View {
    let report: ComplianceReport
    let patientName: String
    let rows: [ComplianceReport.Row]
    let pageNumber: Int
    let pageCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if pageNumber == 1 {
                header
                summary
            }
            if !rows.isEmpty {
                table
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(40)
        .frame(width: ReportPDF.pageSize.width, height: ReportPDF.pageSize.height, alignment: .topLeading)
        .background(.white)
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Aligner Wear Report")
                .font(.system(size: 24, weight: .bold))
            if !patientName.isEmpty {
                Text("Patient: \(patientName)")
                    .font(.system(size: 13, weight: .semibold))
            }
            Text("Period: \(report.periodStart, format: .dateTime.day().month().year()) – \(report.periodEnd, format: .dateTime.day().month().year())")
                .font(.system(size: 11))
                .foregroundStyle(.gray)
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            tile("Average wear per day", report.averageWear.hoursMinutesString)
            tile("Days on target", "\(report.daysOnTarget)/\(report.totalDays) · \(report.onTargetShare.formatted(.percent.precision(.fractionLength(0))))")
            tile("Prescribed wear", report.prescribedWear.hoursMinutesString)
            if let current = report.currentTray, let total = report.totalTrays {
                tile("Current tray", "\(current) of \(total)")
            }
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.gray)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.95), in: .rect(cornerRadius: 8))
    }

    private var table: some View {
        VStack(spacing: 0) {
            ReportRowLayout(
                group: Text(report.groupedByTray ? "Tray" : "Week"),
                dates: Text("Dates"),
                wear: Text("Avg wear"),
                onTarget: Text("Days on target"),
                maxOff: Text("Longest off-time")
            )
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.gray)
            .padding(.vertical, 6)

            ForEach(rows) { row in
                Divider()
                ReportRowLayout(
                    group: groupLabel(row),
                    dates: Text("\(row.firstDay, format: .dateTime.day().month()) – \(row.lastDay, format: .dateTime.day().month())"),
                    wear: Text(row.averageWear.hoursMinutesString),
                    onTarget: Text("\(row.daysOnTarget) / \(row.days)")
                        .foregroundStyle(row.daysOnTarget < row.days ? .red : .black),
                    maxOff: Text(row.maxOffTime.hoursMinutesString)
                        .foregroundStyle(row.maxOffTime > report.dailyOffLimit ? .red : .black)
                )
                .font(.system(size: 11))
                .padding(.vertical, 5)
            }
        }
    }

    private func groupLabel(_ row: ComplianceReport.Row) -> Text {
        if let total = report.totalTrays, row.number > total {
            return Text("After plan")
        }
        return Text("\(row.number)")
    }

    private var footer: some View {
        HStack(alignment: .bottom) {
            Text("Based on times logged in SmileTrack. Days without entries count as full wear. Generated \(report.generatedAt, format: .dateTime.day().month().year().hour().minute()).")
                .font(.system(size: 8))
                .foregroundStyle(.gray)
            Spacer()
            Text("\(pageNumber) / \(pageCount)")
                .font(.system(size: 9))
                .foregroundStyle(.gray)
        }
    }
}

/// Fixed column widths shared by the table header and rows.
private struct ReportRowLayout<Group: View, Dates: View, Wear: View, OnTarget: View, MaxOff: View>: View {
    let group: Group
    let dates: Dates
    let wear: Wear
    let onTarget: OnTarget
    let maxOff: MaxOff

    var body: some View {
        HStack(spacing: 8) {
            group.frame(width: 60, alignment: .leading)
            dates.frame(maxWidth: .infinity, alignment: .leading)
            wear.frame(width: 80, alignment: .trailing)
            onTarget.frame(width: 90, alignment: .trailing)
            maxOff.frame(width: 100, alignment: .trailing)
        }
    }
}
