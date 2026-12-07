import Foundation

/// Benchmark comparison runner for `SwiftJSONSanitizer`.
public struct BenchmarkComparison {

  public static func run() {
    print("=== SwiftJSONSanitizer Performance Benchmark ===\n")

    let workloads: [(label: String, json: String, iterations: Int)] = [
      ("Small", generateJSON(depth: 3, breadth: 5), 100),
      ("Medium", generateJSON(depth: 4, breadth: 6), 100),
      ("Large", generateJSON(depth: 5, breadth: 8), 100),
      ("Very Large", generateJSON(depth: 6, breadth: 8), 50)
    ]

    print("Test data sizes:")
    for workload in workloads {
      print("- \(workload.label): \(workload.json.count) bytes")
    }
    print("")

    // Warm up
    if let first = workloads.first {
      _ = SwiftJSONSanitizer.sanitize(first.json, options: .minify)
      _ = SwiftJSONSanitizer.sanitize(first.json, options: .prettyPrint)
    }

    // Run benchmarks
    print("Running benchmarks (100 iterations each)...")
    print("")

    for (index, workload) in workloads.enumerated() {
      let leadingNewline = index == 0 ? "" : "\n"
      print("\(leadingNewline)\(workload.label) JSON:")
      benchmark(workload.json, iterations: workload.iterations)
    }

    // Memory pressure test
    print("\n=== Memory Pressure Test ===")
    memoryPressureTest()
  }

  /// Measures and prints minify and pretty-print latency and throughput for `json`.
  /// - Parameters:
  ///   - json: The JSON payload to sanitize.
  ///   - iterations: Number of iterations to average (clamped to at least 1).
  static func benchmark(_ json: String, iterations: Int) {
    let minifyTime = measure(iterations: iterations) {
      _ = SwiftJSONSanitizer.sanitize(json, options: .minify)
    }
    let prettyTime = measure(iterations: iterations) {
      _ = SwiftJSONSanitizer.sanitize(json, options: .prettyPrint)
    }

    print("  Minify: \(String(format: "%.3f", minifyTime * 1000))ms per iteration")
    print("  Pretty: \(String(format: "%.3f", prettyTime * 1000))ms per iteration")
    print("  Throughput (minify): \(String(format: "%.1f", throughputMBPerSecond(bytes: json.count, seconds: minifyTime))) MB/s")
    print("  Throughput (pretty): \(String(format: "%.1f", throughputMBPerSecond(bytes: json.count, seconds: prettyTime))) MB/s")
  }

  /// Runs `block` for `iterations` (clamped to at least 1) and returns average seconds per iteration.
  private static func measure(iterations: Int, _ block: () -> Void) -> CFAbsoluteTime {
    let count = max(1, iterations)
    let start = CFAbsoluteTimeGetCurrent()
    for _ in 0..<count {
      block()
    }
    return (CFAbsoluteTimeGetCurrent() - start) / Double(count)
  }

  /// Computes throughput in megabytes per second from a byte count and elapsed duration.
  private static func throughputMBPerSecond(bytes: Int, seconds: CFAbsoluteTime) -> Double {
    return Double(bytes) / seconds / 1_000_000
  }

  private static func memoryPressureTest() {
    let hugeJSON = generateJSON(depth: 7, breadth: 5)
    print("Testing with \(hugeJSON.count) bytes...")

    let elapsed = measure(iterations: 1) {
      _ = SwiftJSONSanitizer.sanitize(hugeJSON, options: .prettyPrint)
    }

    print("  Time: \(String(format: "%.3f", elapsed * 1000))ms")
    print("  Throughput: \(String(format: "%.1f", throughputMBPerSecond(bytes: hugeJSON.count, seconds: elapsed))) MB/s")
  }

  /// Generates a synthetic malformed nested JSON payload for benchmarking.
  static func generateJSON(depth: Int, breadth: Int) -> String {
    func generateObject(_ currentDepth: Int) -> String {
      if currentDepth == 0 {
        return "{\"leaf\":\"value with some text content here that makes it realistic\"}"
      }

      var object = "{"
      for i in 0..<breadth {
        object += "\"key\(i)\":"
        if i % 4 == 0 {
          object += "[1,2,3,4,5"  // Missing closing bracket
        }
        else if i % 4 == 1 {
          object += generateObject(currentDepth - 1)
        }
        else if i % 4 == 2 {
          object += "\"string value with special chars: {}, [], and a comma,"  // Missing closing quote
        }
        else {
          object += "true"
        }
        if i < breadth - 1 {
          object += ","
        }
      }
      // Randomly omit closing brace
      if currentDepth % 2 == 0 {
        object += "}"
      }
      return object
    }

    return generateObject(depth)
  }
}
