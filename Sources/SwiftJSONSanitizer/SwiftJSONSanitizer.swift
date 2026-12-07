//
//  SwiftJSONSanitizer.swift
//  SwiftJSONSanitizer
//
//  Created by Fahad Gilani on 13/10/2024.

import Foundation

/// Sanitizes and formats malformed JSON (missing closing brackets / braces etc).
public struct SwiftJSONSanitizer {

  /// Configuration options for formatting JSON output.
  public struct Options: Sendable {
    /// Character string used for indentation when formatting JSON.
    let indentChar: String
    /// Character string used for line breaks when formatting JSON.
    let newLineChar: String
    /// Character string used for separating key-value pairs when formatting JSON.
    let valueSeparationChar: String

    /// Default pretty print options with standard JSON indentation.
    public static let prettyPrint = Options(indentChar: "  ", newLineChar: "\n", valueSeparationChar: " ")

    /// Default minify options to eliminate unnecessary whitespace.
    public static let minify = Options(indentChar: "", newLineChar: "", valueSeparationChar: "")

    /// Initializes a new `Options` instance with specified formatting characters.
    /// - Parameters:
    ///   - indentChar: String to use for indentation.
    ///   - newLineChar: String to use for new lines.
    ///   - valueSeparationChar: String to use for separating values.
    public init(indentChar: String, newLineChar: String, valueSeparationChar: String) {
      self.indentChar = indentChar
      self.newLineChar = newLineChar
      self.valueSeparationChar = valueSeparationChar
    }
  }

  /// Bitmask-based set of expected next JSON tokens during byte-level scanning.
  private struct ExpectedTokens: OptionSet {
    let rawValue: UInt16

    static let containerStart   = ExpectedTokens(rawValue: 1 << 0) // '{' or '['
    static let objectEnd        = ExpectedTokens(rawValue: 1 << 1) // '}'
    static let arrayEnd         = ExpectedTokens(rawValue: 1 << 2) // ']'
    static let keyStart         = ExpectedTokens(rawValue: 1 << 3) // '"' (key start)
    static let colon            = ExpectedTokens(rawValue: 1 << 4) // ':'
    static let valueStringStart = ExpectedTokens(rawValue: 1 << 5) // '"' (value start)
    static let valueNumber      = ExpectedTokens(rawValue: 1 << 6) // number
    static let valueBoolean     = ExpectedTokens(rawValue: 1 << 7) // true / false
    static let valueNull        = ExpectedTokens(rawValue: 1 << 8) // null
    static let comma            = ExpectedTokens(rawValue: 1 << 9) // ','

    static let allValueTypes: ExpectedTokens = ExpectedTokens(
      rawValue: valueStringStart.rawValue | valueNumber.rawValue | valueBoolean.rawValue | valueNull.rawValue
    )
    static let afterColon: ExpectedTokens = ExpectedTokens(
      rawValue: allValueTypes.rawValue | containerStart.rawValue
    )
    static let arrayElement: ExpectedTokens = ExpectedTokens(
      rawValue: allValueTypes.rawValue | containerStart.rawValue | arrayEnd.rawValue
    )
    static let afterValue: ExpectedTokens = ExpectedTokens(
      rawValue: comma.rawValue | objectEnd.rawValue | arrayEnd.rawValue
    )
    static let numberContinuation: ExpectedTokens = ExpectedTokens(
      rawValue: valueNumber.rawValue | afterValue.rawValue
    )
    static let objectStart: ExpectedTokens = ExpectedTokens(
      rawValue: keyStart.rawValue | objectEnd.rawValue
    )
  }

  /// Recognizable ASCII case-insensitive JSON keyword literals.
  private enum JSONLiteral {
    case trueLiteral
    case falseLiteral
    case nullLiteral

    /// Expected token class required to accept this literal as a JSON value.
    @inline(__always)
    var expectedToken: ExpectedTokens {
      switch self {
        case .trueLiteral, .falseLiteral:
          return .valueBoolean
        case .nullLiteral:
          return .valueNull
      }
    }

    /// Number of ASCII bytes consumed by this literal in the input stream.
    @inline(__always)
    var byteCount: Int {
      switch self {
        case .trueLiteral, .nullLiteral:
          return 4
        case .falseLiteral:
          return 5
      }
    }
  }

  /// Non-copyable raw byte buffer eliminating CoW uniqueness checks and ARC traffic
  /// during byte-level sanitization.
  private struct ByteBuffer: ~Copyable {
    private var storage: UnsafeMutablePointer<UInt8>
    private(set) var count: Int = 0
    private var capacity: Int

    init(initialCapacity: Int) {
      let cap = max(64, initialCapacity)
      self.storage = .allocate(capacity: cap)
      self.capacity = cap
    }

    deinit {
      storage.deallocate()
    }

    @inline(__always)
    private mutating func ensureCapacity(for additional: Int) {
      if additional > capacity &- count {
        grow(forAdditional: additional)
      }
    }

