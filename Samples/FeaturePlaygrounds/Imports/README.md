# Imports

`import-styles.sigils` demonstrates every import form in one program:

- `&greeting` — imports the `greeting.rune` file beside the program; its
  exported `{:greet}` calls a local helper the importer never sees
- `&shapes` — imports the `shapes/` folder, auto-collecting `circle.rune`
  and `square.rune` into nested tables (`!shapes:circle:area`)
- `&shapes/square =>sq` — imports one file directly under an alias; the
  cache means it shares the copy already loaded through the folder
- `&:stats` — a system import, resolved from the `Grimoire/` directory
  beside the program
- `greeting.rune` and `Grimoire/stats.rune` begin with YAML frontmatter, so
  `bin/sigils runes Samples/FeaturePlaygrounds/Imports` can show their
  author, description, and usage without executing either file

Run it from anywhere; relative imports resolve against the program's file:

```
bin/sigils Samples/FeaturePlaygrounds/Imports/import-styles.sigils
```
