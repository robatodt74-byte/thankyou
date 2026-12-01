import CoreGraphics
import CoreText
import Darwin
import Foundation

let messages = [
    "Thank you", "ありがとう", "Merci", "谢谢", "Gracias", "고마워요",
    "Danke", "شكراً", "Grazie", "धन्यवाद", "Obrigado", "Asante",
]

struct Size: Equatable {
    let columns: Int
    let rows: Int

    static func terminal() -> Size {
        var dimensions = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &dimensions) == 0,
           dimensions.ws_col > 0, dimensions.ws_row > 0 {
            return Size(columns: min(Int(dimensions.ws_col), 300),
                        rows: min(Int(dimensions.ws_row), 100))
        }
        return Size(columns: 80, rows: 24)
    }
}

struct Lettering {
    let width: Int
    let height: Int
    let coverage: [Float]

    init(text: String, columns: Int, rows: Int) {
        // Terminal cells are roughly twice as tall as they are wide.
        let samplesX = 5
        let samplesY = 10
        width = columns
        height = rows
        let pixelWidth = width * samplesX
        let pixelHeight = height * samplesY
        let font = CTFontCreateWithName("AvenirNextCondensed-Heavy" as CFString, 100, nil)
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTKernAttributeName as String): 2.8,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                    CGColor(gray: 1, alpha: 1),
            ]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard bounds.width > 0, bounds.height > 0,
              let bitmap = CGContext(
                data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
              ), let pixels = bitmap.data?.assumingMemoryBound(to: UInt8.self) else {
            coverage = Array(repeating: 0, count: width * height)
            return
        }
        bitmap.setFillColor(gray: 0, alpha: 1)
        bitmap.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        let scale = min(CGFloat(pixelWidth - samplesX) / bounds.width,
                        CGFloat(pixelHeight - samplesY) / bounds.height)
        bitmap.translateBy(x: CGFloat(pixelWidth) / 2, y: CGFloat(pixelHeight) / 2)
        bitmap.scaleBy(x: scale, y: scale)
        bitmap.textMatrix = .identity
        bitmap.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(line, bitmap)

        let stride = bitmap.bytesPerRow
        var cells = [Float]()
        cells.reserveCapacity(width * height)
        for row in 0..<height {
            for column in 0..<width {
                var lit = 0
                for dy in 0..<samplesY {
                    let offset = (row * samplesY + dy) * stride + column * samplesX
                    for dx in 0..<samplesX { lit += Int(pixels[offset + dx]) }
                }
                cells.append(Float(lit) / Float(samplesX * samplesY * 255))
            }
        }
        coverage = cells
    }
}

private let ramp = Array(" .:-=+*#%@".utf8)
private let dither: [Float] = [
     0,  8,  2, 10,
    12,  4, 14,  6,
     3, 11,  1,  9,
    15,  7, 13,  5,
]
private let interval = 4.4

private func smooth(_ value: Double) -> Double {
    let x = min(1, max(0, value))
    return x * x * (3 - 2 * x)
}

struct Scene {
    let size: Size
    let lettering: Lettering
    let dust: [Float]
    let textColumn: Int
    let textRow: Int

    init(text: String, size: Size) {
        self.size = size
        let width = max(4, Int(Double(size.columns - 1) * 0.84))
        let height = max(3, Int(Double(size.rows) * 0.54))
        lettering = Lettering(text: text, columns: width, rows: height)
        textColumn = (size.columns - 1 - width) / 2
        textRow = (size.rows - height) / 2

        var dust = [Float]()
        for row in 0..<size.rows {
            for column in 0..<(size.columns - 1) {
                let x = (Double(column) - Double(size.columns - 2) / 2) / (Double(size.columns) * 0.47)
                let y = (Double(row) - Double(size.rows - 1) / 2) / (Double(size.rows) * 0.43)
                let tilt = y + x * 0.24
                let radius = hypot(x, tilt)
                let arc = exp(-pow((radius - 0.97) * 18, 2))
                let angle = atan2(tilt, x)
                let illumination = 0.44 + 0.56 * pow(cos(angle + 0.28), 4)
                let grain = Double((column * 137 + row * 73 + column * row * 17) & 255) / 255
                dust.append(grain > 0.69 ? Float(arc * illumination * 0.31) : 0)
            }
        }
        self.dust = dust
    }