    @inline(never)
    private mutating func grow(forAdditional additional: Int) {
      let (minimumCapacity, overflow) = count.addingReportingOverflow(additional)
      let targetCapacity = overflow ? Int.max : minimumCapacity
      var newCapacity = capacity
      while newCapacity < targetCapacity {
        let doubled = newCapacity &* 2
        if doubled <= newCapacity {
          newCapacity = targetCapacity
          break
        }
        newCapacity = doubled
      }

      let newStorage = UnsafeMutablePointer<UInt8>.allocate(capacity: newCapacity)
      if count > 0 {
        newStorage.initialize(from: storage, count: count)
      }
      storage.deallocate()
      storage = newStorage
      capacity = newCapacity
    }

    @inline(__always)
    mutating func append(_ byte: UInt8) {
      if count == capacity {
        grow(forAdditional: 1)
      }
      storage[count] = byte
      count &+= 1
    }

    @inline(__always)
    mutating func append(_ bytes: UnsafePointer<UInt8>, count addCount: Int) {
      guard addCount > 0 else {
        return
      }
      ensureCapacity(for: addCount)
      let dest = storage.advanced(by: count)
      if addCount <= 16 {
        // Inline small copies with overlapping power-of-two loads/stores to avoid PLT memcpy calls.
        let rawDest = UnsafeMutableRawPointer(dest)
        let rawSrc = UnsafeRawPointer(bytes)
        if addCount >= 8 {
          rawDest.copyMemory(from: rawSrc, byteCount: 8)
          let tail = addCount &- 8
          rawDest.advanced(by: tail).copyMemory(from: rawSrc.advanced(by: tail), byteCount: 8)
        }
        else if addCount >= 4 {
          rawDest.copyMemory(from: rawSrc, byteCount: 4)
          let tail = addCount &- 4
          rawDest.advanced(by: tail).copyMemory(from: rawSrc.advanced(by: tail), byteCount: 4)
        }
        else if addCount >= 2 {
          rawDest.copyMemory(from: rawSrc, byteCount: 2)
          dest[addCount &- 1] = bytes[addCount &- 1]
        }
        else {
          dest[0] = bytes[0]
        }
      }
      else {
        dest.initialize(from: bytes, count: addCount)
      }
      count &+= addCount
    }

    @inline(__always)
    mutating func appendRepeated(_ byte: UInt8, count repeatCount: Int) {
      guard repeatCount > 0 else {
        return
      }
      ensureCapacity(for: repeatCount)
      storage.advanced(by: count).initialize(repeating: byte, count: repeatCount)
      count &+= repeatCount
    }

    @inline(__always)
    mutating func append(_ literal: JSONLiteral) {
      switch literal {
        case .nullLiteral:
          ensureCapacity(for: 4)
          storage[count] = 0x6E      // 'n'
          storage[count &+ 1] = 0x75 // 'u'
          storage[count &+ 2] = 0x6C // 'l'
          storage[count &+ 3] = 0x6C // 'l'
          count &+= 4

        case .trueLiteral:
          ensureCapacity(for: 4)
          storage[count] = 0x74      // 't'
          storage[count &+ 1] = 0x72 // 'r'
          storage[count &+ 2] = 0x75 // 'u'
          storage[count &+ 3] = 0x65 // 'e'
          count &+= 4

        case .falseLiteral:
          ensureCapacity(for: 5)
          storage[count] = 0x66      // 'f'
          storage[count &+ 1] = 0x61 // 'a'
          storage[count &+ 2] = 0x6C // 'l'
          storage[count &+ 3] = 0x73 // 's'
          storage[count &+ 4] = 0x65 // 'e'
          count &+= 5
      }
    }

    /// Removes a trailing comma and any trailing whitespace surrounding it in-place.
    @inline(__always)
    mutating func removeTrailingComma() {
      var index = count &- 1
      while index >= 0 {
        let byte = storage[index]
        if !SwiftJSONSanitizer.isWhitespace(byte) {
          if byte == 0x2C { // ','
            var newCount = index
            while newCount > 0, SwiftJSONSanitizer.isWhitespace(storage[newCount &- 1]) {
              newCount &-= 1
            }
            count = newCount
          }
          return
        }
        index &-= 1
      }
    }

    /// Decodes the accumulated UTF-8 bytes into a `String`.
    func makeString() -> String {
      return String(decoding: UnsafeBufferPointer(start: storage, count: count), as: UTF8.self)
    }

    /// Transfers or copies the accumulated UTF-8 bytes into a `Data` instance.
    ///
    /// Transfers ownership zero-copy when unused slack is small; copies to a tight buffer
    /// when excess capacity is large so callers do not retain oversized allocations.
    consuming func makeData() -> Data {
      let ptr = storage
      let finalCount = count
      let finalCapacity = capacity
      discard self

      if finalCount == 0 {
        ptr.deallocate()
        return Data()
      }
      let slack = finalCapacity &- finalCount
      if slack > 4096 && finalCapacity > finalCount &* 2 {
        let copied = Data(bytes: ptr, count: finalCount)
        ptr.deallocate()
        return copied
      }
      return Data(bytesNoCopy: ptr, count: finalCount, deallocator: .custom { rawPtr, _ in
        rawPtr.deallocate()
      })
    }
  }

