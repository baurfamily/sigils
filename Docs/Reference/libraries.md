# Standard libraries

System libraries are imported from the bundled Grimoire:

```sigils
&:collections
&:math
&:numbers
&:console
&:strings
&:regex
&:time
&:process
&:json
&:http
```

Collection and string behavior is implemented in `.rune` source. `numbers`,
`regex`, `time`, and `process` are native modules, while stream-backed `console`
operations use explicitly supported interpreter primitives.

## `json`

| Export | Contract |
| --- | --- |
| `parse` | JSON text → Sigils JSON value; malformed input raises `parse-error` |
| `tryParse` | JSON text → value or `.null` on malformed input |
| `stringify` | supported Sigils value → compact, sorted-key JSON text |

```sigils
&:json

"{\"method\":\"POST\"}" !json:parse
#(method: "POST") !json:stringify
```

`json` is also a fence constructor:

````sigils
```json
{"method":"POST"}
```
````

Attaching a shape creates a template that parses the rendered JSON:

````sigils
```json#<(method:string)
{"method":"{{method}}"}
```
->requestTemplate

requestTemplate#(method: "POST")
````

JSON scalar fragments are accepted, and mapping preserves the complete value
domain: objects to records, arrays to arrays, numbers, strings, booleans, and
null. `stringify` rejects non-string record keys and values unsupported by JSON.

## `process`

| Export | Contract |
| --- | --- |
| `argv` | immutable string array; source name at index 0, then CLI arguments |
| `env` | immutable record mapping environment-variable names to string values |
| `stdoutSupportsANSI` | host capability indicating whether ANSI styling is safe |

```sigils
&:process

process:argv
process:env^@"HOME"
```

Standard-input execution uses `-` as `argv[0]`; embedded interpreters and the
interactive REPL expose an empty array unless the host supplies arguments.
Environment names are dynamic record keys, so lookup uses `^@` with a string
rather than requiring a fixed identifier for each variable.

## `numbers`

| Export | Contract |
| --- | --- |
| `parse` | complete finite decimal string → number or `argument-error` |
| `tryParse` | complete finite decimal string → number or null |
| `randomInt` | `min`, `max` integer options → inclusive random integer |

```sigils
&:numbers
"12.5e2" !numbers:parse
"not a number" !numbers:tryParse
!numbers:randomInt#(min: 1, max: 100)
```

## `console`

| Export | Contract |
| --- | --- |
| `print` | converted top value → standard output with LF |
| `prettyPrint`, `pp` | indented multiline rendering for records and nested records |
| `paint` | input plus `code` option → ANSI SGR-styled text when supported |
| `table` | array of records → inferred header and row-oriented text |
| `prompt` | display value exactly, then read one line from standard input |

```sigils
&:console
"Name? " !console:prompt ->name
name !console:print
| #(name: "Ada", role: "admin") #(name: "Grace", role: "researcher")
|< !console:table
"warning" !console:paint#(code: 31)
```

`pp` and `prettyPrint` remain self-hosted Sigils renderers. When
`process:stdoutSupportsANSI` is true, they color structural punctuation, keys,
strings, numbers/booleans, and null values; otherwise they emit portable text
without escape sequences. `paint` exposes the same capability check for
caller-selected ANSI SGR codes.

`prompt` returns `.null` at EOF. Standard input, output, and error remain
available directly as `stdio://in`, `stdio://out`, and `stdio://err`.

## `time`

| Export | Contract |
| --- | --- |
| `delay` | positive `milliseconds` option → one-shot task completing with null |
| `interval` | positive `milliseconds` option → recurring timer handle |

```sigils
&:time

!time:delay#(milliseconds: 250) ->later
"work can continue" !print
later !
```

An interval is an event source rather than a one-shot task:

```sigils
!time:interval#(milliseconds: 100) ->ticks
ticks !each%{<1
  ->tick
  "tick {{tick}}" !print
}>0

!time:delay#(milliseconds: 500) ->later
later !
ticks !-
```

`!next` returns a task for the next numbered tick, `!completion` returns a
one-shot task that settles when the interval stops, and `!-` is idempotent.
A callback attached directly to either `delay` or `interval` is convenience
syntax for attaching a task continuation or interval `each` callback.

## `bytes`

| Export | Contract |
| --- | --- |
| `fromArray` | array of integer octets (0...255) → immutable bytes |
| `toArray` | bytes → array of integer octets |
| `encodeUTF8` | string → UTF-8 bytes |
| `decodeUTF8` | strict UTF-8 bytes → string |
| `bytes` | string or bytes → bytes, preserving existing byte values |

```sigils
&:bytes

"hé😀" !bytes:encodeUTF8 ->encoded
encoded !bytes:decodeUTF8
```

Bytes are a distinct runtime value and display as bounded lowercase hexadecimal:

