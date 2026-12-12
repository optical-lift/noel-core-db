import Foundation
import AppKit
import CoreGraphics
import CoreText
import Darwin

struct WrittenUnit: Decodable {
    let sequence: Int
    let chapterTitle: String?
    let text: String
}

struct WrittenEdition: Decodable {
    let workId: String
    let expressionId: String
    let manifestationId: String
    let productionId: String
    let manuscriptRevisionId: String
    let sourceRevisionSha256: String
    let unitSnapshotSha256: String
    let title: String
    let units: [WrittenUnit]
}

func require(_ ok: Bool, _ message: String) throws {
    if !ok { throw NSError(domain: "WrittenPDF", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

func validUUID(_ value: String) -> Bool {
    let pattern = "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
    return value.range(of: pattern, options: .regularExpression) != nil
}

func render(_ edition: WrittenEdition) throws -> Data {
    try require([edition.workId, edition.expressionId, edition.manifestationId,
                 edition.productionId, edition.manuscriptRevisionId].allSatisfy(validUUID),
                 "canonical Work, Expression, Edition, production and revision identities are required")
    let digestPattern = "^[0-9a-f]{64}$"
    try require(edition.sourceRevisionSha256.range(of: digestPattern, options: .regularExpression) != nil &&
                edition.unitSnapshotSha256.range(of: digestPattern, options: .regularExpression) != nil,
                "source revision and ordered unit digests are required")
    try require(!edition.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                !edition.units.isEmpty, "title and manuscript units are required")
    for (offset, unit) in edition.units.enumerated() {
        try require(unit.sequence == offset + 1, "manuscript units must be contiguous and ordered")
        try require(!unit.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "empty manuscript unit")
    }

    var text = edition.title + "\n\n"
    for unit in edition.units {
        if let chapter = unit.chapterTitle, !chapter.isEmpty {
            text += chapter + "\n\n"
        }
        text += unit.text + "\n\n"
    }
    let font = CTFontCreateWithName("Georgia" as CFString, 11, nil)
    let titleFont = CTFontCreateWithName("Georgia-Bold" as CFString, 20, nil)
    let attributed = NSMutableAttributedString(string: text)
    attributed.addAttribute(NSAttributedString.Key(kCTFontAttributeName as String),
                            value: font, range: NSRange(location: 0, length: attributed.length))
    let titleRange = (text as NSString).range(of: edition.title)
    if titleRange.location != NSNotFound {
        attributed.addAttribute(NSAttributedString.Key(kCTFontAttributeName as String),
                                value: titleFont, range: titleRange)
    }

    let mutablePDF = NSMutableData()
    var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: mutablePDF as CFMutableData),
          let context = CGContext(consumer: consumer, mediaBox: &mediaBox, auxiliaryInfo: metadata) else {
        throw NSError(domain: "WrittenPDF", code: 2, userInfo: [NSLocalizedDescriptionKey: "PDF context unavailable"])
    }
    let subject = "Work \(edition.workId); Expression \(edition.expressionId); Edition \(edition.manifestationId); Revision \(edition.manuscriptRevisionId)"
    let metadata: CFDictionary = [
        kCGPDFContextTitle as String: edition.title,
        kCGPDFContextCreator as String: "Titus Radio native written export",
        kCGPDFContextSubject as String: subject
    ] as CFDictionary
    let framesetter = CTFramesetterCreateWithAttributedString(attributed)
    var offset = 0
    while offset < attributed.length {
        context.beginPDFPage(nil)
        let rect = CGRect(x: 54, y: 54, width: 504, height: 684)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0), path, nil)
        CTFrameDraw(frame, context)
        let visible = CTFrameGetVisibleStringRange(frame)
        try require(visible.length > 0, "PDF layout made no progress")
        offset += visible.length
        context.endPDFPage()
    }
    context.closePDF()
    let result = mutablePDF as Data
    try require(result.starts(with: Data("%PDF-".utf8)), "PDF output is malformed")
    return result
}

do {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    let decoder = JSONDecoder()
    let edition = try decoder.decode(WrittenEdition.self, from: input)
    let pdf = try render(edition)
    FileHandle.standardOutput.write(pdf)
} catch {
    FileHandle.standardError.write(Data("written PDF render failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
