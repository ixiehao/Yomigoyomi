import CoreGraphics
import CoreText
import Foundation
import Vision

/// Reads the melody row of clear printed numbered notation (简谱).
enum NumberedScoreImport {
    enum Issue: String, Error {
        case layout = "scoreNumberedLayout"
        case rhythm = "scoreNumberedRhythm"
    }

    struct Header: Sendable {
        static let defaultValue = Header(tonic: 60, tempo: 120, beats: 4, denominator: 4)
        static let keyNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        let tonic: Int
        let tempo: Int
        let beats: Int
        let denominator: Int
    }

    struct Note {
        var pitch: Int?
        var ticks: Int
        var continuation = false
    }

    struct Result {
        let measures: [[Note]]
        let header: Header

        func xml() -> Data {
            let pitchNames = ["C", "C", "D", "D", "E", "F", "F", "G", "G", "A", "A", "B"]
            var measuresXML = ""
            let notes = measures.flatMap { $0 }
            var noteIndex = 0
            for (index, measure) in measures.enumerated() {
                measuresXML += "<measure number=\"\(index + 1)\">"
                if index == 0 {
                    measuresXML += "<attributes><divisions>8</divisions><time><beats>\(header.beats)</beats><beat-type>\(header.denominator)</beat-type></time></attributes>"
                    measuresXML += "<direction><sound tempo=\"\(header.tempo)\"/></direction>"
                }
                for note in measure {
                    let pitch: String
                    if let key = note.pitch {
                        let semitone = key % 12
                        let alter = [1, 3, 6, 8, 10].contains(semitone) ? "<alter>1</alter>" : ""
                        pitch = "<pitch><step>\(pitchNames[semitone])</step>\(alter)<octave>\(key / 12 - 1)</octave></pitch>"
                    } else {
                        pitch = "<rest/>"
                    }
                    let stop = note.continuation ? "<tie type=\"stop\"/>" : ""
                    let start = noteIndex + 1 < notes.count && notes[noteIndex + 1].continuation ? "<tie type=\"start\"/>" : ""
                    measuresXML += "<note>\(pitch)<duration>\(note.ticks)</duration>\(stop)\(start)</note>"
                    noteIndex += 1
                }
                measuresXML += "</measure>"
            }
            return Data(("<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Melody</part-name></score-part></part-list>"
                         + "<part id=\"P1\">\(measuresXML)</part></score-partwise>").utf8)
        }
    }

    static func recognize(_ images: [URL], header: Header) throws -> Result {
        let ordered = images.sorted(by: ScoreImageImport.pageOrder)
        guard (1...ScoreImageImport.maximumPages).contains(ordered.count) else { throw Issue.layout }
        var measures: [[Note]] = []
        let templates = DigitTemplates()
        var lastPitch: Int?
        for url in ordered {
            try autoreleasepool {
                let image = try ScoreImageImport.bitmap(url)
                let plane = try Plane(image)
                let systems = try plane.systems()
                for bars in systems {
                    let staff = plane.staff(bars: bars)
                    for (left, right) in zip(bars, bars.dropFirst()) {
                        try measures.append(staff.measure(from: left.x, to: right.x, header: header,
                                                          templates: templates, lastPitch: &lastPitch))
                    }
                }
            }
        }
        guard !measures.isEmpty else { throw Issue.layout }
        return Result(measures: measures, header: header)
    }

    private struct Signature {
        var key: Int?
        var tempo: Int?
        var beats = 4
        var denominator = 4
        var header: Header {
            Header(tonic: key ?? Header.defaultValue.tonic, tempo: tempo ?? Header.defaultValue.tempo,
                   beats: beats, denominator: denominator)
        }
    }