```text
<bytes 7: 68 c3 a9 f0 9f 98 80>
```

## `net`

The `net` rune groups transport-specific sub-runes. The first supported
sub-rune is `tcp`.

| Export | Contract |
| --- | --- |
| `tcp:connect` | host and port options → lazy task producing a connected stream |
| `tcp:listen` | host and port options → TCP listener handle |
| listener `accept` | listener → lazy task producing the next connected stream |
| listener `each` | listener + callback → callback for every accepted stream |

```sigils
&:net

!net:tcp:listen#(host: "127.0.0.1", port: 8080) ->listener
listener !accept ->accepted
accepted ! ->stream

stream !readBytes#(max: 4096)
stream !close
listener !-
```

Streams and listeners expose nested `local` and `remote` endpoint records where
applicable. Stream reads (`read`, `readLine`, `readBytes`, and
`readExactlyBytes`) return ordinary cancelable tasks; concrete use resolves
them. `write` accepts either a string or bytes and completes synchronously.

## `http`

| Export | Contract |
| --- | --- |
| `get` | HTTP/HTTPS string or resource → lazy task producing one response record |
| `request` | URL receiver or `url` option plus method/options → reusable request value |
| URL `head`/`options`/`post`/`put`/`patch`/`delete` | concise method-specific request task |
| `RequestMethod` | enum with `get`, `head`, `options`, `post`, `put`, `patch`, and `delete` |

```sigils
&:http

"https://example.com" !http:get ->response
response.status
response.headers
response.body
response.finalURL
```

An immutable request can be configured once and sent repeatedly:

```sigils
http://localhost:8080/orders
  !http:request#(
    method: .post,
    headers: #("Content-Type": "application/json"),
    body: "{}"
  ) ->request

request !send ->first
request !send ->second
```

Method options use enum context:

```sigils
!http:request#(url: http://localhost:8080/orders, method: .post)
```

`HEAD` requests produce an empty response body. Server requests retain the
typed `method` plus the original protocol token in `methodText`.

The result is a task until concrete use resolves it. `requireSuccess` behavior
is intentionally separate from transport: 4xx and 5xx responses remain ordinary
response values. Network failures, invalid UTF-8 responses, and timeouts fail the
task through normal `%`/`$` handling.

### HTTP server

`http:server:listen` creates a self-hosted HTTP/1.1 listener and calls its
attached callback once per completed request:

```sigils
&:http

!http:server:listen#(host: "127.0.0.1", port: 8080)%{<1
  ->request
  #(status: 200, headers: #(), body: request.path)
}>1
```

The exported `http:server:RequestShape` documents and validates the callback
input. It contains:

| Field | Type | Meaning |
| --- | --- | --- |
| `method` | RequestMethod | parsed request method |
| `methodText` | string | original request method token |
| `target` | string | original request target |
| `path` | string | target portion before `?` |
| `query` | string | target portion after `?`, without `?` |
| `version` | string | `HTTP/1.0` or `HTTP/1.1` |
| `headers` | any | lowercased header-name/value record |
| `body` | any | raw request body bytes |
| `text` | any | UTF-8 body text, `.null` for invalid UTF-8, or `""` for an empty body |
| `remote` | any | record containing `address` and `port` |

The `any` fields are deliberately unconstrained at the shape level. Callers
can inspect the contract from the REPL with `/source
http:server:RequestShape`, or test a record with
`request ?#http:server:RequestShape`. Responses are ordinary records with
`status`, `headers`, and `body`.

## `stack`

| Export | Contract |
| --- | --- |
| `clear` | discard the active stack segment and its boundary, if present |
| `clearAll` | discard all values and boundaries from the complete stack |
| `drop` | discard the top value |
| `duplicate` | push a copy of the top value |
| `swap` | exchange the top two values |
| `reverse` | reverse the active segment into the enclosing stack |
| `depth` | push the active segment's value count |
| `wrap` | consume the top value, or `count` values, into one array |
| `peek` | print the top value without consuming it |
| `print` | print the active segment as an array without consuming it |

```sigils
&:stack
1 2 !stack:duplicate
!stack:wrap#(count: 2)
!stack:peek
!stack:dump
```

The interactive REPL preloads `stack`, so programs entered there can use
`!stack:*` without an explicit import. `clear` and `reverse` consume the active
segment's boundary when one exists. `clearAll` is implemented with whole-stack
inspection and shared-stack repetition.

## `collections`

