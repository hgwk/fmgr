import Foundation
import Testing
@testable import FmgrCore

@Suite("OfficeXMLSummary")
struct OfficeXMLSummaryTests {
    @Test("parses XLSX workbook sheets, formats overflow cleanly, and rejects malformed XML")
    func parsesXLSXWorkbook() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheets>
            <sheet name="Summary" sheetId="1"/>
            <sheet name="Q1" sheetId="2"/>
            <sheet name="Q2" sheetId="3"/>
          </sheets>
        </workbook>
        """.data(using: .utf8)!
        #expect(OfficeXMLSummary.parseXLSXWorkbookXML(xml) == ["Summary", "Q1", "Q2"])

        let tenSheets = (1...10).map { "S\($0)" }
        #expect(OfficeXMLSummary.formatSheetNames(tenSheets) == "S1, S2, S3, S4, S5, S6, S7, S8, +2 more")
        #expect(OfficeXMLSummary.formatSheetNames(["Only"]) == "Only")
        #expect(OfficeXMLSummary.parseXLSXWorkbookXML(Data("<broken".utf8)).isEmpty)
    }

    @Test("parses PPTX slide count and first non-empty slide title with 80-char cap")
    func parsesPPTXMetadata() {
        let appXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">
          <Application>Demo</Application>
          <Slides>14</Slides>
        </Properties>
        """.data(using: .utf8)!
        #expect(OfficeXMLSummary.parsePPTXAppXML(appXML) == 14)
        #expect(OfficeXMLSummary.parsePPTXAppXML(Data("<Slides>abc</Slides>".utf8)) == nil)
        #expect(OfficeXMLSummary.parsePPTXAppXML(Data("<broken".utf8)) == nil)

        let slideXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
               xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
          <p:cSld><p:spTree><p:sp><p:txBody>
            <a:p><a:r><a:t>   </a:t></a:r></a:p>
            <a:p><a:r><a:t>Roadmap </a:t></a:r><a:r><a:t>2027</a:t></a:r></a:p>
            <a:p><a:r><a:t>Second paragraph</a:t></a:r></a:p>
          </p:txBody></p:sp></p:spTree></p:cSld>
        </p:sld>
        """.data(using: .utf8)!
        #expect(OfficeXMLSummary.parsePPTXSlideFirstTitle(slideXML) == "Roadmap 2027")

        let longTitle = String(repeating: "A", count: 120)
        let longXML = "<a:p><a:r><a:t>\(longTitle)</a:t></a:r></a:p>".data(using: .utf8)!
        #expect(OfficeXMLSummary.parsePPTXSlideFirstTitle(longXML)?.count == 80)
        #expect(OfficeXMLSummary.parsePPTXSlideFirstTitle(Data("<broken".utf8)) == nil)
    }

    @Test("loads real temp xlsx and pptx zip archives end-to-end")
    func loadsRealZipArchives() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("fmgr-office-xml-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let xlsxRoot = tempDir.appendingPathComponent("xlsx_src", isDirectory: true)
        try fm.createDirectory(at: xlsxRoot.appendingPathComponent("xl"), withIntermediateDirectories: true)
        try Data(#"<workbook><sheets><sheet name="Overview"/><sheet name="Data"/></sheets></workbook>"#.utf8)
            .write(to: xlsxRoot.appendingPathComponent("xl/workbook.xml"))
        let xlsxURL = tempDir.appendingPathComponent("demo.xlsx")
        try zip(directory: xlsxRoot, to: xlsxURL)
        #expect(OfficeXMLSummary.loadXLSXSheets(for: xlsxURL) == ["Overview", "Data"])

        let pptxRoot = tempDir.appendingPathComponent("pptx_src", isDirectory: true)
        try fm.createDirectory(at: pptxRoot.appendingPathComponent("docProps"), withIntermediateDirectories: true)
        try fm.createDirectory(at: pptxRoot.appendingPathComponent("ppt/slides"), withIntermediateDirectories: true)
        try Data("<Properties><Slides>7</Slides></Properties>".utf8)
            .write(to: pptxRoot.appendingPathComponent("docProps/app.xml"))
        try Data("<p:sld><a:p><a:r><a:t>Launch Deck</a:t></a:r></a:p></p:sld>".utf8)
            .write(to: pptxRoot.appendingPathComponent("ppt/slides/slide1.xml"))
        let pptxURL = tempDir.appendingPathComponent("deck.pptx")
        try zip(directory: pptxRoot, to: pptxURL)
        let summary = OfficeXMLSummary.loadPPTXSummary(for: pptxURL)
        #expect(summary.slideCount == 7)
        #expect(summary.firstTitle == "Launch Deck")
    }

    @Test("oversized archive entries are truncated at the byte cap")
    func capsOversizedEntry() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("fmgr-office-cap-\(UUID().uuidString)", isDirectory: true)
        let source = tempDir.appendingPathComponent("src", isDirectory: true)
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }
        try Data(repeating: 0x41, count: 3 * 1024 * 1024).write(to: source.appendingPathComponent("big.xml"))
        try Data("small".utf8).write(to: source.appendingPathComponent("small.xml"))
        let archive = tempDir.appendingPathComponent("bomb.pptx")
        try zip(directory: source, to: archive)

        let big = OfficeXMLSummary.unzipEntry("big.xml", from: archive, timeoutSeconds: 5)
        #expect(big?.count == OfficeXMLSummary.maxEntryBytes)
        let small = OfficeXMLSummary.unzipEntry("small.xml", from: archive, timeoutSeconds: 5)
        #expect(small == Data("small".utf8))
    }

    private func zip(directory: URL, to destination: URL) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = directory
        proc.arguments = ["-qr", destination.path, "."]
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)
    }
}
