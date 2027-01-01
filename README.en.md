<h1>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="art/mark/logo-dark.svg">
  <img src="art/mark/logo-light.svg" height="96" alt="Sururi">
</picture>
</h1>

Sururi is a Japanese input method for the Mac, with its conversion engine written in [Blood](https://blood-lang.org/).
You can type a sentence that mixes Japanese with English words, names or URLs in one go, without switching between kana and letters.
Speed and lightness come first: a key takes <!-- number:key -->0.08 ms<!-- /number --> (median) even with a million records in its history, and the app is <!-- number:app -->27 MB<!-- /number -->.
What you commit is encrypted and kept as a history on your Mac.
The app never connects to the network.

The name is the Japanese word for slipping through something smoothly.
The menus and settings are in Japanese.

[Try it in the browser](https://hytfjwr.github.io/sururi/en/) · [Install](#install) · [Keys](#keys) · [Measurements](#measurements) · [Design (Japanese)](docs/design.md) · [日本語](README.md)

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/images/still-en-dark.png">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/still-en-light.png">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-en-dark.png">
  <img src="docs/images/demo-en-light.png" width="100%" alt="The keys that are pressed and the text that appears: a sentence with an English word in it, a typing mistake, an address, and at last a sentence that is found in the history and pasted.">
</picture>

## The engine is written in Blood

Conversion, telling English from Japanese, suggestions and the search of the history are all written in [Blood](https://blood-lang.org/), a young language.

- **It touches neither files nor the network.** The engine declares no access at all (`caps: []`), and code that tries does not compile.
- **It runs in the browser too.** The [site](https://hytfjwr.github.io/sururi/en/) runs WebAssembly made from the same source.

## No switching

Japanese is typed on a Mac in Latin letters, which the input method turns into kana and kanji: `kaigi` becomes 会議, “meeting”.
An English word in the middle normally means pressing a key to leave Japanese and another to come back.
Sururi works out from the keys which parts are which.

| You type | You get | Meaning |
| --- | --- | --- |
| `konoapurike-syonhaBlooddekakareteimasu.` | このアプリケーションはBloodで書かれています。 | this application is written in Blood |
| `pullrequestworebyu-site` | Pull Requestをレビューして | review the pull request |
| `kaigihaZoomde15:00karadesu` | 会議はZoomで15:00からです | the meeting is on Zoom from 15:00 |
| `README.mdwonaosita` | README.mdを直した | fixed README.md |
| `siryouhahttps://example.com/kaigiwomite.` | 資料はhttps:<!-- -->//example.com/kaigiを見て。 | for the material, see https://… |

The keys you pressed are always among the choices as plain letters.
Pick them there when a word that can also be read as Japanese, such as `demo` or `node`, comes out as kana.

## Suggestions, and a second look at typos

Suggestions appear while you type, and Tab picks one.
Phrases you use often come first, marked 履歴 (history).

When the keys look like a slip, the corrected word is offered too.
Type `arigaotu` and you will see ありがとう (*arigatou*, “thank you”), marked もしかして (“did you mean”).
Your own reading is never replaced behind your back.

## A history you can search, kept on your Mac

Everything you commit is kept with its date.
Choose 履歴を探す… in the input menu to find a sentence and paste it again: typing `kaigi` finds what you wrote as 会議.

- **It cannot go online.** The app has no permission to use the network, and macOS enforces that.
- **It is encrypted.** The key is wrapped by the Secure Enclave, so the files are useless on another Mac, even together with the key.
- **Some things are never recorded:** password fields, the apps you exclude, and anything by itself that is a number or looks like a password. You can also pause recording from the input menu.
- **You can delete it:** one sentence, a period, or everything. You also choose how much is kept, and for how long.

[The design (in Japanese)](docs/design.md#履歴の保護) explains how the history is protected, and where that protection ends.

## Your own words and snippets

Register a name or a term as a word (単語), and it is used inside sentences too.
A snippet (定型文), such as an address, comes up as soon as you type its short reading.
Add them under 辞書 in the settings, or with 単語を登録… in the input menu.

## Say it another way

Press Shift + Enter while typing, and Sururi lists the same thing in polite Japanese, in English, and as names for use in a program.
The translation of macOS and Apple Intelligence make them on your Mac, so the text does not leave it.
This needs macOS 26 or later, and is off until you switch it on in the settings under 入力 (input), at ほかの言い方 (other ways to say it).

## Measurements

<!-- numbers -->

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/numbers-en-dark.svg">
  <img src="docs/images/numbers-en-light.svg" width="100%" alt="One key takes 0.08 ms (median, with 1,000,000 records in the history), a sliver of one refresh of a 60 Hz screen. The app is 27 MB in size and uses 47.9 MB of memory with 100,000 records.">
</picture>

| What | Result |
| --- | --- |
| Convert a sentence of about 60 characters | 99% within 1.8 ms |
| Search a history of 1,000,000 records | 99% within 16.7 ms |
| From starting up to the first conversion (history of 100,000 records) | 110 ms |
| Memory with a history of 1,000,000 records | 96 MB |
| Of 10,000 sentences written by people, converted without a wrong word | 91.3% |
| After a typing mistake, the right word was among the first three choices | 85% |
| Of sentences with English words in them, every word was told apart correctly | 93.8% |

<!-- /numbers -->

## Install

You need a Mac with Apple silicon and macOS 15 or later.

```sh
brew install --cask hytfjwr/tap/sururi &&
open ~/Library/"Input Methods"/Sururi.app
```

When it is done, a window opens and shows you the rest, from adding Sururi to the input sources on.

`brew upgrade` updates it.
After an update, macOS asks once whether Sururi may use the key to its history.
Enter your login password and choose Always Allow.

### Build it yourself

All you need is Xcode.
The first build fetches the Blood compiler and the dictionary data.

```sh
git clone https://github.com/hytfjwr/sururi.git
cd sururi
make install
```

To try it without installing, run `make try` and type romaji in the terminal.
`make` on its own lists all commands.

### Uninstall

```sh
brew uninstall --cask sururi
```

If you built it yourself, run `make uninstall` instead.
The history and the settings stay.
To delete the history as well, do that first: in the settings under 履歴 (history), choose すべて… (everything) next to 消す (delete).

## Keys

| Key | What it does |
| --- | --- |
| Space | Convert; during a conversion, go to the next choice |
| Enter | Commit |
| Shift + Enter | Offer other ways to say it, if that is switched on |
| Tab, ↓ | Pick from the suggestions that appear while typing |
| 1–9 | While picking, take the choice with that number |
| ←, → | Move the cursor while typing, or go from phrase to phrase in a conversion |
| Shift + ←, → | Make the phrase shorter or longer |
| F6–F10 | Turn into hiragana, katakana, half-width katakana, full-width letters, half-width letters |
| Esc | Undo the conversion; press again to clear what you typed |

Control shortcuts work, such as Control + H to delete a character and Control + J for hiragana.

The history search, the switch for recording and the settings are in the input menu in the menu bar.

## How it works

Everything that touches macOS is Swift and AppKit.
[docs/design.md](docs/design.md) explains the design and each part, in Japanese.

## License

The source of Sururi is under the [MIT License](LICENSE).

The app also contains the following.
The full texts are in `Contents/Resources/Licenses` inside the app.

| What | Used for | License |
| --- | --- | --- |
| Dictionary data and parts of the program of [mozc](https://github.com/google/mozc) | Conversion | [BSD 3-Clause](licenses/mozc.txt), and the terms of the sources of the dictionary, such as IPAdic |
| [SCOWL](http://wordlist.aspell.net/) | English words | The terms in SCOWL’s copyright notice |
| A table made from [Wikidata](https://www.wikidata.org) | Names of people, places, products and others | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| A table made from the sentences of [Tatoeba](https://tatoeba.org) | Words that often go together | [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/) |
| Standard library of [Blood](https://blood-lang.org/) | The engine | MIT, and the terms of what it includes, such as Zstandard |
