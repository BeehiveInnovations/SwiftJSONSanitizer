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
    var ignoredBraceDepth = 0
    var ignoredCommentLookaheadFloor = 0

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

    // Skip leading whitespace, NBSP, and comments.
    currentIndex = skipTrivia(base: base, count: count, from: currentIndex)

    // Determine whether input starts with a valid opening container ('{' or '['),
    // skipping wrapper prefixes (e.g. Markdown fences, XSSI guards, JSONP) when present.
    let isValidJsonStart: Bool
    let startingIsObject: Bool

    if currentIndex < count {
      let firstByte = base[currentIndex]
      if firstByte == 0x7B || firstByte == 0x5B { // '{' or '['
        isValidJsonStart = true
        startingIsObject = firstByte == 0x7B
      }
      else {
        let startInfo = resolveNonContainerStart(base: base, count: count, from: currentIndex)
        currentIndex = startInfo.index
        isValidJsonStart = startInfo.isValidStart
        startingIsObject = startInfo.startingIsObject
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
            valueWillStart = false
            expectedTypes = .afterValue
            continue
          }
          else if openedStructures.lastIsObject, expectedTypes.contains(.keyStart) {
            currentIndex = scanAndAppendString(base: base, count: count, startIndex: currentIndex, into: &outputBuffer)
            expectedTypes = .colon
            continue
          }
          else if !openedStructures.isEmpty, expectedTypes.contains(.comma), !valueBeingIgnored {
            currentIndex = handleMissingCommaBeforeQuote(
              base: base,
              count: count,
              startIndex: currentIndex,
              isSingleQuoted: false,
              openedStructures: &openedStructures,
              expectedTypes: &expectedTypes,
              formatter: formatter,
              outputBuffer: &outputBuffer
            )
            continue
          }

        case 0x27: // '\'' (single-quoted string from JS/Python/LLM output)
          if let nextIndex = handleSingleQuotedToken(
            base: base,
            count: count,
            startIndex: currentIndex,
            openedStructures: &openedStructures,
            expectedTypes: &expectedTypes,
            valueWillStart: &valueWillStart,
            valueBeingIgnored: valueBeingIgnored,
            formatter: formatter,
            outputBuffer: &outputBuffer
          ) {
            currentIndex = nextIndex
            continue
          }

        case 0x7B, 0x5B: // '{' or '['
          if valueBeingIgnored {
            ignoredBraceDepth &+= 1
            currentIndex &+= 1
            continue
          }
          if !openContainer(
            byte,
            openedStructures: &openedStructures,
            expectedTypes: &expectedTypes,
            valueWillStart: &valueWillStart,
            formatter: formatter,
            outputBuffer: &outputBuffer
          ) {
            currentIndex = count
            continue
          }

        case 0x7D, 0x5D: // '}' or ']'
          if valueBeingIgnored {
            if ignoredBraceDepth > 0 {
              ignoredBraceDepth &-= 1
              currentIndex &+= 1
              continue
            }
            valueBeingIgnored = false
          }
          else if expectedTypes == .afterColon || expectedTypes == .colon {
            completeTruncatedObjectMember(expectedTypes: expectedTypes, formatter: formatter, into: &outputBuffer)
            valueWillStart = false
            expectedTypes = .afterValue
          }
          closeContainer(
            closingIsObject: byte == 0x7D,
            openedStructures: &openedStructures,
            expectedTypes: &expectedTypes,
            valueWillStart: &valueWillStart,
            formatter: formatter,
            outputBuffer: &outputBuffer
          )
          if openedStructures.isEmpty {
            currentIndex = count
            continue
          }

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
              if !shouldEndIgnoredValueAtComma(
                base: base,
                count: count,
                commaIndex: currentIndex,
                ignoredBraceDepth: ignoredBraceDepth,
                inObject: openedStructures.lastIsObject,
                valueBeingIgnored: &valueBeingIgnored,
                commentLookaheadFloor: &ignoredCommentLookaheadFloor
              ) {
                currentIndex &+= 1
                continue
              }
            }

            processComma(openedStructures.count, formatter, &outputBuffer)

            if openedStructures.lastIsObject {
              expectedTypes = .objectStart
            }
            else {
              valueWillStart = true
              expectedTypes = .arrayElement
            }
          }
          else if expectedTypes == .afterColon || expectedTypes == .colon {
            completeTruncatedObjectMember(expectedTypes: expectedTypes, formatter: formatter, into: &outputBuffer)
            valueWillStart = false
            processComma(openedStructures.count, formatter, &outputBuffer)
            expectedTypes = .objectStart
          }

        case 0x2F: // '/' (JS/JSONC line or block comment outside strings and ignored values)
          if !valueBeingIgnored, let afterComment = skipCommentIfPresent(base: base, count: count, at: currentIndex) {
            currentIndex = afterComment
            continue
          }
          if valueWillStart {
            valueWillStart = false
            outputBuffer.append(.nullLiteral)
            valueBeingIgnored = true
            expectedTypes = .afterValue
          }

        default:
          if valueWillStart {
            valueWillStart = false

            if expectedTypes.contains(.valueNumber), isNumberTokenStart(base: base, count: count, at: currentIndex, firstByte: byte) {
              currentIndex = scanAndAppendNumber(
                base: base,
                count: count,
                startIndex: currentIndex,
                valueBeingIgnored: &valueBeingIgnored,
                into: &outputBuffer
              )
              expectedTypes = .afterValue
              continue
            }

            if let literal = matchLiteral(base: base, count: count, at: currentIndex, firstByte: byte),
               expectedTypes.contains(literal.expectedToken) {
              outputBuffer.append(literal)
              currentIndex &+= literal.byteCount
              expectedTypes = .afterValue
              continue
            }

            if let nonStandardLength = matchNonStandardNullKeyword(base: base, count: count, at: currentIndex) {
              outputBuffer.append(.nullLiteral)
              currentIndex &+= nonStandardLength
              expectedTypes = .afterValue
              continue
            }

            if byte == 0xC2, currentIndex &+ 1 < count, base[currentIndex &+ 1] == 0xA0 {
              valueWillStart = true
              currentIndex &+= 2
              continue
            }

            // Unknown unquoted value: replace with `null` and ignore until the next delimiter.
            outputBuffer.append(.nullLiteral)
            valueBeingIgnored = true
            expectedTypes = .afterValue
          }
          else if !valueBeingIgnored, !openedStructures.isEmpty {
            if let nextIndex = handleUnexpectedNonValueByte(
              base: base,
              count: count,
              currentIndex: currentIndex,
              byte: byte,
              openedStructures: &openedStructures,
              expectedTypes: &expectedTypes,
              valueBeingIgnored: &valueBeingIgnored,
              formatter: formatter,
              outputBuffer: &outputBuffer
            ) {
              currentIndex = nextIndex
              continue
            }
          }
      }

      currentIndex &+= 1
    }

    finalizeAndCloseOpenStructures(
      openedStructures: &openedStructures,
      expectedTypes: expectedTypes,
      formatter: formatter,
      outputBuffer: &outputBuffer
    )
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

  /// Returns `true` if `byte` is an ASCII decimal digit (`'0'...'9'`).
  @inline(__always)
  private static func isDigit(_ byte: UInt8) -> Bool {
    return (byte &- 0x30) <= 9
  }

  /// Returns `true` if `byte` is a valid ASCII identifier start (`A-Z`, `a-z`, `_`, `$`).
  @inline(__always)
  private static func isIdentifierStart(_ byte: UInt8) -> Bool {
    return ((byte | 0x20) &- 0x61) <= 25 || byte == 0x5F || byte == 0x24
  }

  /// Returns `true` if `byte` can continue an ASCII identifier (`A-Z`, `a-z`, `0-9`, `_`, `$`).
  @inline(__always)
  private static func isIdentifierContinue(_ byte: UInt8) -> Bool {
    return isIdentifierStart(byte) || isDigit(byte)
  }

  /// Returns `true` if `base[index...]` can begin a JSON number (digit, signed digit/dot,
  /// or leading dot followed by a digit).
  @inline(__always)
  private static func isNumberTokenStart(
    base: UnsafePointer<UInt8>,
    count: Int,
    at index: Int,
    firstByte: UInt8
  ) -> Bool {
    if isDigit(firstByte) {
      return true
    }
    if index &+ 1 < count {
      let next = base[index &+ 1]
      if firstByte == 0x2D || firstByte == 0x2B { // '-' or '+'
        return isDigit(next) || next == 0x2E
      }
      if firstByte == 0x2E { // '.'
        return isDigit(next)
      }
    }
    return false
  }

  /// Returns `true` if `byte` is one of the 8 single-character RFC 8259 JSON escapes
  /// (`"`, `\`, `/`, `b`, `f`, `n`, `r`, `t`).
  @inline(__always)
  private static func isSimpleJSONEscape(_ byte: UInt8) -> Bool {
    switch byte {
      case 0x22, 0x5C, 0x2F, 0x62, 0x66, 0x6E, 0x72, 0x74:
        return true
      default:
        return false
    }
  }

  /// Returns the numeric value (`0...15`) of an ASCII hex digit, or `nil` if invalid.
  @inline(__always)
  private static func hexDigitValue(_ byte: UInt8) -> UInt16? {
    if (byte &- 0x30) <= 9 {
      return UInt16(byte &- 0x30)
    }
    let lower = byte | 0x20
    if (lower &- 0x61) <= 5 {
      return UInt16(lower &- 0x61) &+ 10
    }
    return nil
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

  /// Skips ASCII whitespace and UTF-8 NBSP (`0xC2 0xA0`) without consuming comments.
  @inline(__always)
  private static func skipWhitespaceAndNBSP(base: UnsafePointer<UInt8>, count: Int, from startIndex: Int) -> Int {
    var index = startIndex
    while index < count {
      let byte = base[index]
      if isWhitespace(byte) {
        index &+= 1
      }
      else if byte == 0xC2, index &+ 1 < count, base[index &+ 1] == 0xA0 {
        index &+= 2
      }
      else {
        break
      }
    }
    return index
  }

  /// Skips ASCII whitespace, UTF-8 NBSP (`0xC2 0xA0`), and JS/JSONC comments (`//`, `/* */`)
  /// starting at `index`.
  @inline(__always)
  private static func skipTrivia(base: UnsafePointer<UInt8>, count: Int, from startIndex: Int) -> Int {
    var index = startIndex
    while index < count {
      index = skipWhitespaceAndNBSP(base: base, count: count, from: index)
      if index < count, base[index] == 0x2F, let afterComment = skipCommentIfPresent(base: base, count: count, at: index) {
        index = afterComment
      }
      else {
        break
      }
    }
    return index
  }

  /// If `base[index...]` starts a `//` line comment or `/* */` block comment, returns the
  /// byte index immediately after the comment; otherwise returns `nil`.
  @inline(never)
  private static func skipCommentIfPresent(base: UnsafePointer<UInt8>, count: Int, at index: Int) -> Int? {
    guard index &+ 1 < count else {
      return nil
    }
    let second = base[index &+ 1]
    if second == 0x2F { // '//'
      var cursor = index &+ 2
      while cursor < count, base[cursor] != 0x0A, base[cursor] != 0x0D {
        cursor &+= 1
      }
      return cursor
    }
    if second == 0x2A { // '/*'
      var cursor = index &+ 2
      while cursor &+ 1 < count {
        if base[cursor] == 0x2A, base[cursor &+ 1] == 0x2F {
          return cursor &+ 2
        }
        cursor &+= 1
      }
      return count
    }
    return nil
  }

  /// Returns `true` when `afterToken` is followed (after trivia) by `]` or by `,`
  /// leading into another JSON value, `]`, or EOF, identifying a bare JSON array fragment
  /// missing its opening `[`.
  @inline(__always)
  private static func isBareArrayContinuation(
    base: UnsafePointer<UInt8>,
    count: Int,
    afterToken: Int
  ) -> Bool {
    let after = skipTrivia(base: base, count: count, from: afterToken)
    guard after < count else {
      return false
    }
    if base[after] == 0x5D { // ']'
      return true
    }
    if base[after] == 0x2C { // ','
      let afterComma = skipTrivia(base: base, count: count, from: after &+ 1)
      return afterComma >= count
        || base[afterComma] == 0x5D
        || startsJSONValue(base: base, count: count, at: afterComma, firstByte: base[afterComma])
    }
    return false
  }

  /// Resolves a non-`{`/non-`[` start by either inferring a missing opening `{` / `[`
  /// for genuine bare JSON fragments (`"key": ...`, `1,2,3]]`, `NaN, 1, 2]`), or skipping
  /// a non-JSON wrapper prefix (Markdown fence, XSSI guard, JSONP, log/HTTP/prose header)
  /// to the first root container.
  @inline(never)
  private static func resolveNonContainerStart(
    base: UnsafePointer<UInt8>,
    count: Int,
    from startIndex: Int
  ) -> (index: Int, isValidStart: Bool, startingIsObject: Bool) {
    let firstByte = base[startIndex]

    if firstByte == 0x22 || firstByte == 0x27 { // '"' or '\''
      var cursor = startIndex &+ 1
      while cursor < count {
        let byte = base[cursor]
        if byte == 0x5C { // '\'
          cursor &+= 2
          continue
        }
        if byte == firstByte {
          let afterQuote = skipTrivia(base: base, count: count, from: cursor &+ 1)
          if afterQuote < count, base[afterQuote] == 0x3A { // ':'
            return (startIndex, false, true)
          }
          if isBareArrayContinuation(base: base, count: count, afterToken: cursor &+ 1) {
            return (startIndex, false, false)
          }
          break
        }
        cursor &+= 1
      }
    }
    else if isNumberTokenStart(base: base, count: count, at: startIndex, firstByte: firstByte) {
      var cursor = startIndex
      if base[cursor] == 0x2D || base[cursor] == 0x2B { // '-' or '+'
        cursor &+= 1
      }
      while cursor < count, isDigit(base[cursor]) {
        cursor &+= 1
      }
      if cursor < count, base[cursor] == 0x2E { // '.'
        cursor &+= 1
        while cursor < count, isDigit(base[cursor]) {
          cursor &+= 1
        }
      }
      if cursor < count, (base[cursor] | 0x20) == 0x65 { // 'e' / 'E'
        cursor &+= 1
        if cursor < count, (base[cursor] == 0x2B || base[cursor] == 0x2D) {
          cursor &+= 1
        }
        while cursor < count, isDigit(base[cursor]) {
          cursor &+= 1
        }
      }
      if isBareArrayContinuation(base: base, count: count, afterToken: cursor) {
        return (startIndex, false, false)
      }
    }
    else if let keywordLength = matchLiteral(base: base, count: count, at: startIndex, firstByte: firstByte)?.byteCount
      ?? matchNonStandardNullKeyword(base: base, count: count, at: startIndex) {
      let afterKeyword = skipTrivia(base: base, count: count, from: startIndex &+ keywordLength)
      if afterKeyword < count, base[afterKeyword] == 0x3A { // ':'
        return (startIndex, false, true)
      }
      if isBareArrayContinuation(base: base, count: count, afterToken: startIndex &+ keywordLength) {
        return (startIndex, false, false)
      }
    }

    // Not confirmed as a bare fragment: scan past wrapper prefixes to the first `{` or `[`.
    var cursor = startIndex
    while cursor < count {
      let byte = base[cursor]
      if byte == 0x7B || byte == 0x5B { // '{' or '['
        return (cursor, true, byte == 0x7B)
      }
      // Only treat `//` or `/*` as a comment in wrapper text when preceded by whitespace
      // (avoids mistaking `http://` / `https://` in single-line prose/log prefixes for comments).
      if byte == 0x2F,
         cursor == startIndex || isWhitespace(base[cursor &- 1]),
         let afterComment = skipCommentIfPresent(base: base, count: count, at: cursor) {
        cursor = afterComment
        continue
      }
      cursor &+= 1
    }

    // No opening container found anywhere: infer `{` vs `[` from the first closing delimiter.
    var firstRelevantIndex = startIndex
    while firstRelevantIndex < count {
      let byte = base[firstRelevantIndex]
      if byte == 0x7D || byte == 0x5D { // '}' or ']'
        break
      }
      firstRelevantIndex &+= 1
    }

    let firstRelevantByte = firstRelevantIndex < count ? base[firstRelevantIndex] : 0x7D
    return (startIndex, false, firstRelevantByte == 0x7D)
  }

  /// Advances past an unquoted ASCII identifier run (`A-Z`, `a-z`, `0-9`, `_`, `$`, `-`)
  /// starting at `startIndex` and returns its exclusive end index.
  @inline(__always)
  private static func scanIdentifierEnd(
    base: UnsafePointer<UInt8>,
    count: Int,
    from startIndex: Int
  ) -> Int {
    var end = startIndex &+ 1
    while end < count, (isIdentifierContinue(base[end]) || base[end] == 0x2D) {
      end &+= 1
    }
    return end
  }

  /// Scans an identifier run starting at `startIndex` and checks whether it is followed
  /// (after optional whitespace/comments when `allowComments` is `true`) by `:`.
  ///
  /// Always returns the identifier's exclusive `end` index so callers can advance past
  /// rejected runs in O(N) total time instead of rescanning suffixes. Rejects URL schemes
  /// (`scheme://...`) so unquoted URLs in prose/HTML are not mistaken for object keys.
  @inline(never)
  private static func scanUnquotedIdentifier(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    allowComments: Bool = true
  ) -> (end: Int, isKey: Bool) {
    let end = scanIdentifierEnd(base: base, count: count, from: startIndex)
    let afterTrivia = allowComments
      ? skipTrivia(base: base, count: count, from: end)
      : skipWhitespaceAndNBSP(base: base, count: count, from: end)
    var isKey = afterTrivia < count && base[afterTrivia] == 0x3A // ':'
    if isKey,
       afterTrivia == end,
       afterTrivia &+ 2 < count,
       base[afterTrivia &+ 1] == 0x2F,
       base[afterTrivia &+ 2] == 0x2F {
      isKey = false
    }
    return (end, isKey)
  }

  /// Matches an ASCII case-insensitive JSON keyword literal (`true`, `false`, or `null`)
  /// starting at `index`, requiring a non-identifier boundary immediately after the keyword.
  @inline(__always)
  private static func matchLiteral(
    base: UnsafePointer<UInt8>,
    count: Int,
    at index: Int,
    firstByte: UInt8
  ) -> JSONLiteral? {
    let literal: JSONLiteral
    switch firstByte | 0x20 {
      case 0x74: // 't' -> "true"
        guard index &+ 4 <= count,
              (base[index &+ 1] | 0x20) == 0x72,
              (base[index &+ 2] | 0x20) == 0x75,
              (base[index &+ 3] | 0x20) == 0x65 else {
          return nil
        }
        literal = .trueLiteral

      case 0x66: // 'f' -> "false"
        guard index &+ 5 <= count,
              (base[index &+ 1] | 0x20) == 0x61,
              (base[index &+ 2] | 0x20) == 0x6C,
              (base[index &+ 3] | 0x20) == 0x73,
              (base[index &+ 4] | 0x20) == 0x65 else {
          return nil
        }
        literal = .falseLiteral

      case 0x6E: // 'n' -> "null"
        guard index &+ 4 <= count,
              (base[index &+ 1] | 0x20) == 0x75,
              (base[index &+ 2] | 0x20) == 0x6C,
              (base[index &+ 3] | 0x20) == 0x6C else {
          return nil
        }
        literal = .nullLiteral

      default:
        return nil
    }

    let end = index &+ literal.byteCount
    if end < count, isIdentifierContinue(base[end]) {
      return nil
    }
    return literal
  }

  /// Returns `true` if `base[index...]` begins a recognizable JSON value token.
  @inline(__always)
  private static func startsJSONValue(
    base: UnsafePointer<UInt8>,
    count: Int,
    at index: Int,
    firstByte: UInt8
  ) -> Bool {
    if firstByte == 0x22
      || firstByte == 0x27
      || firstByte == 0x7B
      || firstByte == 0x5B
      || isNumberTokenStart(base: base, count: count, at: index, firstByte: firstByte) {
      return true
    }
    return matchLiteral(base: base, count: count, at: index, firstByte: firstByte) != nil
      || matchNonStandardNullKeyword(base: base, count: count, at: index) != nil
  }

  /// Matches non-JSON null-equivalent keywords emitted by Python/JavaScript serializers
  /// (`NaN`, `Infinity`, `-Infinity`, `+Infinity`, `None`, `undefined`) with a trailing word
  /// boundary, returning the consumed byte count so array lengths and sibling fields are preserved.
  @inline(never)
  private static func matchNonStandardNullKeyword(
    base: UnsafePointer<UInt8>,
    count: Int,
    at index: Int
  ) -> Int? {
    let first = base[index]
    let length: Int
    if first == 0x4E { // 'N' -> "NaN" or "None"
      if index &+ 3 <= count, base[index &+ 1] == 0x61, base[index &+ 2] == 0x4E {
        length = 3 // "NaN"
      }
      else if index &+ 4 <= count,
              base[index &+ 1] == 0x6F,
              base[index &+ 2] == 0x6E,
              base[index &+ 3] == 0x65 {
        length = 4 // "None"
      }
      else {
        return nil
      }
    }
    else if first == 0x75 { // 'u' -> "undefined"
      guard index &+ 9 <= count,
            base[index &+ 1] == 0x6E, // 'n'
            base[index &+ 2] == 0x64, // 'd'
            base[index &+ 3] == 0x65, // 'e'
            base[index &+ 4] == 0x66, // 'f'
            base[index &+ 5] == 0x69, // 'i'
            base[index &+ 6] == 0x6E, // 'n'
            base[index &+ 7] == 0x65, // 'e'
            base[index &+ 8] == 0x64 else { // 'd'
        return nil
      }
      length = 9
    }
    else {
      var cursor = index
      if first == 0x2D || first == 0x2B { // '-' or '+'
        cursor &+= 1
      }
      guard cursor &+ 8 <= count,
            base[cursor] == 0x49,      // 'I'
            base[cursor &+ 1] == 0x6E, // 'n'
            base[cursor &+ 2] == 0x66, // 'f'
            base[cursor &+ 3] == 0x69, // 'i'
            base[cursor &+ 4] == 0x6E, // 'n'
            base[cursor &+ 5] == 0x69, // 'i'
            base[cursor &+ 6] == 0x74, // 't'
            base[cursor &+ 7] == 0x79 else { // 'y'
        return nil
      }
      length = (cursor &- index) &+ 8
    }

    let end = index &+ length
    if end < count, isIdentifierContinue(base[end]) {
      return nil
    }
    return length
  }

  /// Appends an RFC 8259 JSON escape sequence for an ASCII control byte (`0x00...0x1F`).
  @inline(never)
  private static func appendEscapedControlByte(_ byte: UInt8, to outputBuffer: inout ByteBuffer) {
    outputBuffer.append(0x5C) // '\'
    switch byte {
      case 0x08:
        outputBuffer.append(0x62) // 'b'
      case 0x09:
        outputBuffer.append(0x74) // 't'
      case 0x0A:
        outputBuffer.append(0x6E) // 'n'
      case 0x0C:
        outputBuffer.append(0x66) // 'f'
      case 0x0D:
        outputBuffer.append(0x72) // 'r'
      default:
        let hiNibble = byte &>> 4
        let loNibble = byte & 0x0F
        let hiChar: UInt8 = hiNibble < 10 ? (0x30 &+ hiNibble) : (0x61 &+ (hiNibble &- 10))
        let loChar: UInt8 = loNibble < 10 ? (0x30 &+ loNibble) : (0x61 &+ (loNibble &- 10))
        outputBuffer.append(0x75) // 'u'
        outputBuffer.append(0x30) // '0'
        outputBuffer.append(0x30) // '0'
        outputBuffer.append(hiChar)
        outputBuffer.append(loChar)
    }
  }

  /// Validates a `\uXXXX` escape (and any paired UTF-16 surrogate `\uDC00...\uDFFF`)
  /// starting at `index` (where `base[index] == '\\'` and `base[index + 1] == 'u'`).
  ///
  /// - Returns: `6` for a valid non-surrogate escape, `12` for a valid surrogate pair,
  ///   or `0` if truncated, non-hex, or an unpaired surrogate.
  @inline(never)
  private static func validUnicodeEscapeLength(
    base: UnsafePointer<UInt8>,
    count: Int,
    at index: Int
  ) -> Int {
    guard index &+ 6 <= count,
          let h0 = hexDigitValue(base[index &+ 2]),
          let h1 = hexDigitValue(base[index &+ 3]),
          let h2 = hexDigitValue(base[index &+ 4]),
          let h3 = hexDigitValue(base[index &+ 5]) else {
      return 0
    }
    let codeUnit = (h0 &<< 12) | (h1 &<< 8) | (h2 &<< 4) | h3
    if codeUnit < 0xD800 || codeUnit > 0xDFFF {
      return 6
    }
    // Reject lone low surrogates; require a following low surrogate for high surrogates.
    guard codeUnit <= 0xDBFF,
          index &+ 12 <= count,
          base[index &+ 6] == 0x5C,
          base[index &+ 7] == 0x75,
          let l0 = hexDigitValue(base[index &+ 8]),
          let l1 = hexDigitValue(base[index &+ 9]),
          let l2 = hexDigitValue(base[index &+ 10]),
          let l3 = hexDigitValue(base[index &+ 11]) else {
      return 0
    }
    let lowUnit = (l0 &<< 12) | (l1 &<< 8) | (l2 &<< 4) | l3
    return (lowUnit >= 0xDC00 && lowUnit <= 0xDFFF) ? 12 : 0
  }

  /// Scans a double-quoted JSON string starting at the opening `"` at `startIndex`,
  /// escaping unescaped control bytes (`0x00...0x1F`) and invalid backslash escapes,
  /// and auto-closing unterminated strings at EOF.
  ///
  /// - Returns: The byte index immediately following the closing `"`, or `count` at EOF.
  private static func scanAndAppendString(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    #if _endian(little)
    let quoteVec = SIMD16<UInt8>(repeating: 0x22)
    let backslashVec = SIMD16<UInt8>(repeating: 0x5C)
    let controlBoundVec = SIMD16<UInt8>(repeating: 0x20)
    #endif
    var runStart = startIndex
    var index = startIndex &+ 1
    var hasDanglingEscape = false

    while index < count {
      #if _endian(little)
      while index &+ 16 <= count {
        let chunk = loadSIMD16(from: base.advanced(by: index))
        let special = (chunk .== quoteVec) .| (chunk .== backslashVec) .| (chunk .< controlBoundVec)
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
        outputBuffer.append(base.advanced(by: runStart), count: (index &- runStart) &+ 1)
        return index &+ 1
      }
      if byte == 0x5C { // '\'
        if index &+ 1 >= count {
          hasDanglingEscape = true
          break
        }
        let escaped = base[index &+ 1]
        if isSimpleJSONEscape(escaped) {
          index &+= 2
          continue
        }
        index = handleInvalidOrUnicodeEscape(
          base: base,
          count: count,
          backslashIndex: index,
          escaped: escaped,
          runStart: &runStart,
          into: &outputBuffer
        )
        continue
      }
      if byte < 0x20 { // unescaped control character
        flushControlByte(
          base: base,
          index: index,
          byte: byte,
          runStart: &runStart,
          into: &outputBuffer
        )
        index &+= 1
        continue
      }
      index &+= 1
    }

    // Unterminated string at EOF: escape a dangling backslash before closing the string.
    return closeUnterminatedString(
      base: base,
      count: count,
      runStart: runStart,
      hasDanglingEscape: hasDanglingEscape,
      into: &outputBuffer
    )
  }

  /// Cold-path handler for `\uXXXX` and invalid backslash escapes inside double-quoted strings.
  @inline(never)
  private static func handleInvalidOrUnicodeEscape(
    base: UnsafePointer<UInt8>,
    count: Int,
    backslashIndex: Int,
    escaped: UInt8,
    runStart: inout Int,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    if escaped == 0x75 { // 'u'
      let validLength = validUnicodeEscapeLength(base: base, count: count, at: backslashIndex)
      if validLength > 0 {
        return backslashIndex &+ validLength
      }
    }
    outputBuffer.append(base.advanced(by: runStart), count: (backslashIndex &- runStart) &+ 1)
    outputBuffer.append(0x5C)
    let nextIndex = backslashIndex &+ 1
    runStart = nextIndex
    return nextIndex
  }

  /// Cold-path helper flushing the preceding clean span and escaping a raw control byte.
  @inline(never)
  private static func flushControlByte(
    base: UnsafePointer<UInt8>,
    index: Int,
    byte: UInt8,
    runStart: inout Int,
    into outputBuffer: inout ByteBuffer
  ) {
    outputBuffer.append(base.advanced(by: runStart), count: index &- runStart)
    appendEscapedControlByte(byte, to: &outputBuffer)
    runStart = index &+ 1
  }

  /// Cold-path helper closing an unterminated double-quoted string at EOF.
  @inline(never)
  private static func closeUnterminatedString(
    base: UnsafePointer<UInt8>,
    count: Int,
    runStart: Int,
    hasDanglingEscape: Bool,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    outputBuffer.append(base.advanced(by: runStart), count: count &- runStart)
    if hasDanglingEscape {
      outputBuffer.append(0x5C) // '\'
    }
    outputBuffer.append(0x22) // '"'
    return count
  }

  /// Converts a single-quoted string (`'...'`) into a valid double-quoted JSON string,
  /// escaping embedded `"` and control bytes, unescaping `\'`, and doubling invalid escapes.
  @inline(never)
  private static func scanAndAppendSingleQuotedString(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    outputBuffer.append(0x22) // '"'
    var index = startIndex &+ 1
    var runStart = index

    while index < count {
      let byte = base[index]
      if byte == 0x27 { // '\''
        outputBuffer.append(base.advanced(by: runStart), count: index &- runStart)
        outputBuffer.append(0x22) // '"'
        return index &+ 1
      }
      if byte == 0x22 { // '"' inside single quotes must be escaped
        outputBuffer.append(base.advanced(by: runStart), count: index &- runStart)
        outputBuffer.append(0x5C) // '\'
        outputBuffer.append(0x22) // '"'
        index &+= 1
        runStart = index
        continue
      }
      if byte == 0x5C { // '\'
        if index &+ 1 >= count {
          outputBuffer.append(base.advanced(by: runStart), count: count &- runStart)
          outputBuffer.append(0x5C) // escape dangling '\'
          outputBuffer.append(0x22) // '"'
          return count
        }
        let escaped = base[index &+ 1]
        if escaped == 0x27 { // '\'' -> emit plain '\'' (invalid escape in JSON)
          outputBuffer.append(base.advanced(by: runStart), count: index &- runStart)
          outputBuffer.append(0x27)
          index &+= 2
          runStart = index
          continue
        }
        if isSimpleJSONEscape(escaped) {
          index &+= 2
          continue
        }
        if escaped == 0x75 {
          let validLength = validUnicodeEscapeLength(base: base, count: count, at: index)
          if validLength > 0 {
            index &+= validLength
            continue
          }
        }
        outputBuffer.append(base.advanced(by: runStart), count: (index &- runStart) &+ 1)
        outputBuffer.append(0x5C)
        index &+= 1
        runStart = index
        continue
      }
      if byte < 0x20 {
        outputBuffer.append(base.advanced(by: runStart), count: index &- runStart)
        appendEscapedControlByte(byte, to: &outputBuffer)
        index &+= 1
        runStart = index
        continue
      }
      index &+= 1
    }

    outputBuffer.append(base.advanced(by: runStart), count: count &- runStart)
    outputBuffer.append(0x22) // '"'
    return count
  }

  /// Scans an RFC 8259 JSON integer or decimal number in one fast inline pass and appends
  /// it in one copy, delegating scientific notation and malformed numbers (`.5`, `5.`, `+5`,
  /// `007`, `-`, `1e+`, `-Infinity`) to the cold `appendNormalizedNumber` path.
  @inline(__always)
  private static func scanAndAppendNumber(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    valueBeingIgnored: inout Bool,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    var index = startIndex
    var byte = base[index]
    if byte == 0x2D { // '-'
      index &+= 1
      byte = index < count ? base[index] : 0
    }

    var valid = false
    if (byte &- 0x31) <= 8 { // '1'...'9'
      index &+= 1
      while index < count, isDigit(base[index]) {
        index &+= 1
      }
      valid = true
    }
    else if byte == 0x30 { // '0'
      index &+= 1
      valid = index >= count || !isDigit(base[index])
    }

    if valid, index < count, base[index] == 0x2E { // '.'
      index &+= 1
      if index < count, isDigit(base[index]) {
        index &+= 1
        while index < count, isDigit(base[index]) {
          index &+= 1
        }
      }
      else {
        valid = false
      }
    }

    if valid, index < count, (base[index] | 0x20) == 0x65 { // 'e' / 'E'
      valid = false
    }

    if valid {
      outputBuffer.append(base.advanced(by: startIndex), count: index &- startIndex)
      if index < count {
        let trailing = base[index]
        if trailing > 0x20, trailing != 0x2C, trailing != 0x5D, trailing != 0x7D {
          return skipGluedNumberSuffixIfPresent(base: base, count: count, from: index)
        }
      }
      return index
    }

    return appendNormalizedNumber(
      base: base,
      count: count,
      startIndex: startIndex,
      valueBeingIgnored: &valueBeingIgnored,
      into: &outputBuffer
    )
  }

  /// Cold-path helper skipping malformed trailing garbage glued directly onto a number
  /// token (e.g. `12abc34`, `12.34.56`, `2024-01-15`, `1+2`) so suffixes are not split
  /// into fabricated values.
  @inline(never)
  private static func skipGluedNumberSuffixIfPresent(
    base: UnsafePointer<UInt8>,
    count: Int,
    from startIndex: Int
  ) -> Int {
    let first = base[startIndex]
    guard isIdentifierContinue(first) || first == 0x2E || first == 0x2D || first == 0x2B else {
      return startIndex
    }
    var index = startIndex &+ 1
    while index < count {
      let byte = base[index]
      if isIdentifierContinue(byte) || byte == 0x2E || byte == 0x2B || byte == 0x2D {
        index &+= 1
      }
      else {
        break
      }
    }
    return index
  }

  /// Normalizes a non-RFC number token (`.5`, `-.5`, `5.`, `+5`, `007`, incomplete exponents,
  /// or bare `-`/`-Infinity`) into valid JSON (or `null` when no digits are present).
  @inline(never)
  private static func appendNormalizedNumber(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    valueBeingIgnored: inout Bool,
    into outputBuffer: inout ByteBuffer
  ) -> Int {
    var index = startIndex
    var isNegative = false
    if base[index] == 0x2D { // '-'
      isNegative = true
      index &+= 1
    }
    else if base[index] == 0x2B { // '+'
      index &+= 1
    }

    let intStart = index
    while index < count, isDigit(base[index]) {
      index &+= 1
    }
    let intEnd = index
    let hasIntDigits = intEnd > intStart

    var fracStart = index
    var fracEnd = index
    if index < count, base[index] == 0x2E { // '.'
      index &+= 1
      fracStart = index
      while index < count, isDigit(base[index]) {
        index &+= 1
      }
      fracEnd = index
    }
    let hasFracDigits = fracEnd > fracStart

    guard hasIntDigits || hasFracDigits else {
      outputBuffer.append(.nullLiteral)
      valueBeingIgnored = true
      return max(startIndex &+ 1, index)
    }

    if isNegative {
      outputBuffer.append(0x2D) // '-'
    }

    if hasIntDigits {
      var trimmedStart = intStart
      while trimmedStart &+ 1 < intEnd, base[trimmedStart] == 0x30 {
        trimmedStart &+= 1
      }
      outputBuffer.append(base.advanced(by: trimmedStart), count: intEnd &- trimmedStart)
    }
    else {
      outputBuffer.append(0x30) // leading '0' for `.5` / `-.5`
    }

    if hasFracDigits {
      outputBuffer.append(0x2E) // '.'
      outputBuffer.append(base.advanced(by: fracStart), count: fracEnd &- fracStart)
    }

    if index < count, (base[index] | 0x20) == 0x65 { // 'e' / 'E'
      var expCursor = index &+ 1
      if expCursor < count, (base[expCursor] == 0x2B || base[expCursor] == 0x2D) {
        expCursor &+= 1
      }
      let expDigitsStart = expCursor
      while expCursor < count, isDigit(base[expCursor]) {
        expCursor &+= 1
      }
      if expCursor > expDigitsStart {
        outputBuffer.append(base.advanced(by: index), count: expCursor &- index)
      }
      index = expCursor
    }

    if index < count {
      let trailing = base[index]
      if trailing > 0x20, trailing != 0x2C, trailing != 0x5D, trailing != 0x7D {
        return skipGluedNumberSuffixIfPresent(base: base, count: count, from: index)
      }
    }
    return index
  }

  /// Cold-path recovery unwinding enclosing unclosed objects when an unexpected `{` or `[`
  /// arrives where a key or comma was expected.
  ///
  /// - Returns: `false` when unwinding closes the root container so trailing sibling containers
  ///   are not concatenated after a finished root value.
  @inline(never)
  private static func unwindObjectsBeforeUnexpectedContainer<F: JSONFormatter>(
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) -> Bool {
    if expectedTypes == .colon {
      completeTruncatedObjectMember(expectedTypes: expectedTypes, formatter: formatter, into: &outputBuffer)
    }
    outputBuffer.removeTrailingComma()
    // Unwind any enclosing unclosed objects until we reach an enclosing array (or root).
    // A bare `{` or `[` cannot legally appear directly inside an object without a key.
    while openedStructures.lastIsObject {
      closeTopContainer(&openedStructures, formatter, &outputBuffer)
    }
    if openedStructures.isEmpty {
      return false
    }
    processComma(openedStructures.count, formatter, &outputBuffer)
    return true
  }

  /// Handles opening a JSON object (`{`) or array (`[`), inserting a missing comma when
  /// inside an array or implicitly closing unclosed objects before starting a sibling.
  ///
  /// - Returns: `false` when implicitly closing an unclosed root object finishes the document
  ///   (so a stray second root container is not concatenated).
  @discardableResult
  @inline(__always)
  private static func openContainer<F: JSONFormatter>(
    _ bracket: UInt8,
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    valueWillStart: inout Bool,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) -> Bool {
    if !openedStructures.isEmpty, !expectedTypes.contains(.containerStart) {
      guard unwindObjectsBeforeUnexpectedContainer(
        openedStructures: &openedStructures,
        expectedTypes: &expectedTypes,
        formatter: formatter,
        outputBuffer: &outputBuffer
      ) else {
        return false
      }
    }

    let isObject = bracket == 0x7B
    openedStructures.push(isObject: isObject)
    outputBuffer.append(bracket)
    formatter.appendIndentation(level: openedStructures.count, to: &outputBuffer)

    if isObject {
      valueWillStart = false
      expectedTypes = .objectStart
    }
    else {
      valueWillStart = true
      expectedTypes = .arrayElement
    }
    return true
  }

  /// Handles closing a JSON object (`}`) or array (`]`), closing a mismatched inner
  /// container first if necessary.
  @inline(__always)
  private static func closeContainer<F: JSONFormatter>(
    closingIsObject: Bool,
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    valueWillStart: inout Bool,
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

    valueWillStart = false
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

  /// Cold-path handler for inserting a missing comma before a quoted key or string value.
  @inline(never)
  private static func handleMissingCommaBeforeQuote<F: JSONFormatter>(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    isSingleQuoted: Bool,
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) -> Int {
    processComma(openedStructures.count, formatter, &outputBuffer)
    let nextIndex = isSingleQuoted
      ? scanAndAppendSingleQuotedString(base: base, count: count, startIndex: startIndex, into: &outputBuffer)
      : scanAndAppendString(base: base, count: count, startIndex: startIndex, into: &outputBuffer)
    expectedTypes = openedStructures.lastIsObject ? .colon : .afterValue
    return nextIndex
  }

  /// Validates that an apostrophe arriving where a comma was expected actually begins a
  /// closed single-quoted key (`'k':`) or array element (`'v',` / `'v']`), rather than an
  /// apostrophe inside prose contractions (`it's`, `doesn't`) or stray text.
  ///
  /// Strictly O(N) overall because escaped `\'` bytes are rejected up front and every
  /// unescaped `'` scans at most to the next unescaped `'` or newline.
  @inline(never)
  private static func isPlausibleMissingCommaSingleQuotedToken(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    inObject: Bool
  ) -> Bool {
    if startIndex > 0 {
      let previous = base[startIndex &- 1]
      if isIdentifierContinue(previous) || previous == 0x5C {
        return false
      }
    }

    var cursor = startIndex &+ 1
    while cursor < count {
      let byte = base[cursor]
      if byte == 0x5C { // '\'
        cursor &+= 2
        continue
      }
      if byte == 0x27 { // '\''
        let after = skipWhitespaceAndNBSP(base: base, count: count, from: cursor &+ 1)
        if inObject {
          return after < count && base[after] == 0x3A // ':'
        }
        if after >= count {
          return true
        }
        let next = base[after]
        return next == 0x2C // ','
          || next == 0x5D // ']'
          || next == 0x7D // '}'
          || startsJSONValue(base: base, count: count, at: after, firstByte: next)
      }
      if byte == 0x0A || byte == 0x0D {
        return false
      }
      cursor &+= 1
    }
    return false
  }

  /// Cold-path handler for a single-quoted string token (`'...'`).
  @inline(never)
  private static func handleSingleQuotedToken<F: JSONFormatter>(
    base: UnsafePointer<UInt8>,
    count: Int,
    startIndex: Int,
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    valueWillStart: inout Bool,
    valueBeingIgnored: Bool,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) -> Int? {
    if expectedTypes.contains(.valueStringStart) {
      let nextIndex = scanAndAppendSingleQuotedString(base: base, count: count, startIndex: startIndex, into: &outputBuffer)
      valueWillStart = false
      expectedTypes = .afterValue
      return nextIndex
    }
    if openedStructures.lastIsObject, expectedTypes.contains(.keyStart) {
      let nextIndex = scanAndAppendSingleQuotedString(base: base, count: count, startIndex: startIndex, into: &outputBuffer)
      expectedTypes = .colon
      return nextIndex
    }
    if !openedStructures.isEmpty,
       expectedTypes.contains(.comma),
       !valueBeingIgnored,
       isPlausibleMissingCommaSingleQuotedToken(
         base: base,
         count: count,
         startIndex: startIndex,
         inObject: openedStructures.lastIsObject
       ) {
      return handleMissingCommaBeforeQuote(
        base: base,
        count: count,
        startIndex: startIndex,
        isSingleQuoted: true,
        openedStructures: &openedStructures,
        expectedTypes: &expectedTypes,
        formatter: formatter,
        outputBuffer: &outputBuffer
      )
    }
    return nil
  }

  /// Cold-path lookahead deciding whether a `,` terminates an ignored bogus value and
  /// should be emitted into the output.
  ///
  /// Maintains `commentLookaheadFloor` as a monotonic high-water mark so comment lookahead
  /// after commas stays strictly O(N) even on crafted inputs with repeated `,/*` or `,//`.
  @inline(never)
  private static func shouldEndIgnoredValueAtComma(
    base: UnsafePointer<UInt8>,
    count: Int,
    commaIndex: Int,
    ignoredBraceDepth: Int,
    inObject: Bool,
    valueBeingIgnored: inout Bool,
    commentLookaheadFloor: inout Int
  ) -> Bool {
    if ignoredBraceDepth > 0 {
      return false
    }

    var lookaheadIndex = skipWhitespaceAndNBSP(base: base, count: count, from: commaIndex &+ 1)
    if lookaheadIndex >= count {
      valueBeingIgnored = false
      return false
    }

    var nextByte = base[lookaheadIndex]
    if nextByte == 0x7D || nextByte == 0x5D { // '}' or ']'
      valueBeingIgnored = false
      return false
    }

    if nextByte == 0x2F { // '/' -> bounded O(N) JSONC comment lookahead after a comma
      if lookaheadIndex < commentLookaheadFloor {
        return false
      }
      let afterComments = skipTrivia(base: base, count: count, from: lookaheadIndex)
      if afterComments > commentLookaheadFloor {
        commentLookaheadFloor = afterComments
      }
      if afterComments == lookaheadIndex || afterComments >= count {
        return false
      }
      lookaheadIndex = afterComments
      nextByte = base[lookaheadIndex]
      if nextByte == 0x7D || nextByte == 0x5D {
        valueBeingIgnored = false
        return false
      }
    }

    let isNextValueStart: Bool
    if inObject {
      isNextValueStart = nextByte == 0x22
        || nextByte == 0x27
        || (isIdentifierStart(nextByte)
            && scanUnquotedIdentifier(
              base: base,
              count: count,
              startIndex: lookaheadIndex,
              allowComments: false
            ).isKey)
    }
    else {
      isNextValueStart = startsJSONValue(base: base, count: count, at: lookaheadIndex, firstByte: nextByte)
    }

    if !isNextValueStart {
      return false
    }

    valueBeingIgnored = false
    return true
  }

  /// Cold-path handler for unexpected bytes outside `valueWillStart` (NBSP, unquoted object
  /// keys, and missing commas before numbers/literals inside arrays).
  @inline(never)
  private static func handleUnexpectedNonValueByte<F: JSONFormatter>(
    base: UnsafePointer<UInt8>,
    count: Int,
    currentIndex: Int,
    byte: UInt8,
    openedStructures: inout ContainerStack,
    expectedTypes: inout ExpectedTokens,
    valueBeingIgnored: inout Bool,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) -> Int? {
    if byte == 0xC2, currentIndex &+ 1 < count, base[currentIndex &+ 1] == 0xA0 {
      return currentIndex &+ 2
    }

    if openedStructures.lastIsObject,
       (expectedTypes.contains(.keyStart) || expectedTypes.contains(.comma)),
       isIdentifierStart(byte) {
      let scan = scanUnquotedIdentifier(base: base, count: count, startIndex: currentIndex)
      if scan.isKey {
        if !expectedTypes.contains(.keyStart) {
          processComma(openedStructures.count, formatter, &outputBuffer)
        }
        outputBuffer.append(0x22) // '"'
        outputBuffer.append(base.advanced(by: currentIndex), count: scan.end &- currentIndex)
        outputBuffer.append(0x22) // '"'
        expectedTypes = .colon
      }
      // Advance past the entire identifier run even when rejected to stay strictly O(N).
      return scan.end
    }

    if !openedStructures.lastIsObject, expectedTypes.contains(.comma) {
      if isNumberTokenStart(base: base, count: count, at: currentIndex, firstByte: byte) {
        processComma(openedStructures.count, formatter, &outputBuffer)
        let nextIndex = scanAndAppendNumber(
          base: base,
          count: count,
          startIndex: currentIndex,
          valueBeingIgnored: &valueBeingIgnored,
          into: &outputBuffer
        )
        expectedTypes = .afterValue
        return nextIndex
      }
      if let literal = matchLiteral(base: base, count: count, at: currentIndex, firstByte: byte) {
        processComma(openedStructures.count, formatter, &outputBuffer)
        outputBuffer.append(literal)
        expectedTypes = .afterValue
        return currentIndex &+ literal.byteCount
      }
      if let nonStandardLength = matchNonStandardNullKeyword(base: base, count: count, at: currentIndex) {
        processComma(openedStructures.count, formatter, &outputBuffer)
        outputBuffer.append(.nullLiteral)
        expectedTypes = .afterValue
        return currentIndex &+ nonStandardLength
      }
      if isIdentifierStart(byte) {
        // Skip unknown garbage identifier tokens inside arrays in one pass so embedded digits
        // (e.g. `abc34` in `[12 abc34, 5]`) do not fabricate extra elements.
        return scanIdentifierEnd(base: base, count: count, from: currentIndex)
      }
    }

    return nil
  }

  /// Cold-path helper completing a truncated object key (`.colon`) or missing value
  /// after `:` (`.afterColon`) with `: null` or `null`.
  @inline(never)
  private static func completeTruncatedObjectMember<F: JSONFormatter>(
    expectedTypes: ExpectedTokens,
    formatter: F,
    into outputBuffer: inout ByteBuffer
  ) {
    if expectedTypes == .colon {
      outputBuffer.append(0x3A) // ':'
      formatter.appendValueSeparator(to: &outputBuffer)
    }
    outputBuffer.append(.nullLiteral)
  }

  /// Completes any truncated object member or removes a dangling trailing comma at EOF,
  /// then closes all remaining open containers.
  @inline(never)
  private static func finalizeAndCloseOpenStructures<F: JSONFormatter>(
    openedStructures: inout ContainerStack,
    expectedTypes: ExpectedTokens,
    formatter: F,
    outputBuffer: inout ByteBuffer
  ) {
    if !openedStructures.isEmpty {
      if expectedTypes == .colon || expectedTypes == .afterColon {
        completeTruncatedObjectMember(expectedTypes: expectedTypes, formatter: formatter, into: &outputBuffer)
      }
      else {
        outputBuffer.removeTrailingComma()
      }
    }
    closeOpenStructures(&openedStructures, formatter, &outputBuffer)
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
