# SwiftJSONSanitizer

`SwiftJSONSanitizer` repairs and formats malformed JSON strings and UTF-8 `Data` before you pass them to `JSONDecoder` or `JSONSerialization`.

Production APIs, proxies, log streams, and language models sometimes return JSON that is truncated, wrapped in extra text, or slightly out of spec. Because `JSONDecoder` rejects the entire payload on a single syntax error, you can decode valid responses normally and fall back to `SwiftJSONSanitizer` only when decoding fails.

## Benefits

- **Recovers common broken payloads** so `JSONDecoder` can still parse usable fields instead of failing the whole response.
- **Fast byte-level processing** over UTF-8 with SIMD string scanning, zero external dependencies, and direct `Data`-to-`Data` sanitization that avoids intermediate `String` copies.
- **Flexible output formatting** with built-in `.prettyPrint`, `.minify`, and custom indentation, line-break, and separator options.
- **Thread-safe by construction** with stateless static entry points and `Sendable` options for Swift 6 concurrency.

## Malformed JSON Handled

| Category | Example Input | Sanitized Output (`.minify`) |
|---|---|---|
| Truncated structures and keys | `{"a": [1, 2, "next` | `{"a":[1,2,"next"]}` |
| Truncated object members | `{"a": 1, "b":` or `{"a": 1, "b"` | `{"a":1,"b":null}` |
| Missing opening or extra closing delimiters | `"key": {"ok": true}}}` | `{"key":{"ok":true}}` |
| Mismatched brackets and braces | `{"key": [1, 2, 3}` | `{"key":[1,2,3]}` |
| Trailing, duplicate, or missing commas | `{"a": 1 "b": [2,,3,]}` | `{"a":1,"b":[2,3]}` |
| Missing values after colons | `{"a": , "b": }` | `{"a":null,"b":null}` |
| Unescaped control characters in strings | Raw newline, tab, or NUL inside `"..."` | Escaped as `\n`, `\t`, `\u0000` |
| Invalid string escapes | `"C:\Users\data"`, `"\uZZZZ"`, lone `"\uD800"` | `"C:\\Users\\data"`, `"\\uZZZZ"`, `"\\uD800"` |
| Single-quoted strings and unquoted keys | `{'a': 'it\'s', count: 1}` | `{"a":"it's","count":1}` |
| Case-insensitive literals and bogus values | `{"ok": TRUE, "body": <html>404</html>}` | `{"ok":true,"body":null}` |
| Non-standard numbers | `.5`, `5.`, `+5`, `007`, `1e+`, `NaN`, `-Infinity` | `0.5`, `5`, `5`, `7`, `1`, `null`, `null` |
| JavaScript / JSONC comments | `// line` and `/* block */` comments | Stripped outside strings |
| Wrapper prefixes and trailing text | Markdown fences, `)]}',` XSSI prefixes, JSONP, trailing HTML/warnings | Inner JSON object or array only |
| Leading UTF-8 BOM and NBSP | `\u{FEFF}` BOM and `\u{00A0}` whitespace outside strings | Ignored |

**Scope and limits:** `SwiftJSONSanitizer` targets JSON objects and arrays (`{...}` and `[...]`). Unknown unquoted values (such as HTML error bodies or `NaN`/`Infinity`) are replaced with `null` so surrounding fields remain decodable. The `Data` APIs validate UTF-8 strictly and return `nil` when the input is not valid UTF-8.

## Requirements

- Swift 6.0+
- macOS 10.15+, iOS 13+, tvOS 12+, watchOS 9+
- No external dependencies

## Installation

Add `SwiftJSONSanitizer` to your `Package.swift`:

```swift
dependencies: [
  .package(url: "https://github.com/BeehiveInnovations/SwiftJSONSanitizer.git", from: "1.3.1")
]
```

Then add the library product to your target:

```swift
.target(
  name: "YourTarget",
  dependencies: [
    .product(name: "SwiftJSONSanitizerDynamic", package: "SwiftJSONSanitizer")
  ]
)
```

## Usage

### Basic Pretty-Printing

```swift
import SwiftJSONSanitizer

let malformedJSON = #"{"name": "John", "age": 30, "city": "New York""#
let sanitizedJSON = SwiftJSONSanitizer.sanitize(malformedJSON)
print(sanitizedJSON)
```

Output:

```json
{
  "name": "John",
  "age": 30,
  "city": "New York"
}
```

### Minification

```swift
let minified = SwiftJSONSanitizer.sanitize(prettyJSON, options: .minify)
```

### Custom Formatting

```swift
let customOptions = SwiftJSONSanitizer.Options(
  indentChar: "    ",
  newLineChar: "\n",
  valueSeparationChar: " "
)
let formatted = SwiftJSONSanitizer.sanitize(malformedJSON, options: customOptions)
```

### Failover with `JSONDecoder`

Try decoding the original `Data` directly first, and sanitize only on failure. Using `sanitizeData(_:options:)` avoids converting `Data` to `String` and back:

```swift
import Foundation
import SwiftJSONSanitizer

struct User: Codable {
  let name: String
  let age: Int
  let city: String
}

func decodeUser(from data: Data) throws -> User {
  let decoder = JSONDecoder()

  do {
    return try decoder.decode(User.self, from: data)
  }
  catch {
    guard let sanitizedData = SwiftJSONSanitizer.sanitizeData(data, options: .minify) else {
      throw error
    }
    return try decoder.decode(User.self, from: sanitizedData)
  }
}
```

If you need a `String` from UTF-8 `Data`, call `SwiftJSONSanitizer.sanitize(data, options: .prettyPrint)` (returns `nil` if the input is not valid UTF-8).

## Contributing

Contributions and pull requests are welcome.

## License

This project is licensed under the MIT License. See [LICENSE](LICENSE) for details.
