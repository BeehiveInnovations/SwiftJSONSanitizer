import XCTest
@testable import SwiftJSONSanitizer

final class BenchmarkTests: XCTestCase {

  func testBenchmarkOriginal() {
    print("\n=== ORIGINAL IMPLEMENTATION BENCHMARK ===")
    runBenchmarks()
  }

  func testBenchmarkOptimized() {
    print("\n=== OPTIMIZED IMPLEMENTATION BENCHMARK ===")
    runBenchmarks()
  }

  func testBenchmarkZeroCopy() {
    print("\n=== ZERO-COPY IMPLEMENTATION BENCHMARK ===")
    runBenchmarks()
  }

  private func runBenchmarks() {
    let sizes = [
      ("Small", BenchmarkComparison.generateJSON(depth: 3, breadth: 5)),
      ("Medium", BenchmarkComparison.generateJSON(depth: 4, breadth: 6)),
      ("Large", BenchmarkComparison.generateJSON(depth: 5, breadth: 8))
    ]

    for (label, json) in sizes {
      print("\n\(label) JSON (\(json.count) bytes):")
      BenchmarkComparison.benchmark(json, iterations: 100)
    }
  }
}