  /// Compact 1-bit-per-level stack of open JSON containers (`true` = `{`, `false` = `[`).
  ///
  /// Stores up to 64 nesting levels inline in a single `UInt64` with zero heap allocations
  /// and spills seamlessly into an overflow array for deeper nesting.
  private struct ContainerStack {
    private var inlineBits: UInt64 = 0
    private var overflowWords: [UInt64] = []
    private(set) var count: Int = 0

    @inline(__always)
    var isEmpty: Bool {
      return count == 0
    }

    @inline(__always)
    var lastIsObject: Bool {
      guard count > 0 else {
        return false
      }
      return bit(at: count &- 1)
    }

    @inline(__always)
    private func bit(at index: Int) -> Bool {
      if index < 64 {
        return ((inlineBits &>> index) & 1) != 0
      }
      let overflowIndex = index &- 64
      let wordIndex = overflowIndex &>> 6
      let bitIndex = overflowIndex & 63
      return ((overflowWords[wordIndex] &>> bitIndex) & 1) != 0
    }

    @inline(__always)
    mutating func push(isObject: Bool) {
      let index = count
      if index < 64 {
        let mask = UInt64(1) &<< index
        if isObject {
          inlineBits |= mask
        }
        else {
          inlineBits &= ~mask
        }
      }
      else {
        pushOverflow(index: index &- 64, isObject: isObject)
      }
      count = index &+ 1
    }

    @inline(never)
    private mutating func pushOverflow(index overflowIndex: Int, isObject: Bool) {
      let wordIndex = overflowIndex &>> 6
      let bitIndex = overflowIndex & 63
      if wordIndex >= overflowWords.count {
        overflowWords.append(0)
      }
      let mask = UInt64(1) &<< bitIndex
      if isObject {
        overflowWords[wordIndex] |= mask
      }
      else {
        overflowWords[wordIndex] &= ~mask
      }
    }

    @inline(__always)
    mutating func popIsObject() -> Bool {
      guard count > 0 else {
        assertionFailure("ContainerStack.popIsObject called on empty stack")
        return false
      }
      let index = count &- 1
      count = index
      return bit(at: index)
    }
  }

  /// Immutable flat buffer holding `"\n"` followed by 128 ASCII spaces for `.prettyPrint`
  /// indentation levels `0...64` without per-level array allocations or ARC traffic.
  private static let prettyIndentPrefix: ContiguousArray<UInt8> = {
    var bytes = ContiguousArray<UInt8>()
    bytes.reserveCapacity(1 + 64 * 2)
    bytes.append(0x0A) // '\n'
    for _ in 0..<(64 * 2) {
      bytes.append(0x20) // ' '
    }
    return bytes
  }()

  /// Compile-time-specializable formatting interface so `.minify`, `.prettyPrint`, and custom
  /// `Options` share a single sanitizer implementation without runtime enum switching or ARC.
  private protocol JSONFormatter {
    func appendValueSeparator(to buffer: inout ByteBuffer)
    func appendIndentation(level: Int, to buffer: inout ByteBuffer)
  }

  /// Zero-cost formatter for `.minify` (empty indent, newline, and value separator).
  private struct MinifyFormatter: JSONFormatter {
    @inline(__always)
    func appendValueSeparator(to buffer: inout ByteBuffer) {}

    @inline(__always)
    func appendIndentation(level: Int, to buffer: inout ByteBuffer) {}
  }

  /// Zero-allocation formatter for `.prettyPrint` (`"  "`, `"\n"`, `" "`).
  private struct PrettyPrintFormatter: JSONFormatter {
    let prefixBase: UnsafePointer<UInt8>

    @inline(__always)
    func appendValueSeparator(to buffer: inout ByteBuffer) {
      buffer.append(0x20) // ' '
    }

    @inline(__always)
    func appendIndentation(level: Int, to buffer: inout ByteBuffer) {
      if level <= 64 {
        buffer.append(prefixBase, count: 1 &+ (level &<< 1))
      }
      else {
        buffer.append(0x0A) // '\n'
        buffer.appendRepeated(0x20, count: level &<< 1)
      }
    }
  }

  /// Zero-ARC formatter for custom `Options`, borrowing UTF-8 bytes directly from `Options`.
  private struct CustomFormatter: JSONFormatter {
    let newLine: UnsafeBufferPointer<UInt8>
    let indent: UnsafeBufferPointer<UInt8>
    let valueSep: UnsafeBufferPointer<UInt8>
    let uniformIndentByte: UInt8
    let isUniformIndent: Bool