| Export | Contract |
| --- | --- |
| `length` | collection → number |
| `isEmpty` | collection → boolean |
| `reverse` | collection → same-shaped collection |
| `prepend` | collection, value → collection |
| `append` | collection, value → collection |
| `concat` | left, right → collection |
| `sum` | numeric collection → number |
| `product` | numeric collection → number |
| `min` | numeric collection → number or null when empty |
| `max` | numeric collection → number or null when empty |
| `range` | start, end → half-open numeric array |
| `tuples` | array → fixed-width tuple array; `size` defaults to 2 |
| `zip` | array of two-element `(key, value)` tuples → record |
| `map%transform<1>1` | collection → transformed collection |
| `filter%predicate<1>1` | collection → matching collection |
| `first%predicate<1>1` | collection → first matching value, or null |
| `all%predicate<1>1` | collection → boolean |
| `any%predicate<1>1` | collection → boolean |

```sigils
| 1 2 3 4 |< !collections:map%{<1 2 * }>1
| "name" "Ada" "role" "admin" |<
  !collections:tuples
  !collections:zip
```

## `math`

| Export | Notes |
| --- | --- |
| `pi` | zero-input function returning π |
| `e` | zero-input function returning e |
| `abs` | numeric absolute value |
| `sign` | `-1`, `0`, or `1` |
| `square`, `cube` | powers |
| `min2`, `max2` | two-number comparison |
| `clamp` | value, lower, upper |
| `sum`, `product` | delegates to collections |
| `mean` | numeric collection mean |
| `factorial` | bounded recursive factorial |
| `sqrt` | Newton iteration; negative input returns null |
| `hypot` | two-dimensional hypotenuse |
| `dot3` | fixed three-element vector dot product |

Constants are callable functions for now:

```sigils
!math:pi
```

## `strings`

All indexing and length behavior is grapheme-aware.

| Export | Contract |
| --- | --- |
| `length` | string → grapheme count |
| `isEmpty` | string → boolean |
| `reverse` | string → reversed string |
| `join` | array of strings, separator → string |
| `startsWith` | source, prefix → boolean |
| `endsWith` | source, suffix → boolean |
| `contains` | source, needle → boolean |
| `index` | source, needle → first index or null |
| `lastIndex` | source, needle → last index or null |
| `indexes` | source, needle → array of all overlapping starts |
| `repeat` | source, whole nonnegative count → string |
| `split` | source, separator, optional positive `max` → string array |
| `trim` | string → string without surrounding Unicode whitespace |
| `lowercase` | string → Unicode-lowercased string |
| `slice` | source, start, signed width → string |

```sigils
"é" !strings:length
| "one" "two" |< "-" !strings:join
"hello" "ell" !strings:contains
"hello" "l" !strings:indexes
"-" 4 !strings:repeat
"a-b-c" "-" !strings:split
"hello" 1 3 !strings:slice
```

Search positions, split fields, and slices respect grapheme boundaries. Empty
needles match at every boundary, and split preserves empty leading/internal/trailing
fields. An empty separator decomposes the source into grapheme strings.

## `regex`

`/pattern/flags` constructs an opaque, reusable regex value. Patterns may also
be supplied as strings, and `compile` validates one before reuse.

| Export | Contract |
| --- | --- |
| `compile` | pattern string → compiled regex |
| `isMatch` | source, pattern → boolean |
| `firstMatch` | source, pattern → match record or null |
| `matches` | source, pattern → array of non-overlapping match records |
| `split` | source, pattern → string array |
| `replace` | source, pattern, template → first-match replacement |
| `replaceAll` | source, pattern, template → all-match replacement |

```sigils
&:regex

"POST /users/42" /^([A-Z]+) \/users\/(\d+)$/ !regex:firstMatch
"Ada, Lin, Grace" /,\s*/ !regex:split
"Ada 7; Lin 8" /(?<name>\w+) (\d)/ "${name}=$2" !regex:replaceAll
```

Flags are `i` (case-insensitive), `m` (multiline anchors), `s` (dot-all), and
`x` (extended whitespace/comments). Unicode behavior is always enabled.
With `x`, the literal may span lines and `#` starts a comment that continues to
the end of that pattern line. Escape significant spaces, `#`, and `/` with a
backslash.

```sigils
"GET /users/42" /
  ^ (?<method>GET|POST)  # HTTP method
  \s+
  (?<path>\/\S+)        # request path
  $
/x !regex:firstMatch
```

Match records contain `text`, `start`, `end`, `captures`, and `named`.
`start` and exclusive `end` are extended-grapheme offsets. Unmatched optional
captures are null, and `firstMatch` returns null when there is no match.

Replacement templates use `$0` for the complete match, `$1` through `$99` for
numbered captures, `${name}` for named captures, and `$$` for a literal dollar
sign. An unmatched capture expands to empty text.

## Discovery and testing

```sh
sigils runes
sigils spec Sources/Sigils/Resources/Grimoire
sigils spec Sources/Sigils/Resources/Grimoire/strings.rune
```

An explicit `.rune` spec path resolves to sibling `name.spec.yml`.
