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

    // Unterminated key ending with a trailing backslash at EOF.
    let unterminatedKey = #"{"abc\"#
    XCTAssertEqual(SwiftJSONSanitizer.sanitize(unterminatedKey, options: .minify), #"{"abc\\"}"#)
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
    XCTAssertEqual(
      SwiftJSONSanitizer.sanitize("{\"items\":[<html>a, notAValue</html>,FALSE,<html>b</html>,NULL,<html>c</html>,-5,<html>d</html>,.5]}", options: .minify),
      "{\"items\":[null,false,null,null,null,-5,null,.5]}"
    )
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