    init(
      newLine: UnsafeBufferPointer<UInt8>,
      indent: UnsafeBufferPointer<UInt8>,
      valueSep: UnsafeBufferPointer<UInt8>
    ) {
      self.newLine = newLine
      self.indent = indent
      self.valueSep = valueSep

      if let first = indent.first {
        var allSame = true
        for index in 1..<indent.count {
          if indent[index] != first {
            allSame = false
            break
          }
        }
        self.uniformIndentByte = first
        self.isUniformIndent = allSame
      }
      else {
        self.uniformIndentByte = 0
        self.isUniformIndent = true
      }
    }

    @inline(__always)
    func appendValueSeparator(to buffer: inout ByteBuffer) {
      if let base = valueSep.baseAddress, valueSep.count > 0 {
        buffer.append(base, count: valueSep.count)
      }
    }

    @inline(__always)
    func appendIndentation(level: Int, to buffer: inout ByteBuffer) {
      if let base = newLine.baseAddress, newLine.count > 0 {
        buffer.append(base, count: newLine.count)
      }
      if level > 0, indent.count > 0 {
        if isUniformIndent {
          buffer.appendRepeated(uniformIndentByte, count: level * indent.count)
        }
        else if let base = indent.baseAddress {
          for _ in 0..<level {
            buffer.append(base, count: indent.count)
          }
        }
      }
    }
  }

  /// Sanitizes and formats the input JSON string using optimized byte-level processing.
  /// - Parameters:
  ///   - json: The input JSON string, potentially malformed.
  ///   - options: Formatting options (default is `.prettyPrint`).
  /// - Returns: A sanitized and formatted JSON string.
  public static func sanitize(_ json: String, options: Options = .prettyPrint) -> String {
    return withBorrowedUTF8(json) { buffer in
      sanitizeToBuffer(buffer, options: options).makeString()
    }
  }

  /// Sanitizes and formats the input UTF-8 JSON data into a string.
  /// - Parameters:
  ///   - data: The input JSON data, potentially malformed.
  ///   - options: Formatting options (default is `.prettyPrint`).
  /// - Returns: A sanitized and formatted JSON string, or `nil` if `data` is not valid UTF-8.
  public static func sanitize(_ data: Data, options: Options = .prettyPrint) -> String? {
    return withSanitizedUTF8(data, options: options) { buffer in
      buffer.makeString()
    }
  }

  /// Sanitizes and formats the input UTF-8 JSON data into UTF-8 data.
  /// - Parameters:
  ///   - data: The input JSON data, potentially malformed.
  ///   - options: Formatting options (default is `.prettyPrint`).
  /// - Returns: Sanitized and formatted JSON data, or `nil` if `data` is not valid UTF-8.
  public static func sanitizeData(_ data: Data, options: Options = .prettyPrint) -> Data? {
    return withSanitizedUTF8(data, options: options) { buffer in
      buffer.makeData()
    }
  }

  /// Validates `data` as strict UTF-8, sanitizes its bytes into a `ByteBuffer`, and hands
  /// ownership of that buffer to `body`. Returns `nil` when `data` is not valid UTF-8.
  @inline(__always)
  private static func withSanitizedUTF8<R>(
    _ data: Data,
    options: Options,
    _ body: (consuming ByteBuffer) -> R
  ) -> R? {
    return data.withUnsafeBytes { rawBuffer in
      let bytes = rawBuffer.bindMemory(to: UInt8.self)
      guard isValidUTF8(bytes) else {
        return nil
      }
      // Match Foundation's String(data:encoding:.utf8), which strips one leading UTF-8 BOM.
      let decodedBytes: UnsafeBufferPointer<UInt8>
      if let base = bytes.baseAddress, hasUTF8BOM(base: base, count: bytes.count) {
        decodedBytes = UnsafeBufferPointer(start: base.advanced(by: 3), count: bytes.count &- 3)
      }
      else {
        decodedBytes = bytes
      }
      return body(sanitizeToBuffer(decodedBytes, options: options))
    }
  }

  private static func withBorrowedUTF8<R>(_ string: String, _ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
    if let result = string.utf8.withContiguousStorageIfAvailable(body) {
      return result
    }
    var copy = string
    return copy.withUTF8(body)
  }

  /// Dispatches to the specialized concrete `JSONFormatter` matching `options` and returns
  /// the populated `ByteBuffer` by value.
  private static func sanitizeToBuffer(
    _ bytes: UnsafeBufferPointer<UInt8>,
    options: Options
  ) -> ByteBuffer {
    let isMinify = options.indentChar.isEmpty && options.newLineChar.isEmpty && options.valueSeparationChar.isEmpty
    let isPretty = !isMinify && options.indentChar == "  " && options.newLineChar == "\n" && options.valueSeparationChar == " "
    let hasIndentation = !options.indentChar.isEmpty || !options.newLineChar.isEmpty
    let initialCapacity = hasIndentation ? (bytes.count &* 2 &+ 64) : (bytes.count &+ 16)
    var outputBuffer = ByteBuffer(initialCapacity: initialCapacity)

    if isMinify {
      sanitizeBytes(bytes, formatter: MinifyFormatter(), into: &outputBuffer)
    }
    else if isPretty {
      prettyIndentPrefix.withUnsafeBufferPointer { prefix in
        if let prefixBase = prefix.baseAddress {
          sanitizeBytes(bytes, formatter: PrettyPrintFormatter(prefixBase: prefixBase), into: &outputBuffer)
        }
      }
    }
    else {
      withBorrowedUTF8(options.newLineChar) { newLine in
        withBorrowedUTF8(options.indentChar) { indent in
          withBorrowedUTF8(options.valueSeparationChar) { valueSep in
            let formatter = CustomFormatter(newLine: newLine, indent: indent, valueSep: valueSep)
            sanitizeBytes(bytes, formatter: formatter, into: &outputBuffer)
          }
        }
      }
    }

    return outputBuffer
  }