    func frame(age: Double, color: Bool = true) -> Data {
        let width = size.columns - 1
        let drift = Int((cos(age * 0.8) * Double(min(2, size.rows / 12))).rounded())
        var frame = Data()
        if color {
            frame.append(contentsOf: "\u{1B}[H\u{1B}[0;40;38;5;250m".utf8)
        }
        for row in 0..<size.rows {
            let y = row - textRow - drift
            for column in 0..<width {
                let x = column - textColumn
                let sweep = Double(column) / Double(width) + Double(row) / Double(size.rows) * 0.18
                let reveal = smooth((age - sweep * 0.70) / 0.68)
                let dissolve = smooth((interval - age - (1 - sweep) * 0.52) / 0.57)
                let opacity = Float(reveal * dissolve)
                var brightness = dust[row * width + column] * (0.70 + opacity * 0.30)
                if y >= 0, y < lettering.height, x >= 0, x < lettering.width {
                    let coverage = lettering.coverage[y * lettering.width + x]
                    let shimmer = 0.88 + 0.10 * cos(Double(column) * 0.081 - Double(row) * 0.23 - age * 2)
                    brightness = max(brightness, pow(coverage, 0.70) * Float(shimmer) * opacity)
                }
                let threshold = (dither[((row & 3) * 4) + (column & 3)] - 7.5) / 19
                let index = Int(max(0, min(9, (brightness * 9 + threshold).rounded())))
                frame.append(ramp[index])
            }
            if row < size.rows - 1 { frame.append(10) }
        }
        return frame
    }
}

final class StopSignals {
    private let lock = NSLock()
    private var stopped = false
    private var sources: [DispatchSourceSignal] = []

    init() {
        for number in [SIGINT, SIGTERM, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number)
            source.setEventHandler { [weak self] in
                guard let self else { return }
                self.lock.lock()
                self.stopped = true
                self.lock.unlock()
            }
            sources.append(source)
            source.resume()
        }
    }

    var requested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    deinit {
        sources.forEach { $0.cancel() }
    }
}

func animate(once: Bool) -> Int32 {
    guard isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1,
          ProcessInfo.processInfo.environment["TERM"] != "dumb" else {
        fputs("thankyou needs an interactive terminal. Try thankyou --still for a printable frame.\n", stderr)
        return 1
    }
    var saved = termios()
    guard tcgetattr(STDIN_FILENO, &saved) == 0 else { return 1 }
    let stop = StopSignals()
    var immediate = saved
    immediate.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG)
    withUnsafeMutableBytes(of: &immediate.c_cc) { controls in
        controls[Int(VMIN)] = 0
        controls[Int(VTIME)] = 0
    }
    guard tcsetattr(STDIN_FILENO, TCSANOW, &immediate) == 0 else { return 1 }
    let screen = FileHandle.standardOutput
    screen.write(Data("\u{1B}[?1049h\u{1B}[?25l\u{1B}[40m\u{1B}[2J".utf8))
    defer {
        tcsetattr(STDIN_FILENO, TCSANOW, &saved)
        screen.write(Data("\u{1B}[0m\u{1B}[?25h\u{1B}[?1049l".utf8))
    }

    var index = 0
    var started = ProcessInfo.processInfo.systemUptime - 0.3
    var lastSize: Size?
    var scene: Scene?
    var keys = [UInt8](repeating: 0, count: 32)
    while !stop.requested {
        let now = ProcessInfo.processInfo.systemUptime
        let count = keys.withUnsafeMutableBytes { read(STDIN_FILENO, $0.baseAddress, $0.count) }
        let input = keys.prefix(max(0, count))
        if input.contains(where: { [3, 27, 81, 113].contains($0) }) { return 0 }
        if now - started >= interval || input.contains(32) {
            index += 1
            if once, index == messages.count { return 0 }
            index %= messages.count
            started = now
            scene = nil
        }
        let size = Size.terminal()
        if size != lastSize {
            screen.write(Data("\u{1B}[40m\u{1B}[2J".utf8))
            scene = nil
            lastSize = size
        }
        if size.columns >= 16, size.rows >= 7 {
            if scene == nil { scene = Scene(text: messages[index], size: size) }
            if let scene { screen.write(scene.frame(age: now - started)) }
        } else if size.columns > 1 {
            let label = messages[index]
            let cellWidth = label.unicodeScalars.allSatisfy { $0.isASCII } ? 1 : 2
            let line = "\u{1B}[H\u{1B}[2K" + String(label.prefix((size.columns - 1) / cellWidth))
            screen.write(Data(line.utf8))
        }
        usleep(42_000)
    }
    return 0
}

switch Array(CommandLine.arguments.dropFirst()) {
case []:
    exit(animate(once: false))
case ["--once"]:
    exit(animate(once: true))
case ["--still"]:
    let scene = Scene(text: messages[0], size: Size(columns: 80, rows: 24))
    FileHandle.standardOutput.write(scene.frame(age: 2, color: false) + Data([10]))
case ["--help"], ["-h"]:
    print("""
    Usage: thankyou [--once | --still]
      thankyou         Cycle through 12 languages in your terminal
      --once           Play one full cycle and quit
      --still          Print a single ASCII frame
      Space            Next language
      q, Esc, Ctrl-C   Quit
    """)
default:
    fputs("Usage: thankyou [--once | --still | --help]\n", stderr)
    exit(2)
}
