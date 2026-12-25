import Foundation

/// Lightweight, zero-dependency XML summary reader for local `.pptx` and `.xlsx` files.
public enum OfficeXMLSummary {
    public static func parseXLSXWorkbookXML(_ data: Data) -> [String] {
        let delegate = SheetParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return [] }
        return delegate.sheetNames
    }

    public static func formatSheetNames(_ names: [String], maxDisplayed: Int = 8) -> String {
        guard !names.isEmpty else { return "" }
        let limit = max(1, maxDisplayed)
        if names.count <= limit {
            return names.joined(separator: ", ")
        }
        let head = names.prefix(limit).joined(separator: ", ")
        return "\(head), +\(names.count - limit) more"
    }

    public static func parsePPTXAppXML(_ data: Data) -> Int? {
        let delegate = SlidesCountDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() || delegate.didComplete,
              let raw = delegate.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              let count = Int(raw), count >= 0 else {
            return nil
        }
        return count
    }

    public static func parsePPTXSlideFirstTitle(_ data: Data) -> String? {
        let delegate = SlideTitleDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() || delegate.didComplete, let first = delegate.firstTitle else { return nil }
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > 80 ? String(trimmed.prefix(80)) : trimmed
    }

    public static func loadXLSXSheets(for url: URL, timeoutSeconds: TimeInterval = 1.5) -> [String]? {
        guard let data = unzipEntry("xl/workbook.xml", from: url, timeoutSeconds: timeoutSeconds) else {
            return nil
        }
        let sheets = parseXLSXWorkbookXML(data)
        return sheets.isEmpty ? nil : sheets
    }

    public static func loadPPTXSummary(
        for url: URL,
        timeoutSeconds: TimeInterval = 1.5
    ) -> (slideCount: Int?, firstTitle: String?) {
        let appData = unzipEntry("docProps/app.xml", from: url, timeoutSeconds: timeoutSeconds)
        let slideCount = appData.flatMap(parsePPTXAppXML)
        let slideData = unzipEntry("ppt/slides/slide1.xml", from: url, timeoutSeconds: timeoutSeconds)
        let firstTitle = slideData.flatMap(parsePPTXSlideFirstTitle)
        return (slideCount, firstTitle)
    }

    private final class PipeBuffer: @unchecked Sendable {
        var data = Data()
    }

    private static func unzipEntry(_ entry: String, from archive: URL, timeoutSeconds: TimeInterval) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", archive.path, entry]

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let outBuf = PipeBuffer()
        let group = DispatchGroup()
        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSem.signal() }

        do { try process.run() } catch { return nil }

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outBuf.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            _ = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        if exitSem.wait(timeout: .now() + timeoutSeconds) == .timedOut {
            process.terminate()
            return nil
        }
        _ = group.wait(timeout: .now() + 0.3)
        guard process.terminationStatus == 0, !outBuf.data.isEmpty else { return nil }
        return outBuf.data
    }

    private static func localName(_ elementName: String) -> String {
        elementName.split(separator: ":").last.map(String.init) ?? elementName
    }

    private final class SheetParserDelegate: NSObject, XMLParserDelegate {
        var sheetNames: [String] = []

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            guard OfficeXMLSummary.localName(elementName) == "sheet",
                  let name = attributeDict["name"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return }
            sheetNames.append(name)
        }
    }

    private final class SlidesCountDelegate: NSObject, XMLParserDelegate {
        private var insideSlides = false
        var didComplete = false
        var text: String?

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            if OfficeXMLSummary.localName(elementName) == "Slides" {
                insideSlides = true
                text = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if insideSlides { text?.append(string) }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if OfficeXMLSummary.localName(elementName) == "Slides" {
                insideSlides = false
                didComplete = true
                parser.abortParsing()
            }
        }
    }

    private final class SlideTitleDelegate: NSObject, XMLParserDelegate {
        private var insideParagraph = false
        private var insideTextRun = false
        private var currentParagraph = ""
        var didComplete = false
        var firstTitle: String?

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let local = OfficeXMLSummary.localName(elementName)
            if local == "p" {
                insideParagraph = true
                currentParagraph = ""
            } else if local == "t", insideParagraph {
                insideTextRun = true
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if insideTextRun {
                currentParagraph.append(string)
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let local = OfficeXMLSummary.localName(elementName)
            if local == "t" {
                insideTextRun = false
            } else if local == "p", insideParagraph {
                insideParagraph = false
                let trimmed = currentParagraph.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    firstTitle = trimmed
                    didComplete = true
                    parser.abortParsing()
                }
            }
        }
    }
}