  /// Core zero-copy byte-level JSON sanitizer writing directly into `outputBuffer`.
  private static func sanitizeBytes<F: JSONFormatter>(
    _ bytes: UnsafeBufferPointer<UInt8>,
    formatter: F,
    into outputBuffer: inout ByteBuffer
  ) {
    let count = bytes.count
    var openedStructures = ContainerStack()
    var expectedTypes: ExpectedTokens = .containerStart
    var valueWillStart = false
    var valueBeingIgnored = false

    guard let base = bytes.baseAddress, count > 0 else {
      openContainer(
        0x7B,
        openedStructures: &openedStructures,
        expectedTypes: &expectedTypes,
        valueWillStart: &valueWillStart,
        formatter: formatter,
        outputBuffer: &outputBuffer
      )
      closeOpenStructures(&openedStructures, formatter, &outputBuffer)
      return
    }

    var currentIndex = 0

    // Skip UTF-8 BOM if present.
    if hasUTF8BOM(base: base, count: count) {
      currentIndex = 3
    }

    // Skip leading whitespace.
    while currentIndex < count, isWhitespace(base[currentIndex]) {
      currentIndex &+= 1
    }

    // Determine whether input starts with a valid opening container ('{' or '[').
    let isValidJsonStart: Bool
    let startingIsObject: Bool

    if currentIndex < count {
      let firstNonWhitespace = base[currentIndex]
      if firstNonWhitespace == 0x7B || firstNonWhitespace == 0x5B { // '{' or '['
        isValidJsonStart = true
        startingIsObject = firstNonWhitespace == 0x7B
      }
      else {
        var firstRelevantIndex = currentIndex
        while firstRelevantIndex < count {
          let byte = base[firstRelevantIndex]
          if byte == 0x7D || byte == 0x5D { // '}' or ']'
            break
          }
          firstRelevantIndex &+= 1
        }

        let firstRelevantByte = firstRelevantIndex < count ? base[firstRelevantIndex] : 0x7D
        startingIsObject = firstRelevantByte == 0x7D
        isValidJsonStart = false
      }
    }
    else {
      isValidJsonStart = false
      startingIsObject = true
    }

    if !isValidJsonStart {
      openContainer(
        startingIsObject ? 0x7B : 0x5B,
        openedStructures: &openedStructures,
        expectedTypes: &expectedTypes,
        valueWillStart: &valueWillStart,
        formatter: formatter,
        outputBuffer: &outputBuffer
      )
    }

    while currentIndex < count {
      let byte = base[currentIndex]

      switch byte {
        case 0x20, 0x0A, 0x0D, 0x09: // whitespace
          break

        case 0x22: // '"'
          if expectedTypes.contains(.valueStringStart) {
            currentIndex = scanAndAppendString(base: base, count: count, startIndex: currentIndex, into: &outputBuffer)
            expectedTypes = .afterValue
            continue
          }
          else if openedStructures.lastIsObject, expectedTypes.contains(.keyStart) {
            currentIndex = scanAndAppendString(base: base, count: count, startIndex: currentIndex, into: &outputBuffer)
            expectedTypes = .colon
            continue
          }

        case 0x7B, 0x5B: // '{' or '['
          openContainer(
            byte,
            openedStructures: &openedStructures,
            expectedTypes: &expectedTypes,
            valueWillStart: &valueWillStart,
            formatter: formatter,
            outputBuffer: &outputBuffer
          )

        case 0x7D, 0x5D: // '}' or ']'
          closeContainer(
            closingIsObject: byte == 0x7D,
            openedStructures: &openedStructures,
            expectedTypes: &expectedTypes,
            formatter: formatter,
            outputBuffer: &outputBuffer
          )

        case 0x3A: // ':'
          if expectedTypes.contains(.colon) {
            outputBuffer.append(0x3A)
            formatter.appendValueSeparator(to: &outputBuffer)

            valueWillStart = true
            expectedTypes = .afterColon
          }

        case 0x2C: // ','
          if expectedTypes.contains(.comma) {
            if valueBeingIgnored {
              var lookaheadIndex = currentIndex &+ 1
              while lookaheadIndex < count, isWhitespace(base[lookaheadIndex]) {
                lookaheadIndex &+= 1
              }

              if lookaheadIndex >= count {
                valueBeingIgnored = false
                currentIndex &+= 1
                continue
              }

              let nextByte = base[lookaheadIndex]
              if nextByte == 0x7D || nextByte == 0x5D { // '}' or ']'
                valueBeingIgnored = false
                currentIndex &+= 1
                continue
              }

              let isNextValueStart: Bool
              if openedStructures.lastIsObject {
                isNextValueStart = nextByte == 0x22 // '"'
              }
              else {
                isNextValueStart = startsJSONValue(base: base, count: count, at: lookaheadIndex, firstByte: nextByte)
              }

              if !isNextValueStart {
                currentIndex &+= 1
                continue
              }

              valueBeingIgnored = false
            }

            processComma(openedStructures.count, formatter, &outputBuffer)

            if openedStructures.lastIsObject {
              expectedTypes = .keyStart
            }
            else {
              valueWillStart = true
              expectedTypes = .arrayElement
            }
          }

        default:
          if valueWillStart {
            valueWillStart = false

            if expectedTypes.contains(.valueNumber), isNumberStart(byte) {
              currentIndex = scanAndAppendNumber(base: base, count: count, startIndex: currentIndex, into: &outputBuffer)
              expectedTypes = .numberContinuation
              continue
            }

            if let literal = matchLiteral(base: base, count: count, at: currentIndex, firstByte: byte),
               expectedTypes.contains(literal.expectedToken) {
              outputBuffer.append(literal)
              currentIndex &+= literal.byteCount
              expectedTypes = .afterValue
              continue
            }

            // Unknown unquoted value: replace with `null` and ignore until the next delimiter.
            outputBuffer.append(.nullLiteral)
            valueBeingIgnored = true
            expectedTypes = .afterValue
          }
          else if expectedTypes.contains(.valueNumber) {
            outputBuffer.append(byte)
            expectedTypes = .numberContinuation
          }
      }

      currentIndex &+= 1
    }

    // Close any remaining open structures.
    closeOpenStructures(&openedStructures, formatter, &outputBuffer)
  }
}

