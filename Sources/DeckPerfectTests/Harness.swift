import Foundation

/// A tiny test harness: the environment only has the Command Line Tools, so
/// neither XCTest nor swift-testing is available. Run it with
/// `swift run deckperfect-tests`.
public final class TestRunner {
    public struct Failure {
        public var test: String
        public var message: String
        public var file: String
        public var line: Int
    }

    private var current = ""
    private var failures: [Failure] = []
    private var passed = 0

    public init() {}

    public func test(_ name: String, _ body: () throws -> Void) {
        current = name
        let before = failures.count
        do {
            try body()
        } catch {
            record("threw \(error)", file: #file, line: #line)
        }
        if failures.count == before {
            passed += 1
            print("  ✓ \(name)")
        }
    }

    public func record(_ message: String, file: String = #file, line: Int = #line) {
        failures.append(Failure(test: current, message: message,
                                file: (file as NSString).lastPathComponent, line: line))
        print("  ✗ \(current): \(message)")
    }

    public func expect(_ condition: Bool, _ message: @autoclosure () -> String,
                       file: String = #file, line: Int = #line) {
        if !condition { record(message(), file: file, line: line) }
    }

    public func equal<T: Equatable>(_ actual: T, _ expected: T, _ label: String = "",
                                    file: String = #file, line: Int = #line) {
        if actual != expected {
            record("\(label.isEmpty ? "" : label + ": ")expected \(expected), got \(actual)",
                   file: file, line: line)
        }
    }

    public func isTrue(_ condition: Bool, _ label: String = "",
                       file: String = #file, line: Int = #line) {
        if !condition { record(label.isEmpty ? "expected true" : label, file: file, line: line) }
    }

    public func isFalse(_ condition: Bool, _ label: String = "",
                        file: String = #file, line: Int = #line) {
        if condition { record(label.isEmpty ? "expected false" : label, file: file, line: line) }
    }

    public func fail(_ message: String, file: String = #file, line: Int = #line) {
        record(message, file: file, line: line)
    }

    public func close(_ actual: Double, _ expected: Double, _ tolerance: Double,
                      _ label: String = "", file: String = #file, line: Int = #line) {
        if abs(actual - expected) > tolerance {
            record("\(label.isEmpty ? "" : label + ": ")expected \(expected) ± \(tolerance), got \(actual)",
                   file: file, line: line)
        }
    }

    public func section(_ name: String) { print("\n\(name)") }

    public func summary() -> Int32 {
        print("\n\(passed) passed, \(failures.count) failed")
        for failure in failures {
            print("  \(failure.file):\(failure.line) — \(failure.test): \(failure.message)")
        }
        return failures.isEmpty ? 0 : 1
    }
}
