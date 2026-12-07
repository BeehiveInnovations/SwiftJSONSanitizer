//  SwiftJSONSanitizerTests
//
//  Created by Fahad Gilani on 13/10/2024.
//

import XCTest
import Foundation
@testable import SwiftJSONSanitizer

final class SwiftJSONSanitizerTests: XCTestCase {
  /// Parses `jsonString` using `JSONSerialization` and returns the JSON object.
  /// - Parameter jsonString: A JSON string (object/array or fragments).
  /// - Returns: The deserialized JSON object.
  private func jsonObject(from jsonString: String) throws -> Any {
    guard let data = jsonString.data(using: .utf8) else {
      throw NSError(domain: "SwiftJSONSanitizerTests", code: 1)
    }

    return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
  }

  /// Parses `jsonString` and unwraps the deserialized JSON object as `T`.
  /// - Parameters:
  ///   - jsonString: A JSON string (object/array or fragments).
  ///   - type: The expected Swift representation (e.g., `[String: Any].self` or `[Any].self`).
  /// - Returns: The parsed JSON value cast to `T`.
  private func jsonObject<T>(
    from jsonString: String,
    as type: T.Type,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws -> T {
    return try XCTUnwrap(
      try jsonObject(from: jsonString) as? T,
      "Expected \(type) JSON",
      file: file,
      line: line
    )
  }

  func testValidJSON() {
    let input = "{\"key\": [11, 12, 13]}"
    let expected = """
        {
          "key": [
            11,
            12,
            13
          ]
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testNullValue() {
    let input = """
        {
          "key": null
        }
        """
    let expected = """
        {
          "key": null
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMissingClosingBracket() {
    let input = "{\"key\": [1, 2, 3"
    let expected = """
        {
          "key": [
            1,
            2,
            3
          ]
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMissingClosingBrace() {
    let input = "{\"key\": {\"nested\": true"
    let expected = """
        {
          "key": {
            "nested": true
          }
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testExtraClosingBracket() {
    let input = "{\"key\": [1, 2, 3]]}"
    let expected = """
        {
          "key": [
            1,
            2,
            3
          ]
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMultipleMissingClosingBrackets() {
    let input = "{\"key\": [[[1, 2, 3"
    let expected = """
            {
              "key": [
                [
                  [
                    1,
                    2,
                    3
                  ]
                ]
              ]
            }
            """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testExtraClosingBrace() {
    let input = "{\"key\": {\"nested\": true}}}"
    let expected = """
        {
          "key": {
            "nested": true
          }
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMultipleMissingClosingBraces() {
    let input = "{\"key\": {\"nested\": {\"deep\": true"
    let expected = """
            {
              "key": {
                "nested": {
                  "deep": true
                }
              }
            }
            """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMixedMissingClosingBracketsAndBraces() {
    let input = "{\"key\": [1, {\"nested\": [2, 3"
    let expected = """
            {
              "key": [
                1,
                {
                  "nested": [
                    2,
                    3
                  ]
                }
              ]
            }
            """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMismatchedBrackets() {
    let input = "{\"key\": [1, 2, 3}"
    let expected = """
        {
          "key": [
            1,
            2,
            3
          ]
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMismatchedBraces() {
    let input = "{\"key\": {\"nested\": true]"
    let expected = """
        {
          "key": {
            "nested": true
          }
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMultipleExtraClosingBrackets() {
    let input = "{\"key\": [1, 2, 3]]]]]}"
    let expected = """
            {
              "key": [
                1,
                2,
                3
              ]
            }
            """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMultipleExtraClosingBraces() {
    let input = "{\"key\": {\"nested\": true}}}}"
    let expected = """
            {
              "key": {
                "nested": true
              }
            }
            """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMixedExtraClosingBracketsAndBraces() {
    let input = "{\"key\": [1, {\"nested\": [2, 3]}]}}]"
    let expected = """
            {
              "key": [
                1,
                {
                  "nested": [
                    2,
                    3
                  ]
                }
              ]
            }
            """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }

  func testMissingOpeningBrace() {
    let input = "\"key\": {\"nested\": true}}"
    let expected = """
            {
              "key": {
                "nested": true
              }
            }
            """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMissingOpeningBracket() {
    let input = "1,2,3]]"
    let expected = """
    [
      1,
      2,
      3
    ]
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testUnbalancedMixOfBracketsAndBraces() {
    let input = "{\"data\": [{\"key\": 1}, {\"another\": 2]}"
    let expected = """
    {
      "data": [
        {
          "key": 1
        },
        {
          "another": 2
        }
      ]
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testTrailingComma() {
    let input = "{\"key\": [1, 2,]}"
    let expected = """
        {
          "key": [
            1,
            2
          ]
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMissingEndQuote() {
    let input = "{\"key\": \"string with no end quote"
    let expected = """
    {
      "key": "string with no end quote"
    }
    """
    
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMissingEndQuoteInArray() {
    let input = "{\"key\": [\"string with an end quote\", \"string with no end quote"
    let expected = """
    {
      "key": [
        "string with an end quote",
        "string with no end quote"
      ]
    }
    """
    let result = SwiftJSONSanitizer.sanitize(input)
    XCTAssertEqual(result, expected)
  }
  
  func testCaseInsensitiveLiterals() {
    let input = "{\"flag\": TRUE, \"other\": FALSE, \"value\": NuLl}"
    let expected = """
    {
      "flag": true,
      "other": false,
      "value": null
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testNumberFormats() {
    let input = "{\"values\": [-12.34e+10, 0.001, 42]}"
    let expected = """
    {
      "values": [
        -12.34e+10,
        0.001,
        42
      ]
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testCommaInString() {
    let input = """
    {"description":"This, and that
    """
    
    let expected = """
   {
     "description": "This, and that"
   }
   """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testBracketsAndBracesInString() {
    let input = """
    {"description":"This, {and} [that
    """
    
    let expected = """
    {
      "description": "This, {and} [that"
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }

  func testEscapedQuotesInString() {
    let input = "{\"key\": \"string with \\\"quotes\\\"\"}"
    let expected = """
        {
          "key": "string with \\"quotes\\""
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testNestedStructures() {
    let input = "{\"key1\": [1, {\"nested\": true}, 3], \"key2\": {\"a\": 1, \"b\": [2, 3]}}"
    let expected = """
        {
          "key1": [
            1,
            {
              "nested": true
            },
            3
          ],
          "key2": {
            "a": 1,
            "b": [
              2,
              3
            ]
          }
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testDeeplyNestedStructures() {
    let input = "{\"key1\": [{\"nested\": [{\"deep\": [1,2]}]}]}"
    let expected = """
    {
      "key1": [
        {
          "nested": [
            {
              "deep": [
                1,
                2
              ]
            }
          ]
        }
      ]
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testArraysTrailingComma() {
    let input = """
    {
      "key1": [
        "value1",
        "value2",
        "value3",
        "value4",
        {
          "nested": true
        },
      ]
    }
    """
    let expected = """
    {
      "key1": [
        "value1",
        "value2",
        "value3",
        "value4",
        {
          "nested": true
        }
      ]
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testStringArrayExtraBrace() {
    let input = """
    {
      "key1": [
        "value1",
        "value2",
        "value3",
      ]]
    }
    """
    let expected = """
    {
      "key1": [
        "value1",
        "value2",
        "value3"
      ]
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testMinification() {
    let input = """
        {
          "key1": [
            1,
            2,
            3
          ],
          "key2": {
            "nested": true
          }
        }
        """
    let expected = "{\"key1\":[1,2,3],\"key2\":{\"nested\":true}}"
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: .minify), expected)
  }
  
  func testCustomFormatting() {
    let input = "{\"key\": [1, 2, 3]}"
    let options = SwiftJSONSanitizer.Options(indentChar: "    ", newLineChar: "\n", valueSeparationChar: " ")
    let expected = """
        {
            "key": [
                1,
                2,
                3
            ]
        }
        """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: options), expected)
  }
  
  func testCustomFormattingWindowsStyle() {
    let input = "{\"key\": \"value\"}"
    let options = SwiftJSONSanitizer.Options(indentChar: "\t", newLineChar: "\r\n", valueSeparationChar: "")
    let expected = "{\r\n\t\"key\":\"value\"\r\n}"

    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: options), expected)
  }
  
  func testMalformedJSONRecovery() {
    let input = "{\"key\":{\"key1\": true}, \"key2\":{\"key2\": false}"
    let expected = """
    {
      "key": {
        "key1": true
      },
      "key2": {
        "key2": false
      }
    }
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }
  
  func testBrokenArray() {
    let input = """
    {"responses":[{"body":{"key":[{"error":{"code":"404"}}},{"body":{"key":[{"error":{"code":"404"}}}]}
    """
    let expected = """
    {"responses":[{"body":{"key":[{"error":{"code":"404"}}]}},{"body":{"key":[{"error":{"code":"404"}}]}}]}
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: .minify), expected)
  }
  
  func testExtraEndingBraces() {
    let input = """
    {
      "key": [{      
      }]}}}
    }
    """
    
    let expected = """
    {"key":[{}]}
    """
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: .minify), expected)
  }
  
  func testMissingBody() {
    let input = """
    {
    "body":<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.01//EN""http://www.w3.org/TR/html4/strict.dtd"></HTML>HTTP Error 404, The requested resource is not found</HTML> 
    }
    """
    
    let expected = """
    {
    "body": null
    }
    """
    
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: .minify), SwiftJSONSanitizer.sanitize(expected, options: .minify))
  }
  
  func testArrayValueSanitization() {
    let input = """
    {"items":["first",<html>broken</html>,"third"]}
    """
    let expected = """
    {
      "items": [
        "first",
        null,
        "third"
      ]
    }
    """

    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }

  func testArrayValueSanitization_CaseInsensitiveLiteralAfterIgnoredValue() {
    let input = """
    {"items":[<html>broken</html>,TRUE]}
    """
    let expected = """
    {
      "items": [
        null,
        true
      ]
    }
    """

    XCTAssertEqual(SwiftJSONSanitizer.sanitize(input), expected)
  }

  func testMissingEndQuoteWithTrailingBackslash_ObjectValue() throws {
    let input = #"{"key":"abc\"#

    let sanitized = SwiftJSONSanitizer.sanitize(input, options: .minify)
    let dict = try jsonObject(from: sanitized, as: [String: Any].self)

    XCTAssertEqual(dict["key"] as? String, "abc\\")
  }

  func testMissingEndQuoteWithTrailingBackslash_ArrayValue() throws {
    let input = #"["abc\"#

    let sanitized = SwiftJSONSanitizer.sanitize(input, options: .minify)
    let array = try jsonObject(from: sanitized, as: [Any].self)

    XCTAssertEqual(array.count, 1)
    XCTAssertEqual(array.first as? String, "abc\\")
  }

  func testUTF8BOMAtStartIsIgnored() throws {
    let input = "\u{feff}{\"key\": 1}"

    let sanitized = SwiftJSONSanitizer.sanitize(input, options: .minify)
    let dict = try jsonObject(from: sanitized, as: [String: Any].self)

    XCTAssertEqual(dict["key"] as? Int, 1)
  }

  func testUnicodeStringPreserved() throws {
    let input = #"{"emoji":"😃"}"#

    let sanitized = SwiftJSONSanitizer.sanitize(input, options: .minify)
    let dict = try jsonObject(from: sanitized, as: [String: Any].self)

    XCTAssertEqual(dict["emoji"] as? String, "😃")
  }
  
  func testLargeJSONPerformance() {
    let largeInput = generateLargeJSON(depth: 5, breadth: 10)
    
    measure {
      let result = SwiftJSONSanitizer.sanitize(largeInput, options: .minify)
      XCTAssertTrue(result.starts(with: "{"), "Sanitized output should start with '{'")
      XCTAssertTrue(result.hasSuffix("}"), "Sanitized output should end with '}'")
    }
  }

  func testMalformedJSONPerformance() {
    let malformedInput = generateMalformedJSON(depth: 4, breadth: 8)
    
    measure {
      let result = SwiftJSONSanitizer.sanitize(malformedInput, options: .minify)
      XCTAssertTrue(result.starts(with: "{"), "Sanitized output should start with '{'")
      XCTAssertTrue(result.hasSuffix("}"), "Sanitized output should end with '}'")
    }
  }

  func testDeeplyNestedJSONPerformance() {
    let deepInput = generateDeeplyNestedJSON(depth: 20)
    
    measure {
      let result = SwiftJSONSanitizer.sanitize(deepInput, options: .prettyPrint)
      XCTAssertTrue(result.starts(with: "{"), "Sanitized output should start with '{'")
      XCTAssertTrue(result.hasSuffix("}"), "Sanitized output should end with '}'")
    }
  }

  func testLargeArrayPerformance() {
    let arrayInput = generateLargeArray(size: 10000)
    
    measure {
      let result = SwiftJSONSanitizer.sanitize(arrayInput, options: .minify)
      XCTAssertTrue(result.starts(with: "["), "Sanitized output should start with '['")
      XCTAssertTrue(result.hasSuffix("]"), "Sanitized output should end with ']'")
    }
  }

  // MARK: - Optimization Hazard & Boundary Regression Tests

  func testStringScanningAcrossSIMDChunkBoundariesAndEscapes() throws {
    // Exercise every offset across the 16-byte SIMD chunk boundary (0...35) with
    // escaped quotes, escaped backslashes, plain unterminated EOF, and odd/even trailing backslashes.
    for padLength in 0...35 {
      let pad = String(repeating: "a", count: padLength)
      let cases: [(label: String, input: String, expected: String)] = [
        ("escaped quote", "{\"k\":\"\(pad)\\\"tail\"}", "\(pad)\"tail"),
        ("escaped backslash", "{\"k\":\"\(pad)\\\\\"}", "\(pad)\\"),
        ("unterminated plain", "{\"k\":\"\(pad)", pad),
        ("odd trailing backslash", "{\"k\":\"\(pad)\\", "\(pad)\\"),
        ("even trailing backslash", "{\"k\":\"\(pad)\\\\", "\(pad)\\"),
        ("triple trailing backslash", "{\"k\":\"\(pad)\\\\\\", "\(pad)\\\\")
      ]

      for testCase in cases {
        let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
        let dict = try jsonObject(from: sanitized, as: [String: Any].self)
        XCTAssertEqual(dict["k"] as? String, testCase.expected, "Failed \(testCase.label) at padLength=\(padLength)")
      }
    }

    // Unterminated key ending with a trailing backslash at EOF completes with `: null`.
    let unterminatedKey = #"{"abc\"#
    let sanitizedUnterminatedKey = SwiftJSONSanitizer.sanitize(unterminatedKey, options: .minify)
    XCTAssertEqual(sanitizedUnterminatedKey, #"{"abc\\":null}"#)
    let unterminatedDict = try jsonObject(from: sanitizedUnterminatedKey, as: [String: Any].self)
    XCTAssertTrue(unterminatedDict["abc\\"] is NSNull)
  }

  func testUnicodeComplexScriptsAndZWJEmojiPreserved() throws {
    let text = "Family: 👨‍👩‍👧‍👦 Flag: 🇦🇪 Wave: 👋🏽 Arabic: مرحبا بالعالم Hebrew: שלום CJK: 日本語中文한국어 Combining: e\u{0301} Quotes: \\\"ok\\\""
    let input = "{\"text\":\"\(text)\"}"
    let sanitized = SwiftJSONSanitizer.sanitize(input, options: .minify)
    let dict = try jsonObject(from: sanitized, as: [String: Any].self)
    XCTAssertEqual(
      dict["text"] as? String,
      "Family: 👨‍👩‍👧‍👦 Flag: 🇦🇪 Wave: 👋🏽 Arabic: مرحبا بالعالم Hebrew: שלום CJK: 日本語中文한국어 Combining: e\u{0301} Quotes: \"ok\""
    )
  }

  func testContainerStackAcross64And128BitOverflowBoundaries() throws {
    // Alternating object/array nesting reaching depth 150 (crossing 64 and 128 bit boundaries),
    // truncated halfway so auto-closing must pop every level in exact LIFO order.
    let depth = 150
    var input = ""
    var expectedSuffix = ""
    for level in 0..<depth {
      if level % 2 == 0 {
        input += "{\"o\(level)\":"
        expectedSuffix = "}" + expectedSuffix
      }
      else {
        input += "["
        expectedSuffix = "]" + expectedSuffix
      }
    }
    input += "42"

    let minified = SwiftJSONSanitizer.sanitize(input, options: .minify)
    XCTAssertEqual(minified, input + expectedSuffix)
    _ = try jsonObject(from: minified)

    // Verify prettyPrint indentation transitions cleanly across level 64 -> 65 -> 66 -> 128 -> 129.
    let pretty = SwiftJSONSanitizer.sanitize(input, options: .prettyPrint)
    _ = try jsonObject(from: pretty)
    XCTAssertTrue(pretty.contains("\n" + String(repeating: "  ", count: 64) + "{"))
    XCTAssertTrue(pretty.contains("\n" + String(repeating: "  ", count: 65) + "]"))
    XCTAssertTrue(pretty.contains("\n" + String(repeating: "  ", count: 66) + "{"))
    XCTAssertTrue(pretty.contains("\n" + String(repeating: "  ", count: 128) + "{"))
    XCTAssertTrue(pretty.contains("\n" + String(repeating: "  ", count: 129) + "]"))

    // Oscillate push/pop across the 64-level boundary to verify overflow bit reuse.
    var oscInput = ""
    for i in 0..<63 {
      oscInput += "{\"k\(i)\":"
    }
    // Depth is 63; push/pop alternating object/array groups crossing 64..68 multiple times.
    oscInput += "[{\"a\":[{\"b\":1}]},[{\"c\":[2]}]]"
    let oscMinified = SwiftJSONSanitizer.sanitize(oscInput, options: .minify)
    _ = try jsonObject(from: oscMinified)
    XCTAssertTrue(oscMinified.hasSuffix(String(repeating: "}", count: 63)))
  }

  func testFormattingOptionsDimensionCompleteness() {
    let input = "{\"a\":[1,2,]}"

    // Mutate each Options dimension independently from .prettyPrint and .minify.
    let onlyIndentDiff = SwiftJSONSanitizer.Options(indentChar: "   ", newLineChar: "\n", valueSeparationChar: " ")
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize(input, options: onlyIndentDiff),
      "{\n   \"a\": [\n      1,\n      2\n   ]\n}"
    )

    let onlyNewLineDiff = SwiftJSONSanitizer.Options(indentChar: "  ", newLineChar: "\r\n", valueSeparationChar: " ")
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize(input, options: onlyNewLineDiff),
      "{\r\n  \"a\": [\r\n    1,\r\n    2\r\n  ]\r\n}"
    )

    let onlySeparatorDiff = SwiftJSONSanitizer.Options(indentChar: "  ", newLineChar: "\n", valueSeparationChar: "")
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize(input, options: onlySeparatorDiff),
      "{\n  \"a\":[\n    1,\n    2\n  ]\n}"
    )

    let minifyWithSeparator = SwiftJSONSanitizer.Options(indentChar: "", newLineChar: "", valueSeparationChar: " ")
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize(input, options: minifyWithSeparator),
      "{\"a\": [1,2]}"
    )

    let newLineWithoutIndent = SwiftJSONSanitizer.Options(indentChar: "", newLineChar: "\n", valueSeparationChar: " ")
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize(input, options: newLineWithoutIndent),
      "{\n\"a\": [\n1,\n2\n]\n}"
    )

    // Non-uniform multi-byte ASCII and Unicode indents (general formatter path).
    let nonUniform = SwiftJSONSanitizer.Options(indentChar: "-> ", newLineChar: "\n", valueSeparationChar: " ")
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize("{\"a\":{\"b\":1}}", options: nonUniform),
      "{\n-> \"a\": {\n-> -> \"b\": 1\n-> }\n}"
    )

    let unicodeIndent = SwiftJSONSanitizer.Options(indentChar: "· ", newLineChar: "\n", valueSeparationChar: " ")
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize("{\"a\":{\"b\":1}}", options: unicodeIndent),
      "{\n· \"a\": {\n· · \"b\": 1\n· }\n}"
    )
  }

  func testDataAPIsAndUTF8ValidationParity() throws {
    // Valid boundary cases must match String(data:encoding:.utf8) -> sanitize.
    let validPayloads: [Data] = [
      Data(),
      Data("{}".utf8),
      Data("{\"empty\":\"\"}".utf8),
      Data("\u{feff}".utf8),
      Data("\u{feff}{\"bom\":true}".utf8),
      Data("\u{feff}\u{feff}{\"double_bom\":1}".utf8),
      Data("{\"nul\":\"a\0b\"}".utf8),
      // Exact UTF-8 code point boundaries: U+0080, U+07FF, U+0800, U+D7FF, U+E000, U+FFFF, U+10000, U+10FFFF
      Data("{\"b\":\"\u{0080}\u{07FF}\u{0800}\u{D7FF}\u{E000}\u{FFFF}\u{10000}\u{10FFFF}\"}".utf8),
      // Non-ASCII after > 16 ASCII bytes (tests SIMD ASCII fast-skip into multi-byte loop).
      Data("{\"long_ascii_prefix_1234567890\":\"日本語🚀العربية\"}".utf8)
    ]

    for payload in validPayloads {
      let expectedString = SwiftJSONSanitizer.sanitize(try XCTUnwrap(String(data: payload, encoding: .utf8)), options: .minify)
      XCTAssertEqual(SwiftJSONSanitizer.sanitize(payload, options: .minify), expectedString)
      let dataResult = try XCTUnwrap(SwiftJSONSanitizer.sanitizeData(payload, options: .minify))
      XCTAssertEqual(String(data: dataResult, encoding: .utf8), expectedString)
    }

    // Invalid UTF-8 sequences must return nil (matching String(data:encoding:.utf8) == nil).
    let invalidSequences: [[UInt8]] = [
      [0x80],                               // lone continuation
      [0xBF],                               // lone continuation
      [0xC0, 0x80],                         // overlong 2-byte NUL
      [0xC1, 0xBF],                         // overlong 2-byte
      [0xC2],                               // truncated 2-byte
      [0xC2, 0x7F],                         // bad continuation
      [0xE0, 0x80, 0x80],                   // overlong 3-byte
      [0xE0, 0x9F, 0xBF],                   // overlong 3-byte boundary
      [0xE0, 0xA0],                         // truncated 3-byte
      [0xED, 0xA0, 0x80],                   // UTF-16 high surrogate U+D800
      [0xED, 0xBF, 0xBF],                   // UTF-16 low surrogate U+DFFF
      [0xF0, 0x80, 0x80, 0x80],             // overlong 4-byte
      [0xF0, 0x8F, 0xBF, 0xBF],             // overlong 4-byte boundary
      [0xF0, 0x90, 0x80],                   // truncated 4-byte
      [0xF4, 0x90, 0x80, 0x80],             // > U+10FFFF
      [0xF5, 0x80, 0x80, 0x80],             // invalid lead byte
      [0xFE],                               // invalid lead byte
      [0xFF]                                // invalid lead byte
    ]

    for invalid in invalidSequences {
      for prefixLen in [0, 7, 16, 19] {
        var bytes = [UInt8](repeating: 0x61, count: prefixLen) // 'a'
        bytes.append(contentsOf: invalid)
        let data = Data(bytes)
        XCTAssertNil(String(data: data, encoding: .utf8))
        XCTAssertNil(SwiftJSONSanitizer.sanitize(data, options: .minify))
        XCTAssertNil(SwiftJSONSanitizer.sanitizeData(data, options: .minify))
      }
    }

    // Exercise ByteBuffer.makeData() slack-trimming path (large whitespace-heavy input minified).
    let paddedWhitespace = "{" + String(repeating: " ", count: 20_000) + "\"k\":1" + String(repeating: " ", count: 20_000) + "}"
    let paddedData = Data(paddedWhitespace.utf8)
    let minifiedData = try XCTUnwrap(SwiftJSONSanitizer.sanitizeData(paddedData, options: .minify))
    XCTAssertEqual(String(data: minifiedData, encoding: .utf8), "{\"k\":1}")
  }

  func testBridgedNSStringInputAndOptions() {
    let bridgedInput = NSString(string: "{\"k\":\"v\"") as String
    let bridgedIndent = NSString(string: "    ") as String
    let bridgedNewLine = NSString(string: "\r\n") as String
    let bridgedSep = NSString(string: " ") as String
    let opts = SwiftJSONSanitizer.Options(indentChar: bridgedIndent, newLineChar: bridgedNewLine, valueSeparationChar: bridgedSep)
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize(bridgedInput, options: opts),
      "{\r\n    \"k\": \"v\"\r\n}"
    )
  }

  func testConcurrentSanitizationThreadSafety() {
    let input = "{\"a\":[1,2,3,\"hello \\\"world\\\"\"],\"b\":TRUE"
    let expectedMinify = "{\"a\":[1,2,3,\"hello \\\"world\\\"\"],\"b\":true}"
    let expectedPretty = "{\n  \"a\": [\n    1,\n    2,\n    3,\n    \"hello \\\"world\\\"\"\n  ],\n  \"b\": true\n}"
    let customOpts = SwiftJSONSanitizer.Options(indentChar: "\t", newLineChar: "\n", valueSeparationChar: "")
    let expectedCustom = "{\n\t\"a\":[\n\t\t1,\n\t\t2,\n\t\t3,\n\t\t\"hello \\\"world\\\"\"\n\t],\n\t\"b\":true\n}"
    let inputData = Data(input.utf8)

    DispatchQueue.concurrentPerform(iterations: 64) { index in
      switch index % 4 {
        case 0:
          XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: .minify), expectedMinify)
        case 1:
          XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: .prettyPrint), expectedPretty)
        case 2:
          XCTAssertEqual(SwiftJSONSanitizer.sanitize(input, options: customOpts), expectedCustom)
        default:
          let dataOut = SwiftJSONSanitizer.sanitizeData(inputData, options: .minify)
          XCTAssertEqual(dataOut.flatMap { String(data: $0, encoding: .utf8) }, expectedMinify)
      }
    }
  }

  func testLiteralAndEmptyInputBoundaryCases() {
    // Empty and whitespace-only inputs synthesize an empty object.
    XCTAssertEqual(SwiftJSONSanitizer.sanitize("", options: .minify), "{}")
    XCTAssertEqual(SwiftJSONSanitizer.sanitize("  \n\t ", options: .minify), "{}")
    XCTAssertEqual(SwiftJSONSanitizer.sanitize("", options: .prettyPrint), "{\n  \n}")

    // Truncated keyword literals at EOF fall back to null.
    XCTAssertEqual(SwiftJSONSanitizer.sanitize("{\"a\":tru", options: .minify), "{\"a\":null}")
    XCTAssertEqual(SwiftJSONSanitizer.sanitize("{\"a\":fals", options: .minify), "{\"a\":null}")
    XCTAssertEqual(SwiftJSONSanitizer.sanitize("{\"a\":nul", options: .minify), "{\"a\":null}")

    // Ignored array value skips internal commas before non-values, then resumes on literals and numbers.
    let sanitizedIgnoredArray = SwiftJSONSanitizer.sanitize(
      "{\"items\":[<html>a, notAValue</html>,FALSE,<html>b</html>,NULL,<html>c</html>,-5,<html>d</html>,.5]}",
      options: .minify
    )
    XCTAssertEqual(sanitizedIgnoredArray, "{\"items\":[null,false,null,null,null,-5,null,0.5]}")
    XCTAssertNoThrow(try jsonObject(from: sanitizedIgnoredArray, as: [String: Any].self))
  }

  // MARK: - Real-World Malformed JSON Sanity Tests

  func testTruncatedObjectMembersAndTrailingCommas() throws {
    let cases: [(input: String, expected: String)] = [
      (#"{"a": 1, "next_k"#, #"{"a":1,"next_k":null}"#),
      (#"{"a": 1, "next""#, #"{"a":1,"next":null}"#),
      (#"{"a": 1, "next":"#, #"{"a":1,"next":null}"#),
      (#"[{"a": 1, "b"}, {"c": 2}]"#, #"[{"a":1,"b":null},{"c":2}]"#),
      (#"{"a": 1, "b", "c": 2}"#, #"{"a":1,"b":null,"c":2}"#),
      (#"{"a": 1,}"#, #"{"a":1}"#),
      (#"{"a": 1,"#, #"{"a":1}"#),
      ("[1, 2,", "[1,2]"),
      (#"{"a": 1, "b": foo, }"#, #"{"a":1,"b":null}"#),
      (#"{"a": 1, "b": foo"#, #"{"a":1,"b":null}"#)
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }

    // Pretty-printed truncated key includes value separator before `null`.
    let prettyTruncated = SwiftJSONSanitizer.sanitize(#"{"a": 1, "b"#, options: .prettyPrint)
    XCTAssertEqual(prettyTruncated, "{\n  \"a\": 1,\n  \"b\": null\n}")
    _ = try jsonObject(from: prettyTruncated)
  }

  func testMissingValuesAndMissingCommas() throws {
    let cases: [(input: String, expected: String)] = [
      (#"{"a": , "b": 1}"#, #"{"a":null,"b":1}"#),
      (#"{"a": }"#, #"{"a":null}"#),
      (#"[{"a": ]"#, #"[{"a":null}]"#),
      (#"{"a": 1 "b": 2}"#, #"{"a":1,"b":2}"#),
      (#"{"a": "x" "b": "y"}"#, #"{"a":"x","b":"y"}"#),
      (#"{"a": {"x": 1} "b": 2}"#, #"{"a":{"x":1},"b":2}"#),
      (#"{"a": true "b": false}"#, #"{"a":true,"b":false}"#),
      (#"[{"a":1} {"b":2}]"#, #"[{"a":1},{"b":2}]"#),
      ("[[1] [2]]", "[[1],[2]]"),
      ("[1 2 3]", "[1,2,3]"),
      (#"["a" 1 true false null]"#, #"["a",1,true,false,null]"#),
      ("[1,,2]", "[1,2]"),
      ("[,1,2]", "[1,2]"),
      (#"{"a":1,,"b":2}"#, #"{"a":1,"b":2}"#)
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testUnescapedControlCharactersAndInvalidStringEscapes() throws {
    // Raw control characters inside strings are escaped to valid RFC 8259 sequences.
    let rawControls = "{\"msg\":\"a\nb\rc\td\u{0008}e\u{000C}f\0g\u{001B}h\"}"
    let sanitizedControls = SwiftJSONSanitizer.sanitize(rawControls, options: .minify)
    XCTAssertEqual(sanitizedControls, #"{"msg":"a\nb\rc\td\be\ff\u0000g\u001bh"}"#)
    let controlsDict = try jsonObject(from: sanitizedControls, as: [String: Any].self)
    XCTAssertEqual(controlsDict["msg"] as? String, "a\nb\rc\td\u{0008}e\u{000C}f\0g\u{001B}h")

    // Invalid backslash escapes, broken \uXXXX escapes, and lone surrogates are escaped;
    // valid \uXXXX escapes and valid UTF-16 surrogate pairs are preserved.
    let escapeCases: [(input: String, expectedOutput: String, expectedDecoded: String)] = [
      (#"{"s":"C:\Users\data"}"#, #"{"s":"C:\\Users\\data"}"#, #"C:\Users\data"#),
      (#"{"s":"it\'s ok"}"#, #"{"s":"it\\'s ok"}"#, #"it\'s ok"#),
      (#"{"s":"\u12"}"#, #"{"s":"\\u12"}"#, #"\u12"#),
      (#"{"s":"\uZZZZ"}"#, #"{"s":"\\uZZZZ"}"#, #"\uZZZZ"#),
      (#"{"s":"\uD800"}"#, #"{"s":"\\uD800"}"#, #"\uD800"#),
      (#"{"s":"\uDC00"}"#, #"{"s":"\\uDC00"}"#, #"\uDC00"#),
      (#"{"s":"\uD800\u0041"}"#, #"{"s":"\\uD800\u0041"}"#, #"\uD800A"#),
      (#"{"s":"\u0041\uD83D\uDE00"}"#, #"{"s":"\u0041\uD83D\uDE00"}"#, "A😀"),
      ("{\"s\":\"a\\\nb\"}", #"{"s":"a\\\nb"}"#, "a\\\nb")
    ]

    for testCase in escapeCases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expectedOutput, "Input: \(testCase.input)")
      let dict = try jsonObject(from: sanitized, as: [String: Any].self)
      XCTAssertEqual(dict["s"] as? String, testCase.expectedDecoded, "Decoded mismatch for \(testCase.input)")
    }

    // Exercise raw control bytes across every 16-byte SIMD chunk alignment (0...20).
    for padLen in 0...20 {
      let pad = String(repeating: "x", count: padLen)
      let input = "{\"k\":\"\(pad)\n\(pad)\"}"
      let sanitized = SwiftJSONSanitizer.sanitize(input, options: .minify)
      let dict = try jsonObject(from: sanitized, as: [String: Any].self)
      XCTAssertEqual(dict["k"] as? String, "\(pad)\n\(pad)", "Control escape failed at padLen=\(padLen)")
    }
  }

  func testMalformedAndNonStandardNumbers() throws {
    let cases: [(input: String, expected: String)] = [
      (#"{"n": .5}"#, #"{"n":0.5}"#),
      (#"{"n": -.5}"#, #"{"n":-0.5}"#),
      (#"{"n": 5.}"#, #"{"n":5}"#),
      (#"{"n": +5}"#, #"{"n":5}"#),
      (#"{"n": +.5}"#, #"{"n":0.5}"#),
      (#"{"n": 007}"#, #"{"n":7}"#),
      (#"{"n": -007}"#, #"{"n":-7}"#),
      (#"{"n": 00.5}"#, #"{"n":0.5}"#),
      (#"{"n": 000}"#, #"{"n":0}"#),
      (#"{"n": -"#, #"{"n":null}"#),
      (#"{"n": .}"#, #"{"n":null}"#),
      (#"{"n": -.}"#, #"{"n":null}"#),
      (#"{"n": 12."#, #"{"n":12}"#),
      (#"{"n": 1e"#, #"{"n":1}"#),
      (#"{"n": 1e+"#, #"{"n":1}"#),
      (#"{"n": 1e-"#, #"{"n":1}"#),
      (#"{"n": .5e+2}"#, #"{"n":0.5e+2}"#),
      (#"{"n": NaN}"#, #"{"n":null}"#),
      (#"{"n": Infinity}"#, #"{"n":null}"#),
      (#"{"n": -Infinity}"#, #"{"n":null}"#),
      (#"{"n": +Infinity}"#, #"{"n":null}"#),
      ("[.5, 5., +5, 007, 1e+, NaN, -Infinity]", "[0.5,5,5,7,1,null,null]"),
      ("[NaN, Infinity, -Infinity, +Infinity]", "[null,null,null,null]"),
      ("[None, None, True, False]", "[null,null,true,false]"),
      (#"{"n": 12abc, "b": 1}"#, #"{"n":12,"b":1}"#),
      (#"{"n": 12 34}"#, #"{"n":12}"#)
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testLiteralWordBoundariesAndStaleValueState() throws {
    let cases: [(input: String, expected: String)] = [
      (#"{"a": trueish, "b": 1}"#, #"{"a":null,"b":1}"#),
      (#"{"a": falsehood, "b": 1}"#, #"{"a":null,"b":1}"#),
      ("[nullable, 1]", "[null,1]"),
      (#"{"a": true_1, "b": true}"#, #"{"a":null,"b":true}"#),
      (#"{"a": "hello" junk}"#, #"{"a":"hello"}"#),
      (#"{"a": {junk "b": 1}}"#, #"{"a":{"b":1}}"#),
      (#"{"items": [] junk}"#, #"{"items":[]}"#)
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testSingleQuotedStringsAndUnquotedObjectKeys() throws {
    let cases: [(input: String, expected: String)] = [
      ("{'key': 'value'}", #"{"key":"value"}"#),
      (#"{'a': 'it\'s "ok"'}"#, #"{"a":"it's \"ok\""}"#),
      ("{'a': True, 'b': False, 'c': None, 'd': 'ok'}", #"{"a":true,"b":false,"c":null,"d":"ok"}"#),
      ("{'a': 'line1\nline2'}", #"{"a":"line1\nline2"}"#),
      ("{'a': 'trail\\", #"{"a":"trail\\"}"#),
      ("['a' 'b',]", #"["a","b"]"#),
      (#"{key: "value", count: 1}"#, #"{"key":"value","count":1}"#),
      ("{a-b: 1, _c: 2, $d: 3}", #"{"a-b":1,"_c":2,"$d":3}"#),
      ("{a: 1 b: 2}", #"{"a":1,"b":2}"#),
      ("{key:", #"{"key":null}"#),
      ("{key", "{}")
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testCommentsWrappersAndTrailingGarbage() throws {
    let cases: [(input: String, expected: String)] = [
      ("{\n  // line comment\n  \"a\": 1\n}", #"{"a":1}"#),
      ("{/* block */ \"a\": /* inline */ 1}", #"{"a":1}"#),
      ("/* leading {not json} */\n{\"a\": 1}", #"{"a":1}"#),
      ("{\"a\": 1, /* trailing */ }", #"{"a":1}"#),
      ("{\"a\": /* unterminated", #"{"a":null}"#),
      ("{\"a\": 1} // eof comment", #"{"a":1}"#),
      ("```json\n{\"a\": 1}\n```", #"{"a":1}"#),
      ("```\n[1, 2, 3]\n```", "[1,2,3]"),
      (")]}',\n{\"a\": 1}", #"{"a":1}"#),
      ("while(1);{\"a\": 1}", #"{"a":1}"#),
      ("callback({\"a\": 1});", #"{"a":1}"#),
      ("Here is the JSON:\n{\"a\": 1}", #"{"a":1}"#),
      ("---\n{\"a\": 1}", #"{"a":1}"#),
      ("... loading\n{\"a\": 1}", #"{"a":1}"#),
      (#"{"a": 1} trailing garbage"#, #"{"a":1}"#),
      (#"{"a": 1}<br/><b>PHP Warning</b>"#, #"{"a":1}"#),
      (#"{"a": 1}{"b": 2}"#, #"{"a":1}"#),
      (#"{"a": 1 {"b": 2}"#, #"{"a":1}"#),
      (#"{"body": <style>body{color:red}</style>, "ok": true}"#, #"{"body":null,"ok":true}"#),
      (#"{"body": <div class="err">404</div>, "ok": true}"#, #"{"body":null,"ok":true}"#),
      ("{\u{00A0}\"a\":\u{00A0}1}", #"{"a":1}"#)
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testIgnoredValuesWithURLsCommentsAndUnquotedSiblingKeys() throws {
    let cases: [(input: String, expected: String)] = [
      // `//` and `/*` inside ignored HTML/URL values must not trigger comment skipping.
      (
        #"{"body":<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.01//EN"><HTML>Not Found</HTML>,"status":404}"#,
        #"{"body":null,"status":404}"#
      ),
      (
        #"{"error":<a href="https://example.com/help">Help</a>,"code":500}"#,
        #"{"error":null,"code":500}"#
      ),
      (
        #"{"items":[<a href="https://example.com">404</a>,"next"]}"#,
        #"{"items":[null,"next"]}"#
      ),
      (
        #"{"path":/tmp/*.log,"ok":true}"#,
        #"{"path":null,"ok":true}"#
      ),
      // URL schemes after commas inside ignored HTML must not be mistaken for unquoted keys.
      (
        #"{"body":<html>Visit, https://example.com</html>,"ok":true}"#,
        #"{"body":null,"ok":true}"#
      ),
      // Single-line prose/URL prefixes must not treat `https://` as a comment hiding the JSON.
      (
        #"Response from https://api.example.com: {"a": 1}"#,
        #"{"a":1}"#
      ),
      (
        "Response from https://api.example.com: not json",
        "{}"
      ),
      (
        "Here is JSON:\n// note with {brace}\n{\"a\": 1}",
        #"{"a":1}"#
      ),
      // Unquoted object keys following ignored values must terminate ignored-value recovery.
      (
        "{a: undefined, b: 1, c: 2}",
        #"{"a":null,"b":1,"c":2}"#
      ),
      (
        "{name: John, age: 30}",
        #"{"name":null,"age":30}"#
      ),
      (
        "{body: <html>404</html>, ok: true}",
        #"{"body":null,"ok":true}"#
      ),
      (
        "{onClick: function(){ return [1, 2]; }, id: 1}",
        #"{"onClick":null,"id":1}"#
      ),
      // `undefined` behaves as a null keyword (preserving array lengths and sibling fields),
      // and JSONC comments immediately after a comma following an ignored value do not drop siblings.
      (
        "[undefined, undefined, 1]",
        "[null,null,1]"
      ),
      (
        #"{"a": undefined, /* note */ "b": 1}"#,
        #"{"a":null,"b":1}"#
      ),
      (
        "{\"a\": foo,\n // next field\n \"b\": 1\n}",
        #"{"a":null,"b":1}"#
      ),
      (
        #"{"a": foo, /* } */ "b": 1}"#,
        #"{"a":null,"b":1}"#
      ),
      (
        "[foo, /* next */ 1, 2]",
        "[null,1,2]"
      ),
      (
        #"[{"a": foo, /* trailing } */ }, {"b": 1}]"#,
        #"[{"a":null},{"b":1}]"#
      ),
      (
        #"{"body":<html>a, //cdn.example.com</html>,"ok":true}"#,
        #"{"body":null,"ok":true}"#
      ),
      (
        #"{"body":<html>a, /* unclosed,"ok":true}"#,
        #"{"body":null,"ok":true}"#
      )
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testNestedKeylessContainersAndGluedNumericSuffixes() throws {
    let cases: [(input: String, expected: String)] = [
      // Keyless `{` / `[` inside nested objects unwind enclosing objects to stay valid JSON.
      (#"{"outer": {"a": 1 {"b": 2}}}"#, #"{"outer":{"a":1}}"#),
      (#"{"outer": {"a": 1, {"b": 2}}}"#, #"{"outer":{"a":1}}"#),
      (#"{"outer": {"a": [1] [2]}}"#, #"{"outer":{"a":[1]}}"#),
      (#"{"outer": {"a" {"b": 1}}}"#, #"{"outer":{"a":null}}"#),
      (
        #"{"responses": [{"outer": {"body": {"a": 1}, {"outer": {"body": {"b": 2}}}]}"#,
        #"{"responses":[{"outer":{"body":{"a":1}}},{"outer":{"body":{"b":2}}}]}"#
      ),
      // Malformed suffixes glued to numbers (including `-` / `+`) or garbage identifiers inside arrays
      // do not fabricate extra elements, while whitespace-separated values still recover missing commas.
      ("[12abc34, 5]", "[12,5]"),
      ("[12.34.56, 7]", "[12.34,7]"),
      ("[12e+5e2, 7]", "[12e+5,7]"),
      ("[12e+foo, 5]", "[12,5]"),
      ("[12 abc34, 5]", "[12,5]"),
      ("[2024-01-15, 5]", "[2024,5]"),
      (#"{"ids": [123-456, 789]}"#, #"{"ids":[123,789]}"#),
      ("[90-95]", "[90]"),
      ("[1+2]", "[1]"),
      ("[1 -2]", "[1,-2]"),
      ("[1 2]", "[1,2]")
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testStartFragmentInferenceNumericWrappersAndStrayApostrophes() throws {
    let cases: [(input: String, expected: String)] = [
      // Bare closing brackets and array fragments infer `[` even when elements contain `{...}` or keywords.
      ("]", "[]"),
      ("NaN, 1, 2]", "[null,1,2]"),
      ("1, 2, {\"a\": 1}]", "[1,2,{\"a\":1}]"),
      ("\"a\", \"b\"]", "[\"a\",\"b\"]"),
      // Numeric and literal-prefixed log/HTTP/prose wrappers skip to the embedded root container.
      ("2026-12-07 10:00:00 INFO {\"status\":\"ok\",\"id\":42}", "{\"status\":\"ok\",\"id\":42}"),
      ("200 OK\n{\"status\":\"ok\"}", "{\"status\":\"ok\"}"),
      ("1. {\"status\":\"ok\"}", "{\"status\":\"ok\"}"),
      ("True, here is the JSON:\n{\"a\": 1}", "{\"a\":1}"),
      // Stray apostrophes in contractions/prose after a value do not swallow the rest of the payload.
      (#"{"ok": true (it's verified), "id": 7}"#, #"{"ok":true,"id":7}"#),
      ("[true, false (doesn't matter), 3]", "[true,false,3]"),
      (#"{"a": 1 ' stray apostrophe, "id": 7}"#, #"{"a":1,"id":7}"#),
      (#"{"a": 1 ('note'), "id": 7}"#, #"{"a":1,"id":7}"#),
      ("[true, false ('note'), 3]", "[true,false,3]"),
      ("{'a': 1 'b': 2}", #"{"a":1,"b":2}"#)
    ]

    for testCase in cases {
      let sanitized = SwiftJSONSanitizer.sanitize(testCase.input, options: .minify)
      XCTAssertEqual(sanitized, testCase.expected, "Input: \(testCase.input)")
      _ = try jsonObject(from: sanitized)
    }
  }

  func testLargeNonJSONIdentifierRunsStayLinearTime() throws {
    let largeObjectGarbage = "{" + String(repeating: "a", count: 100_000) + "}"
    let largeBase64Like = String(repeating: "AbCdEf0123_-", count: 10_000) // 120 KB with no `{`, `[`, or `:`
    let repeatedIgnoredLineComments = "{\"a\":x" + String(repeating: ",a//", count: 25_000) + "}"
    let repeatedIgnoredBlockComments = "{\"a\":x" + String(repeating: ",a/*", count: 25_000) + "}"
    let repeatedCommaBlockComments = "{\"a\":x" + String(repeating: ",/*", count: 25_000) + "}"
    let repeatedCommaLineComments = "{\"a\":x" + String(repeating: ",//", count: 25_000) + "}"
    let repeatedEscapedApostrophes = "{\"a\":1" + String(repeating: "\\'", count: 25_000) + "}"

    let start = Date()
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(largeObjectGarbage, options: .minify), "{}")
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(largeBase64Like, options: .minify), "{}")
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(repeatedIgnoredLineComments, options: .minify), #"{"a":null}"#)
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(repeatedIgnoredBlockComments, options: .minify), #"{"a":null}"#)
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(repeatedCommaBlockComments, options: .minify), #"{"a":null}"#)
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(repeatedCommaLineComments, options: .minify), #"{"a":null}"#)
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(repeatedEscapedApostrophes, options: .minify), #"{"a":1}"#)
    let elapsed = Date().timeIntervalSince(start)
    XCTAssertLessThan(elapsed, 2.0, "Non-JSON adversarial runs should complete in linear time (took \(elapsed)s)")
  }
}


extension SwiftJSONSanitizerTests {
  private func generateLargeJSON(depth: Int, breadth: Int) -> String {
    func generateObject(_ currentDepth: Int) -> String {
      if currentDepth == 0 {
        return "{\"leaf\":\"value\"}"
      }
      
      var object = "{"
      for i in 0..<breadth {
        object += "\"key\(i)\":"
        object += generateObject(currentDepth - 1)
        if i < breadth - 1 {
          object += ","
        }
      }
      object += "}"
      return object
    }
    
    return generateObject(depth)
  }
  
  private func generateMalformedJSON(depth: Int, breadth: Int) -> String {
    func generateObject(_ currentDepth: Int) -> String {
      if currentDepth == 0 {
        return "{\"leaf\":\"value\"" // Missing closing brace
      }
      
      var object = "{"
      for i in 0..<breadth {
        object += "\"key\(i)\":"
        if i % 3 == 0 {
          object += "[1,2,3" // Missing closing bracket
        } else if i % 3 == 1 {
          object += generateObject(currentDepth - 1)
        } else {
          object += "\"string_value\","
        }
        if i < breadth - 1 && i % 2 == 0 {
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
  
  private func generateDeeplyNestedJSON(depth: Int) -> String {
    var json = "{"
    for i in 0..<depth {
      json += "\"level\(i)\": {"
    }
    json += "\"deepest\": \"value\""
    // Only close half the braces to make it malformed
    for _ in 0..<(depth / 2) {
      json += "}"
    }
    return json
  }
  
  private func generateLargeArray(size: Int) -> String {
    var json = "["
    for i in 0..<size {
      if i % 4 == 0 {
        json += "{\"index\":\(i),\"value\":\"string_\(i)\"}"
      } else if i % 4 == 1 {
        json += "\(i)"
      } else if i % 4 == 2 {
        json += "true"
      } else {
        json += "null"
      }
      
      if i < size - 1 {
        json += ","
      }
    }
    // Make it malformed by omitting closing bracket
    return json
  }
}
