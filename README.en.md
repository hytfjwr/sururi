<h1>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="art/mark/logo-dark.svg">
  <img src="art/mark/logo-light.svg" height="96" alt="Sururi">
</picture>
</h1>

Sururi is a Japanese input method for the Mac.
You can type a sentence that mixes Japanese with English words, names or URLs in one go, without switching between kana and letters.
Speed and lightness come first: a key takes 0.1 ms (median) even with a million records in its history, and the app is 21 MB.
What you commit is encrypted and kept as a history on your Mac.
The app never connects to the network.

The name is the Japanese word for slipping through something smoothly.
The menus and settings are in Japanese.

[Install](#install) · [Keys](#keys) · [Measurements](#measurements) · [Design (Japanese)](docs/design.md) · [日本語](README.md)

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/images/still-en-dark.png">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/still-en-light.png">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-en-dark.png">
  <img src="docs/images/demo-en-light.png" width="100%" alt="The keys that are pressed and the text that appears: a sentence with an English word in it, a typing mistake, an address, and at last a sentence that is found in the history and pasted.">
</picture>

<sub>This is not a screen recording. A fixed script of keys went through the real engine and the real views, which were drawn after each key, with a plain colour behind the windows instead of the system’s blur. The history is made up, and so is the typing speed. `make demo` draws it again.</sub>

## No switching

Japanese is typed on a Mac in Latin letters, which the input method turns into kana and kanji: `kaigi` becomes 会議, “meeting”.
An English word in the middle normally means pressing a key to leave Japanese and another to come back.
Sururi works out from the keys which parts are which.

| You type | You get | Meaning |
| --- | --- | --- |
| `konoapurike-syonharustdekaite` | このアプリケーションはRustで書いて | write this application in Rust |
| `pullrequestworebyu-site` | Pull Requestをレビューして | review the pull request |
| `kaigihaZoomde15:00karadesu` | 会議はZoomで15:00からです | the meeting is on Zoom from 15:00 |
| `README.mdwonaosita` | README.mdを直した | fixed README.md |
| `siryouhahttps://example.com/kaigiwomite.` | 資料はhttps:<!-- -->//example.com/kaigiを見て。 | for the material, see https://… |

Some English words, such as `demo` and `node`, are also valid Japanese syllables, and Sururi can take them the wrong way.
The plain letters are always among the choices, so you can still pick them.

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
- **Some things are never recorded:** passwords, and anything typed in the apps you exclude. You can also pause recording from the input menu.
- **You can delete it:** one sentence, a period, or everything. You also choose how much is kept, and for how long.

It cannot fully protect you from other programs that run under your own account, because the history has to be readable in memory while Sururi is working.

## Measurements

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/numbers-en-dark.svg">
  <img src="docs/images/numbers-en-light.svg" width="100%" alt="Bar chart of nine measurements of speed and size, each as a share of its goal. All took less than 80 percent of it. The values are in the tables below.">
</picture>

The goals are the project’s own.
Measured on 28 December 2026 on a MacBook Pro (M4 Pro, 48 GB of memory, macOS 27.3), at commit `1a6c758`.

How often it gets things right:

<!-- numbers:accuracy -->

| What | Goal | Result |
| --- | --- | --- |
| Of mozc's own examples that mozc converts, converted the same way | at least 80% | 95.7% |
| Of 10,000 sentences written by people (Tatoeba, not used to make the tables of the dictionary), converted without a wrong word | none | 91.2% |
| After a mistake, the right word was among the first three | at least 80% | 85.4% |
| Mixed sentences told apart correctly as a whole | at least 90% | 93.3% |
| English words placed in Japanese sentences stayed in letters | at least 95% | 99.4% |
| Japanese that wrongly turned into letters | at most 0.5% | 0.1% |

<!-- /numbers:accuracy -->

### Where it falls short, and what was not measured

- After about 200 characters without a commit, a key takes 2.9 ms (median), and 99% take up to 5.4 ms.
- English words that can also be read as kana, such as `demo` and `node`, are taken as intended in only 73 to 76% of cases.
- The goal for the processor while nobody types is 0%, and it uses 0.03%.
- The mixed sentences were written by language models. How well it does on what people really type has not been measured.

<details>
<summary>All numbers for speed and size</summary>

<!-- numbers:speed -->

| What | Goal | Result |
| --- | --- | --- |
| One key, history of 1,000,000 | median 1 ms, 99% within 5 ms | median 0.10 ms, 99% within 0.42 ms |
| One key, no history | median 1 ms, 99% within 5 ms | median 0.05 ms, 99% within 0.23 ms |
| One key until the text in the app has changed (the window of choices is drawn after that), history of 100,000 | none | median 0.25 ms, 99% within 1.58 ms |
| Converting 20 characters | 99% within 5 ms | 99% within 0.35 ms |
| Converting about 60 characters | 99% within 15 ms | 99% within 1.68 ms |
| Suggestions from a history of 1,000,000 | 99% within 1 ms | 99% within 0.007 ms |
| Searching the text of 1,000,000 | 99% within 50 ms | 99% within 16.7 ms |
| Start to first conversion, history of 100,000 | at most 200 ms | 98 ms |

<!-- /numbers:speed -->

<!-- numbers:size -->

| What | Goal | Result |
| --- | --- | --- |
| Memory, history of 100,000 | at most 40 MB | 30.1 MB |
| Memory, history of 1,000,000 | at most 100 MB | 74.8 MB |
| Size of the app | at most 50 MB | 21 MB |
| Processor while nobody types | 0% | 0.03% |

<!-- /numbers:size -->

</details>

To measure on your own Mac:

```sh
make measure RECORDS=100000   # speed and memory, with a history of this size
make quality                  # conversion, corrections and English words
```

## Install

You need a Mac with Apple silicon, macOS 15 or later, and Xcode to build it.
The first build fetches the Blood compiler and the dictionary data.

```sh
git clone https://github.com/hytfjwr/sururi.git
cd sururi
make install
```

The first time, add it as an input source:

1. Open System Settings, go to Keyboard, and click Edit… next to Input Sources.
2. Click +, and choose Sururi (するり) under Japanese.

If it is not in the list, log out and in again.

To try it without installing, run `make try` and type romaji in the terminal.
`make` on its own lists all commands.

### Uninstall

```sh
make uninstall
```

The history and the settings stay.
To delete the history as well, do that first: in the settings under 履歴 (history), choose すべて… (everything) next to 削除 (delete).

## Keys

| Key | What it does |
| --- | --- |
| Space | Convert; during a conversion, go to the next choice |
| Enter | Commit |
| Tab, ↓ | Pick from the suggestions that appear while typing |
| 1–9 | While picking, take the choice with that number |
| ←, → | Move the cursor while typing, or go from phrase to phrase in a conversion |
| Shift + ←, → | Make the phrase shorter or longer |
| F6–F10 | Turn into hiragana, katakana, half-width katakana, full-width letters, half-width letters |
| Esc | Undo the conversion; press again to clear what you typed |

The keys you pressed are always among the choices as plain letters.
Control shortcuts work too, such as Control + H to delete a character and Control + J for hiragana.

The history search, the switch for recording and the settings are in the input menu in the menu bar.

## How it works

The conversion engine is written in [Blood](https://blood-lang.org/); everything that touches macOS is Swift and AppKit.
[docs/design.md](docs/design.md) explains the design and each part, in Japanese.

## License

The source of Sururi is under the [MIT License](LICENSE).
The code that lists and filters candidates and reads the dictionary tables is based on mozc, and is also subject to mozc’s [BSD 3-Clause License](licenses/mozc.txt).
Each of those files says so at the top.

The app also contains the following.
The full texts are in `Contents/Resources/Licenses` inside the app.

| What | Used for | License |
| --- | --- | --- |
| Dictionary data of [mozc](https://github.com/google/mozc) | Conversion | BSD 3-Clause, and the terms of its sources such as IPAdic |
| [SCOWL](http://wordlist.aspell.net/) | English words | The terms in SCOWL’s copyright notice |
| A table made from the sentences of [Tatoeba](https://tatoeba.org) | Words that often go together | [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/) |
| Standard library of [Blood](https://blood-lang.org/) | The engine | MIT, and the terms of what it includes, such as Zstandard |
