# Sigils

Sigils is a symbol-oriented, stack-based language implemented in Swift. Programs
are evaluated left to right with postfix arithmetic, calls, and expressive
stack, collection, function, and control-flow operators.

The repository includes a command-line interpreter, a native macOS Studio
workspace, executable language specifications, and a collection of sample
programs.

## Quick start

Sigils requires Swift 6 or newer. Build once, then use the tracked launcher in
`bin/`:

```sh
swift build
bin/sigils repl
```

Run a source file directly:

```sh
bin/sigils Samples/Interactive/number-guess.sigils
```

The CLI also accepts standard input and includes commands for libraries and
specifications. See [CLI.md](CLI.md) for the complete command and session
reference.

## A small example

This number-guessing game uses imports, bindings, repetition, comparisons,
console prompts, and numeric parsing:

```sigils
&:console
&:numbers

!numbers:randomInt#(min: 1, max: 100) ->secret
0 ->guess
0 ->rounds

"Guess a number from 1 to 100." !console:print

(* ?[guess <> secret]
  "Your guess: " !console:prompt !numbers:parse ->guess
  rounds 1 + ->rounds

  (? [guess < secret] "Too low." !console:print)
  (? [guess > secret] "Too high." !console:print)
)

"You got it in {{rounds}} rounds!" !console:print
```

- `&:console` and `&:numbers` import system libraries.
- `->secret`, `->guess`, and `->rounds` consume stack values into bindings.
- `(* ... )` repeats until the loop test is false.
- `!console:prompt` prints without a newline and returns one input line.
- `!numbers:parse` converts that line to a number.
- `{{rounds}}` interpolates a binding into the final message.

Run the complete sample with:

```sh
bin/sigils Samples/Interactive/number-guess.sigils
```

Or explore the other programs in [Samples](Samples).

## Studio

[Sigils Studio](Studio.md) is the native macOS 14+ editor, runner, and debugger
for Sigils projects:

```sh
Apps/SigilsStudio/build-app.sh
open "bin/Sigils Studio.app"
```

## Learn the language

- [Tutorial](Docs/Tutorial/README.md) — a paced walkthrough of the language
- [Create an App](Docs/CreateAnApp/README.md) — build complete projects step by step
- [Quick reference](Docs/Reference/README.md) — compact syntax and behavior
- [Sigil glossary](Docs/Reference/sigils.md) — attachment and symbol mnemonics
- [Standard libraries](Docs/Reference/libraries.md) — bundled library exports
- [Executable specifications](Spec/README.md) — authoritative behavior cases
- [Samples](Samples/README.md) — runnable programs by topic

## Develop and test

```sh
bin/sigils spec
swift test
```

See [TESTING.md](TESTING.md) for test commands, YAML case format, confidence
rules, and development conventions.