    static func suggestedHeader(_ url: URL) -> Header {
        guard let image = try? ScoreImageImport.bitmap(url), let plane = try? Plane(image),
              let first = try? plane.systems().first?[1] else { return .defaultValue }
        let height = Int(Double(first.minY) * Double(image.height) / Double(plane.height))
        guard height > 0, let crop = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: height)) else {
            return .defaultValue
        }
        var signature = Signature()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: crop).perform([request])
        let candidates = (request.results ?? []).compactMap { item in
            item.topCandidates(1).first?.string.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: " ", with: "")
        }
        let names = ["C": 60, "D": 62, "E": 64, "F": 65, "G": 67, "A": 69, "B": 71]
        for line in candidates {
            if let key = line.firstMatch(of: /1[=＝][(（]?([A-Ga-g])([#♯b♭])?/) {
                let accidental = key.output.2.map(String.init) ?? ""
                let shift = ["#": 1, "♯": 1, "b": -1, "♭": -1][accidental] ?? 0
                signature.key = names[key.output.1.uppercased()].map { 60 + ($0 + shift - 48) % 12 }
            }
            if let speed = line.firstMatch(of: /[=＝]([1-3][0-9]{2}|[3-9][0-9])\b/), let value = Int(speed.output.1) {
                signature.tempo = value
            }
            if let meter = line.firstMatch(of: /([2-9]|1[0-2])[\/／]([248])\b/),
               let beats = Int(meter.output.1), let denominator = Int(meter.output.2) {
                signature.beats = beats
                signature.denominator = denominator
            }
        }
        return signature.header
    }
}

private extension NumberedScoreImport {
    struct Glyph {
        var minX: Int
        var maxX: Int
        var minY: Int
        var maxY: Int
        var area: Int
        var ink: Int
        var width: Int { maxX - minX + 1 }
        var height: Int { maxY - minY + 1 }
        var x: Int { (minX + maxX) / 2 }
        var y: Int { (minY + maxY) / 2 }
        var gray: Int { ink / max(area, 1) }
    }

    struct Plane {
        let width: Int
        let height: Int
        let bytes: [UInt8]
        let glyphs: [Glyph]
        private static let threshold: UInt8 = 172

        init(_ image: CGImage, maximumWidth: Int = 2600) throws {
            width = min(image.width, maximumWidth)
            height = max(1, image.height * width / max(1, image.width))
            guard width * height <= 24_000_000 else { throw Issue.layout }
            let w = width, h = height
            var pixels = [UInt8](repeating: 255, count: w * h)
            let drawn = pixels.withUnsafeMutableBytes { storage -> Bool in
                guard let context = CGContext(data: storage.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                              bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { throw Issue.layout }
            bytes = pixels
            glyphs = Self.components(pixels, width: w, height: h)
        }

        private static func components(_ pixels: [UInt8], width: Int, height: Int) -> [Glyph] {
            var seen = [Bool](repeating: false, count: pixels.count)
            var found: [Glyph] = []
            var stack: [Int] = []
            for seed in pixels.indices where pixels[seed] < threshold && !seen[seed] {
                seen[seed] = true
                stack.append(seed)
                let row = seed / width, column = seed % width
                var glyph = Glyph(minX: column, maxX: column, minY: row, maxY: row, area: 0, ink: 0)
                while let offset = stack.popLast() {
                    let y = offset / width, x = offset % width
                    glyph.minX = min(glyph.minX, x); glyph.maxX = max(glyph.maxX, x)
                    glyph.minY = min(glyph.minY, y); glyph.maxY = max(glyph.maxY, y)
                    glyph.area += 1
                    glyph.ink += Int(pixels[offset])
                    for dy in -1...1 where (0..<height).contains(y + dy) {
                        for dx in -1...1 where (0..<width).contains(x + dx) {
                            let next = offset + dy * width + dx
                            if !seen[next] && pixels[next] < threshold {
                                seen[next] = true
                                stack.append(next)
                            }
                        }
                    }
                }
                if glyph.area >= 3 { found.append(glyph) }
            }
            return found
        }

        func systems() throws -> [[Glyph]] {
            let bars = glyphs.filter { glyph in
                glyph.x > width / 18 && glyph.x < width * 19 / 20 && glyph.height >= max(20, width / 50)
                    && glyph.height >= glyph.width * 7 && glyph.area > glyph.width * glyph.height * 3 / 4
            }.sorted { $0.y < $1.y }
            var rows: [[Glyph]] = []
            for bar in bars {
                if let first = rows.last?.first, abs(first.y - bar.y) <= max(4, first.height / 8) {
                    rows[rows.count - 1].append(bar)
                } else {
                    rows.append([bar])
                }
            }
            rows = rows.filter { $0.count >= 2 }.map { row in
                row.sorted { $0.x < $1.x }.reduce(into: [Glyph]()) { result, bar in
                    if result.last.map({ bar.x - $0.x > max(8, bar.height / 5) }) ?? true { result.append(bar) }
                }
            }.filter { $0.count >= 2 && $0.last!.x - $0.first!.x > width / 3 }
            guard !rows.isEmpty else { throw Issue.layout }
            let typical = rows[0][0].height
            let braces = glyphs.filter { $0.x < width / 7 && $0.height > typical * 2 && $0.width < typical / 2 }
            var selected: [[Glyph]] = []
            for row in rows {
                let bar = row[0]
                let left = glyphs.filter {
                    $0.x >= width / 18 && $0.x <= width / 5 && $0.x < bar.x - typical &&
                        $0.minY <= bar.y && $0.maxY >= bar.y && $0.height >= typical * 2 / 3
                        && $0.width * 7 < $0.height && $0.area > $0.width * $0.height * 3 / 4
                }.max(by: { $0.x < $1.x })
                let breaks = left.map { [$0] + row } ?? row
                let brace = braces.first(where: {
                    $0.x < breaks[0].x && $0.maxX > breaks[0].x - typical && ($0.minY...$0.maxY).contains(bar.y)
                })
                if let brace, selected.contains(where: { (brace.minY...brace.maxY).contains($0[1].y) }) { continue }
                selected.append(breaks)
            }
            guard !selected.isEmpty else { throw Issue.layout }
            return selected
        }

        func staff(bars: [Glyph]) -> Staff {
            let bar = bars[1]
            let region = glyphs.filter { $0.x > bars[0].x && $0.x < bars.last!.x && abs($0.y - bar.y) <= bar.height }
            return Staff(plane: self, glyphs: region, center: bar.y, barHeight: bar.height)
        }

        func profile(_ glyph: Glyph) -> [Double] {
            (0..<24).flatMap { row in
                (0..<16).map { column in
                    var ink = 0.0
                    for oy in [0.25, 0.75] {
                        for ox in [0.25, 0.75] {
                            let x = glyph.minX + min(glyph.width - 1, Int((Double(column) + ox) * Double(glyph.width) / 16))
                            let y = glyph.minY + min(glyph.height - 1, Int((Double(row) + oy) * Double(glyph.height) / 24))
                            ink += bytes[y * width + x] < Self.threshold ? 0.25 : 0
                        }
                    }
                    return ink
                }
            }
        }
    }

    struct DigitTemplates {
        let patterns: [(Int, [Double], Double)]

        init() {
            patterns = ["HelveticaNeue-Bold", "Arial-BoldMT", "PingFangSC-Semibold", "Menlo-Bold"].flatMap { name in
                (0...7).compactMap { digit in
                    let font = CTFontCreateWithName(name as CFString, 55, nil)
                    let attrs = [kCTFontAttributeName: font] as CFDictionary
                    let text = CFAttributedStringCreate(nil, String(digit) as CFString, attrs)
                    let line = CTLineCreateWithAttributedString(text!)
                    guard let context = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 100,
                                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
                    context.setFillColor(gray: 1, alpha: 1)
                    context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
                    context.setFillColor(gray: 0, alpha: 1)
                    context.textPosition = CGPoint(x: 12, y: 23)
                    CTLineDraw(line, context)
                    guard let image = context.makeImage(), let plane = try? Plane(image),
                          let digitGlyph = plane.glyphs.max(by: { $0.area < $1.area }) else { return nil }
                    return (digit, plane.profile(digitGlyph), Double(digitGlyph.width) / Double(digitGlyph.height))
                }
            }
        }

        func identify(_ glyph: Glyph, in plane: Plane) -> Int? {
            let ink = plane.profile(glyph)
            let ratio = Double(glyph.width) / Double(glyph.height)
            let candidates = patterns.map { (value, pattern, aspect) in
                (value, zip(pattern, ink).reduce(0.0) { $0 + abs($1.0 - $1.1) } / Double(ink.count)
                    + abs(ratio - aspect) * 0.16)
            }
            guard let closest = candidates.min(by: { $0.1 < $1.1 }), closest.1 < 0.31 else { return nil }
            return closest.0
        }
    }

    struct Staff {
        let plane: Plane
        let glyphs: [Glyph]
        let center: Int
        let barHeight: Int

        func measure(from left: Int, to right: Int, header: Header, templates: DigitTemplates,
                     lastPitch: inout Int?) throws -> [Note] {
            let elements = glyphs.filter { $0.x > left && $0.x < right }
            let digits = elements.filter(isDigit)
            let base = digits.filter { abs($0.y - center) <= barHeight / 4 }
            guard let height = base.sorted(by: { $0.height < $1.height }).dropFirst(base.count / 2).first?.height else {
                throw Issue.layout
            }
            let rowY = base.map(\.y).sorted()[base.count / 2]
            let marks = elements.filter { $0.width >= height / 2 && $0.height <= max(2, height / 5) }
            let dots = elements.filter { $0.width >= 3 && $0.height >= 3 && $0.width <= height / 3 && $0.height <= height / 3 }
            let dashes = marks.filter { abs($0.y - rowY) <= height / 4 && $0.width <= height }
            var notes: [Note] = []
            for mark in (base + dashes).sorted(by: { $0.x < $1.x }) {
                if mark.height < height / 3 {
                    guard !notes.isEmpty else { throw Issue.rhythm }
                    notes[notes.count - 1].ticks += 8
                    continue
                }
                let underlines = marks.filter {
                    $0.minX - 2 <= mark.x && $0.maxX + 2 >= mark.x
                        && ((mark.maxY + 2)...(mark.maxY + max(3, height * 3 / 5))).contains($0.y)
                }.count
                let dotted = dots.contains {
                    $0.x > mark.maxX && $0.x <= mark.maxX + height * 4 / 5 && abs($0.y - mark.y) <= height / 3
                }
                var ticks = 8 >> min(underlines, 2)
                if dotted { ticks += ticks / 2 }
                let stacked = digits.filter {
                    abs($0.x - mark.x) <= height / 4 && (height...height * 2).contains(mark.y - $0.y)
                }
                guard let baseValue = templates.identify(mark, in: plane) else { throw Issue.layout }
                let selected = stacked.min(by: { $0.y < $1.y })
                let pitched = selected ?? mark
                let value = selected.flatMap { templates.identify($0, in: plane) } ?? baseValue
                guard value != 0 else {
                    notes.append(Note(pitch: nil, ticks: ticks))
                    lastPitch = nil
                    continue
                }
                let octave = octaveDots(dots, above: true, note: pitched, height: height)
                    - octaveDots(dots, above: false, note: pitched, height: height)
                let pitch = header.tonic + [0, 2, 4, 5, 7, 9, 11][value - 1] + 12 * octave
                guard (0...127).contains(pitch) else { throw Issue.layout }
                notes.append(Note(pitch: pitch, ticks: ticks, continuation: pitched.gray > 68 && lastPitch == pitch))
                lastPitch = pitch
            }
            let expected = header.beats * 32 / header.denominator
            guard notes.reduce(0, { $0 + $1.ticks }) == expected else { throw Issue.rhythm }
            return notes
        }

        private func isDigit(_ glyph: Glyph) -> Bool {
            glyph.height >= max(8, barHeight / 5) && glyph.height <= barHeight * 3 / 5
                && (glyph.height / 5...glyph.height).contains(glyph.width) && glyph.area > glyph.width * glyph.height / 6
        }

        private func octaveDots(_ dots: [Glyph], above: Bool, note: Glyph, height: Int) -> Int {
            let edge = above ? note.minY : note.maxY
            let offsets = dots.filter { abs($0.x - note.x) <= max(2, note.width / 4) }.map { above ? edge - $0.y : $0.y - edge }
                .filter { $0 > 0 && $0 <= height * 4 / 3 }.sorted()
            var count = 0
            var previous = 0
            for offset in offsets.prefix(3) {
                let maximumGap = count == 0 && !above ? height * 9 / 10 : height * 3 / 5
                guard offset - previous <= maximumGap else { break }
                previous = offset
                count += 1
            }
            return count
        }
    }
}
