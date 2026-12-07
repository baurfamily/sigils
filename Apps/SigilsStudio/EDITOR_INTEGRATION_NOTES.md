# Editor Integration Findings

## Dependency

The first native Studio editor slice uses CodeEditorView `0.16.1`.

The package integrated with Swift 6 and macOS 14. It also removed SwiftCrossUI
from the active Studio target and substantially reduced the resolved dependency
graph.

## Sigils integration

The active editor uses:

- `SigilsLanguage.configuration` for baseline CodeEditorView tokenization;
- `SigilsTokenization` for tolerant, incremental semantic ranges;
- `SigilsLanguageService` for document synchronization, semantic tokens,
  diagnostics, completion, and execution messages;
- Studio-owned `StudioDocument`, diagnostic, completion, and execution-line
  models.

The Sigils scanner handles incomplete strings, escaped strings, interpolation,
line and block comments, declarations, operators, and the language's current
integer/decimal literal forms.

## Debug decoration

CodeEditorView's native inline `Message.Category.live` support is sufficient
for the first debugger execution-line requirement. It updates and clears a
visible source-line message without changing the text or cursor selection.

No editor fork or custom gutter was needed for execution-line highlighting.
Breakpoints and clickable gutter controls remain unproven and out of scope for
this slice.

## Validation performed

- Product builds as `sigils-studio`.
- Focused editor integration tests pass.
- Full Studio test suite passes.
- The application launches and remains running through smoke-test startup.

Manual acceptance of typing, Find, clipboard, completion UI, and diagnostics
still requires an interactive macOS review.