// MARK: - Private Byte-Level Helpers

extension SwiftJSONSanitizer {
  /// Returns `true` if `base[0..<count]` begins with a 3-byte UTF-8 BOM (`0xEF 0xBB 0xBF`).
  @inline(__always)
  private static func hasUTF8BOM(base: UnsafePointer<UInt8>, count: Int) -> Bool {
    return count >= 3
      && base[0] == 0xEF
      && base[1] == 0xBB
      && base[2] == 0xBF
  }

  /// Returns `true` if `byte` is ASCII JSON whitespace (` `, `\t`, `\n`, `\r`).
  @inline(__always)
  private static func isWhitespace(_ byte: UInt8) -> Bool {
    return byte <= 0x20 && ((UInt64(1) &<< byte) & 0x0000_0001_0000_2600) != 0
  }

  /// Returns `true` if `byte` can start a JSON number token (`'0'...'9'`, `'-'`, or `'.'`).
  @inline(__always)
  private static func isNumberStart(_ byte: UInt8) -> Bool {
    return (byte &- 0x30) <= 9
      || byte == 0x2D // '-'
      || byte == 0x2E // '.'
  }

  /// Returns `true` if `byte` is part of a standard JSON number literal (`0-9`, `.`, `-`, `+`, `e`, `E`).
  @inline(__always)
  private static func isStandardNumberByte(_ byte: UInt8) -> Bool {
    return isNumberStart(byte)
      || byte == 0x2B // '+'
      || (byte | 0x20) == 0x65 // 'e' / 'E'
  }

  /// Loads 16 bytes from `pointer` into a `SIMD16<UInt8>` without alignment assumptions.
  @inline(__always)
  private static func loadSIMD16(from pointer: UnsafePointer<UInt8>) -> SIMD16<UInt8> {
    var chunk = SIMD16<UInt8>()
    withUnsafeMutableBytes(of: &chunk) { dest in
      dest.baseAddress?.copyMemory(from: pointer, byteCount: 16)
    }
    return chunk
  }

  /// Matches an ASCII case-insensitive JSON keyword literal (`true`, `false`, or `null`)
  /// starting at `index`, given its already-loaded `firstByte`.
  @inline(__always)
  private static func matchLiteral(
    base: UnsafePointer<UInt8>,
    count: Int,
    at index: Int,
    firstByte: UInt8
  ) -> JSONLiteral? {
    switch firstByte | 0x20 {
      case 0x74: // 't' -> "true"
        guard index &+ 4 <= count,
              (base[index &+ 1] | 0x20) == 0x72,
              (base[index &+ 2] | 0x20) == 0x75,
              (base[index &+ 3] | 0x20) == 0x65 else {
          return nil
        }
        return .trueLiteral

      case 0x66: // 'f' -> "false"
        guard index &+ 5 <= count,
              (base[index &+ 1] | 0x20) == 0x61,
              (base[index &+ 2] | 0x20) == 0x6C,
              (base[index &+ 3] | 0x20) == 0x73,
              (base[index &+ 4] | 0x20) == 0x65 else {
          return nil
        }
        return .falseLiteral

      case 0x6E: // 'n' -> "null"
        guard index &+ 4 <= count,
              (base[index &+ 1] | 0x20) == 0x75,
              (base[index &+ 2] | 0x20) == 0x6C,
              (base[index &+ 3] | 0x20) == 0x6C else {
          return nil
        }
        return .nullLiteral

      default:
        return nil
    }
  }

