# Verso

> [Version française](README.fr.md)

Every text of your apps and games in one window, English beside its translation, with suggestions from what you have
already translated. A native Mac app.

- Reads Apple String Catalogs (`.xcstrings`), Android's `strings.xml`, C# tables (`Strings.cs`), and Godot's CSV files and
  `.tres` resources with `english` and `french`, in as many projects as you like.
- Changes only the text you edit: the rest of the file stays the same, byte for byte.
- Suggests your own translations of the same or similar English, from every project.
- Finds French punctuation to correct, placeholders that got lost, and one English text translated in several ways.
- Keeps your terms: words always translated the same way, suggested while you type.
- Shows Apple's translation, made on your Mac, and three versions from Claude when you ask (with your own API key).
- Finds and replaces across projects, with a preview.

macOS 26.4 or later. English and French.

## Build

```sh
./build.sh --open     # installs ~/Applications/Verso.app
swift test
tools/selftest.sh
```

## License

MIT
