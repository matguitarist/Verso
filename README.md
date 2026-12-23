# Verso

> [Version française](README.fr.md)

Every text of your apps and games in one window, English beside its translation, with suggestions from what you have
already translated. A native Mac app.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/suggestions-dark.webp">
  <img src="docs/screenshots/suggestions.webp" alt="Verso: the texts of two sample projects, and suggestions for one that is not translated yet">
</picture>

- Reads Apple String Catalogs (`.xcstrings`), Android's `strings.xml`, C# tables (`Strings.cs`), and Godot's CSV files and
  `.tres` resources with `english` and `french`, in as many projects as you like.
- Changes only the text you edit: the rest of the file stays the same, byte for byte.
- Suggests your own translations of the same or similar English, from every project.
- Finds French punctuation to correct, placeholders that got lost, and one English text translated in several ways.
- Shows how much of each project is translated, and how much you have verified, line by line.
- Keeps your terms: words always translated the same way, suggested while you type.
- Shows Apple's translation, made on your Mac, and three versions from Claude when you ask (with your own API key).
- Shows the lines of code that use a text, and opens them.
- Finds and replaces across projects, with a preview.
- A `verso` command for scripts and agents: `verso check` exits 1 when a text breaks a rule; `verso mcp` is an MCP server.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/punctuation-dark.webp">
  <img src="docs/screenshots/punctuation.webp" alt="Verso: French punctuation to correct, with a Fix button">
</picture>

[Download the latest version](https://github.com/matguitarist/Verso/releases/latest/download/Verso.dmg) (macOS 26.4 or later,
in English and French). Verso then updates itself.

For the `verso` command, with Verso in Applications:

```sh
mkdir -p ~/.local/bin
ln -sf /Applications/Verso.app/Contents/MacOS/Verso ~/.local/bin/verso     # a folder in your PATH
```

## Build

```sh
./build.sh --open     # installs ~/Applications/Verso.app
swift test
tools/selftest.sh
```

## License

MIT