  /// Returns `true` if `base[index...]` begins a recognizable JSON value token.
  @inline(__always)
  private static func startsJSONValue(
    base: UnsafePointer<UInt8>,
    count: Int,
    at index: Int,
    firstByte: UInt8
  ) -> Bool {
    if firstByte == 0x22 || firstByte == 0x7B || firstByte == 0x5B || isNumberStart(firstByte) {
      return true
    }
    return matchLiteral(base: base, count: count, at: index, firstByte: firstByte) != nil
  }

  /// Scans a JSON string starting at the opening `"` at `startIndex`, appends the full
  /// span in one contiguous copy, and auto-closes unterminated strings at EOF (preserving
  /// an odd trailing backslash).
  ///
  /// - Returns: The byte index immediately following the closing `"`, or `count` at EOF.
  @inline(__always)
  private static func scanAndAppendString(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    #if _endian(little)
    let quoteVec = SIMD16<UInt8>(repeating: 0x22)
    let backslashVec = SIMD16<UInt8>(repeating: 0x5C)
    #endif
    var index = startIndex &+ 1
    var hasDanglingEscape = false

    while index < count {
      #if _endian(little)
      while index &+ 16 <= count {
        let chunk = loadSIMD16(from: base.advanced(by: index))
        let special = (chunk .== quoteVec) .| (chunk .== backslashVec)
        let lanes = unsafeBitCast(special, to: SIMD2<UInt64>.self)
        let lo = lanes[0]
        let hi = lanes[1]
        if (lo | hi) == 0 {
          index &+= 16
          continue
        }

        index &+= lo != 0 ? (lo.trailingZeroBitCount &>> 3) : (8 &+ (hi.trailingZeroBitCount &>> 3))
        break
      }
      if index >= count {
        break
      }
      #endif

      let byte = base[index]
      if byte == 0x22 { // '"'
        outputBuffer.append(base.advanced(by: startIndex), count: (index &- startIndex) &+ 1)
        return index &+ 1
      }
      if byte == 0x5C { // '\'
        if index &+ 1 < count {
          index &+= 2
          continue
        }
        hasDanglingEscape = true
        break
      }
      index &+= 1
    }

    // Unterminated string at EOF: escape a dangling backslash before closing the string.
    outputBuffer.append(base.advanced(by: startIndex), count: count &- startIndex)
    if hasDanglingEscape {
      outputBuffer.append(0x5C) // '\'
    }
    outputBuffer.append(0x22) // '"'
    return count
  }

  /// Scans a contiguous run of standard JSON number bytes starting at `startIndex` and
  /// appends them in one copy.
  @inline(__always)
  private static func scanAndAppendNumber(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    var index = startIndex &+ 1
    while index < count, isStandardNumberByte(base[index]) {
      index &+= 1
    }
    outputBuffer.append(base.advanced(by: startIndex), count: index &- startIndex)
    return index
  }

  /// Handles opening a JSON object (`{`) or array (`[`), implicitly closing one prior
  /// container and inserting a comma when a sibling container begins unexpectedly.
  @inline(__always)
  private static func openContainer<F: JSONFormatter>(
    _ bracket: UInt8,
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    valueWillStart: inout Bool,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) {
    if !openedStructures.isEmpty, !expectedTypes.contains(.containerStart) {
      outputBuffer.removeTrailingComma()
      closeTopContainer(&openedStructures, formatter, &outputBuffer)
      processComma(openedStructures.count, formatter, &outputBuffer)
    }

    let isObject = bracket == 0x7B
    openedStructures.push(isObject: isObject)
    outputBuffer.append(bracket)
    formatter.appendIndentation(level: openedStructures.count, to: &outputBuffer)

    if isObject {
      expectedTypes = .objectStart
    }
    else {
      valueWillStart = true
      expectedTypes = .arrayElement
    }
  }

  /// Handles closing a JSON object (`}`) or array (`]`), closing a mismatched inner
  /// container first if necessary.
  @inline(__always)
  private static func closeContainer<F: JSONFormatter>(
    closingIsObject: Bool,
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) {
    let expectedToken: ExpectedTokens = closingIsObject ? .objectEnd : .arrayEnd
    guard expectedTypes.contains(expectedToken) else {
      return
    }

    outputBuffer.removeTrailingComma()

    if !openedStructures.isEmpty, openedStructures.lastIsObject != closingIsObject {
      closeTopContainer(&openedStructures, formatter, &outputBuffer)
    }

    if !openedStructures.isEmpty, openedStructures.lastIsObject == closingIsObject {
      closeTopContainer(&openedStructures, formatter, &outputBuffer)
    }

    expectedTypes = .afterValue
  }

