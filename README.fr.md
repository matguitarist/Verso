# Verso

> [English version](README.md)

Tous les textes de vos apps et de vos jeux dans une seule fenêtre, l’anglais à côté de sa traduction, avec des
suggestions tirées de ce que vous avez déjà traduit. Une app Mac native.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/suggestions-dark-fr.png">
  <img src="docs/screenshots/suggestions-fr.png" alt="Verso : les textes de deux projets d’exemple, et des suggestions pour un texte à traduire">
</picture>

- Lit les catalogues de textes d’Apple (`.xcstrings`), les `strings.xml` d’Android, les tables C# (`Strings.cs`), les CSV de
  Godot et ses ressources `.tres` avec `english` et `french`, dans autant de projets que vous voulez.
- Ne change que le texte modifié : le reste du fichier reste identique, à l’octet près.
- Propose vos propres traductions du même anglais, ou d’un anglais proche, de tous vos projets.
- Trouve la ponctuation française à corriger, les variables perdues et l’anglais traduit de plusieurs façons.
- Garde vos termes : des mots toujours traduits de la même façon, proposés pendant la saisie.
- Montre la traduction d’Apple, faite sur votre Mac, et trois versions de Claude quand vous le demandez (avec votre clé API).
- Montre les lignes de code qui utilisent un texte, et les ouvre.
- Recherche et remplace dans tous les projets, avec un aperçu.
- Une commande `verso` pour les scripts et les agents : `verso check` renvoie 1 quand un texte enfreint une règle ; `verso mcp` est un serveur MCP.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/punctuation-dark-fr.png">
  <img src="docs/screenshots/punctuation-fr.png" alt="Verso : la ponctuation française à corriger, avec un bouton Corriger">
</picture>

[Télécharger la dernière version](https://github.com/matguitarist/Verso/releases/latest/download/Verso.dmg) (macOS 26.4 ou
ultérieur, en français et en anglais). Verso se met ensuite à jour tout seul.

Pour la commande `verso`, avec Verso dans Applications :

```sh
mkdir -p ~/.local/bin
ln -sf /Applications/Verso.app/Contents/MacOS/Verso ~/.local/bin/verso     # un dossier de votre PATH
```

## Compiler

```sh
./build.sh --open     # installe ~/Applications/Verso.app
swift test
tools/selftest.sh
```

## Licence

MIT