  /// Pops the innermost open container and appends its indented closing delimiter.
  @inline(__always)
  private static func closeTopContainer<F: JSONFormatter>(
    _ openedStructures: inout ContainerStack,
    _ formatter: F,
    _ buffer: inout ByteBuffer
  ) {
    let lastWasObject = openedStructures.popIsObject()
    let closingBracket: UInt8 = lastWasObject ? 0x7D : 0x5D // '{' -> '}', '[' -> ']'
    formatter.appendIndentation(level: openedStructures.count, to: &buffer)
    buffer.append(closingBracket)
  }

  /// Appends a comma followed by indentation for `indentLevel`.
  @inline(__always)
  private static func processComma<F: JSONFormatter>(
    _ indentLevel: Int,
    _ formatter: F,
    _ buffer: inout ByteBuffer
  ) {
    buffer.append(0x2C) // ','
    formatter.appendIndentation(level: indentLevel, to: &buffer)
  }

  /// Closes all remaining open structures in LIFO order.
  @inline(__always)
  private static func closeOpenStructures<F: JSONFormatter>(
    _ openedStructures: inout ContainerStack,
    _ formatter: F,
    _ buffer: inout ByteBuffer
  ) {
    while !openedStructures.isEmpty {
      closeTopContainer(&openedStructures, formatter, &buffer)
    }
  }

  /// Validates that `bytes` is strictly valid RFC 3629 UTF-8 (matching `String(data:encoding:.utf8)`).
  ///
  /// Uses a 16-byte SIMD fast path to skip pure ASCII runs and stays in the scalar
  /// multi-byte loop across consecutive non-ASCII code points.
  private static func isValidUTF8(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
    guard let base = bytes.baseAddress else {
      return true
    }

    let count = bytes.count
    var index = 0

    while index < count {
      // Fast-skip 16 ASCII bytes at a time when no high bit is set.
      while index &+ 16 <= count {
        let chunk = loadSIMD16(from: base.advanced(by: index))
        let words = unsafeBitCast(chunk, to: SIMD2<UInt64>.self)
        if ((words[0] | words[1]) & 0x8080_8080_8080_8080) != 0 {
          break
        }
        index &+= 16
      }

      // Advance past leading ASCII bytes before any non-ASCII sequence.
      while index < count, base[index] < 0x80 {
        index &+= 1
      }

      // Decode consecutive non-ASCII code points without re-entering the 16-byte ASCII loop.
      while index < count, base[index] >= 0x80 {
        let b0 = base[index]
        if b0 >= 0xC2 && b0 <= 0xDF {
          // 2-byte sequence: C2..DF, 80..BF
          guard index &+ 1 < count, (base[index &+ 1] & 0xC0) == 0x80 else {
            return false
          }
          index &+= 2
        }
        else if b0 >= 0xE0 && b0 <= 0xEF {
          // 3-byte sequence:
          // E0: A0..BF, 80..BF (rejects overlongs)
          // E1..EC, EE..EF: 80..BF, 80..BF
          // ED: 80..9F, 80..BF (rejects UTF-16 surrogates U+D800..U+DFFF)
          guard index &+ 2 < count else {
            return false
          }
          let b1 = base[index &+ 1]
          let b2 = base[index &+ 2]
          guard (b2 & 0xC0) == 0x80 else {
            return false
          }
          if b0 == 0xE0 {
            guard b1 >= 0xA0 && b1 <= 0xBF else {
              return false
            }
          }
          else if b0 == 0xED {
            guard b1 >= 0x80 && b1 <= 0x9F else {
              return false
            }
          }
          else {
            guard (b1 & 0xC0) == 0x80 else {
              return false
            }
          }
          index &+= 3
        }
        else if b0 >= 0xF0 && b0 <= 0xF4 {
          // 4-byte sequence:
          // F0: 90..BF, 80..BF, 80..BF (rejects overlongs)
          // F1..F3: 80..BF, 80..BF, 80..BF
          // F4: 80..8F, 80..BF, 80..BF (rejects > U+10FFFF)
          guard index &+ 3 < count else {
            return false
          }
          let b1 = base[index &+ 1]
          let b2 = base[index &+ 2]
          let b3 = base[index &+ 3]
          guard (b2 & 0xC0) == 0x80, (b3 & 0xC0) == 0x80 else {
            return false
          }
          if b0 == 0xF0 {
            guard b1 >= 0x90 && b1 <= 0xBF else {
              return false
            }
          }
          else if b0 == 0xF4 {
            guard b1 >= 0x80 && b1 <= 0x8F else {
              return false
            }
          }
          else {
            guard (b1 & 0xC0) == 0x80 else {
              return false
            }
          }
          index &+= 4
        }
        else {
          return false
        }
      }
    }

    return true
  }
}
