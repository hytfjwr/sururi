<h1>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="art/mark/logo-dark.svg">
  <img src="art/mark/logo-light.svg" height="96" alt="Sururi（するり）">
</picture>
</h1>

Mac 専用の日本語入力です。
英単語や URL が混ざった文も、日本語と英字を切り替えずに続けて打てます。
速さと軽さを最優先にしていて、1 打鍵の処理は履歴が 100 万件あっても中央値で 0.1 ミリ秒、アプリの大きさは 21 MB です。
確定した文は暗号化し、履歴として Mac の中に保存します。
外部との通信はありません。

[入れ方](#入れ方) ・ [キーの操作](#キーの操作) ・ [計測の結果](#計測の結果) ・ [設計](docs/design.md) ・ [English](README.en.md)

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/images/still-ja-dark.png">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/still-ja-light.png">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-ja-dark.png">
  <img src="docs/images/demo-ja-light.png" width="100%" alt="打ったキーと、画面に出る文。英単語の混ざった文、打ち間違い、アドレスを続けて打ち、最後に履歴から文を探して貼り付ける。">
</picture>

## 切り替えずに打てる

打ったキーの並びから、どこが英単語でどこが日本語かを見分けます。
製品名、人名、アドレス、ファイル名は、そのまま英字で残ります。

| 打つキー | 変換した文 |
| --- | --- |
| `konoapurike-syonharustdekaite` | このアプリケーションはRustで書いて |
| `pullrequestworebyu-site` | Pull Requestをレビューして |
| `kaigihaZoomde15:00karadesu` | 会議はZoomで15:00からです |
| `README.mdwonaosita` | README.mdを直した |
| `siryouhahttps://example.com/kaigiwomite.` | 資料はhttps:<!-- -->//example.com/kaigiを見て。 |

`demo` や `node` のように、かなとしても読める英単語は取り違えることがあります。
その場合も、打ったキーそのままの英字が候補に並ぶので、そこから選べます。

## 候補が先に出る

打っている途中から候補が出て、Tab で選べます。
自分がよく使う言い回しほど先に並び、履歴から出た候補には「履歴」の印が付きます。

打ち間違いにも気づきます。
`arigaotu` と打つと、「ありがとう」に「もしかして」の印を付けて並べます。
打ったとおりの読みを勝手に書き換えることはありません。

## 前に打った文を探せる

確定した文は日時と一緒に残り、メニューバーの入力メニューにある「履歴を探す…」から探して貼り付けられます。
`kaigi` とローマ字で打てば、「会議」と書いた文が見つかります。

打った内容を守るために、次のようにしています。

- **通信できない。** アプリは通信の権限を持たないので、送ろうとしても macOS が止めます。
- **ファイルは暗号化する。** 鍵は Secure Enclave で包んであり、ファイルと鍵をほかの Mac に写しても開けません。
- **残さない場面がある。** パスワード欄と、設定で指定したアプリでは記録しません。入力メニューから記録を止めることもできます。
- **消せる。** 1 文ずつでも、期間を選んでも、すべてでも消せます。残す件数と期間も選べます。

ただし、ログイン中のあなたの権限で動くほかのプログラムからは、守りきれません。
変換に使うため、動いている間は履歴の中身がメモリにあるからです。
詳しくは[設計の「履歴の保護」](docs/design.md#履歴の保護)に書いています。

## 計測の結果

<!-- numbers:speed -->

| 速さ | |
| --- | --- |
| 1 打鍵、履歴 100 万件 | 中央値 0.10 ms、99% が 0.42 ms 以内 |
| 1 打鍵、履歴なし | 中央値 0.05 ms、99% が 0.23 ms 以内 |
| 1 打鍵、アプリの文字が変わるまで（候補の窓はそのあとに描く）、履歴 10 万件 | 中央値 0.25 ms、99% が 1.58 ms 以内 |
| 20 文字の変換 | 99% が 0.35 ms 以内 |
| 約 60 文字の変換 | 99% が 1.68 ms 以内 |
| 履歴 100 万件から候補を探す | 99% が 0.007 ms 以内 |
| 履歴 100 万件の文を検索する | 99% が 16.7 ms 以内 |
| 起動から最初の変換まで、履歴 10 万件 | 98 ms |

<!-- /numbers:speed -->

<!-- numbers:size -->

| 軽さ | |
| --- | --- |
| メモリ、履歴 10 万件 | 30.1 MB |
| メモリ、履歴 100 万件 | 74.8 MB |
| アプリの大きさ | 21 MB |
| 打っていない間の CPU | 0.03% |

<!-- /numbers:size -->

<!-- numbers:accuracy -->

| 正しさ | |
| --- | --- |
| mozc が自分で変換できる mozc の例文を、同じように変換できた | 95.7% |
| 人が書いた例文（Tatoeba の 1 万文、辞書の表を作るのに使っていないもの）を、語を取り違えずに変換できた | 91.2% |
| 打ち間違いに対して、正しい語が 3 番目までに出た | 85.4% |
| 英単語の混ざった文を、文全体で正しく見分けた | 93.3% |
| 日本語の文に入れた英単語を、英字のまま残せた | 99.4% |
| 日本語が誤って英字になった | 0.1% |

<!-- /numbers:accuracy -->

## 入れ方

macOS 15 以降の、Apple シリコンの Mac で動きます。
作るのに必要なのは Xcode だけです。
Blood のコンパイラと辞書のデータは、最初に作るときに取り込みます。

```sh
git clone https://github.com/hytfjwr/sururi.git
cd sururi
make install
```

はじめて入れたときは、入力ソースに追加します。

1. システム設定の「キーボード」を開き、入力ソースの「編集…」を押す。
2. 「＋」を押し、「日本語」から「するり」を選ぶ。

一覧に出ないときは、ログアウトして入り直してください。

入れずに試すときは `make try` を使います。
ターミナルでローマ字を打つと、候補と変換の結果が出ます。
`make` だけを実行すると、使えるコマンドの一覧が出ます。

### 取り除く

```sh
make uninstall
```

取り除いても、履歴と設定は残ります。
履歴も消したいときは、取り除く前に、設定の「履歴」にある「削除」の「すべて…」を選んでください。

## キーの操作

| キー | 動き |
| --- | --- |
| スペース | 変換する。変換中は次の候補へ進む |
| Enter | 確定する |
| Tab、↓ | 打っている途中に出た候補から選ぶ |
| 1〜9 | 選んでいる途中に、その番号の候補を選ぶ |
| ←、→ | 入力中はカーソルを、変換中は文節を移る |
| Shift + ←、→ | 文節を縮める、伸ばす |
| F6〜F10 | ひらがな、全角カタカナ、半角カタカナ、全角英数、半角英数にする |
| Esc | 変換を取り消す。もう一度押すと、打った文字を消す |

候補の一覧には、打ったキーそのものも半角の英字で並びます。
Control を使う割り当て（Control + H で 1 文字消す、Control + J でひらがなにする、など）も使えます。

履歴を探す窓、記録の一時停止、設定は、メニューバーの入力メニューから開きます。

## 仕組み

変換エンジンは [Blood](https://blood-lang.org/)、macOS とのやり取りと画面は Swift と AppKit で書いています。
設計の方針と、それぞれの部分がどう動くかは [docs/design.md](docs/design.md) にあります。

## ライセンス

Sururi のソースは [MIT License](LICENSE) です。

アプリには次のものも含まれます。
ライセンスの全文は、アプリの `Contents/Resources/Licenses` にあります。

| 含まれるもの | 使いみち | ライセンス |
| --- | --- | --- |
| [mozc](https://github.com/google/mozc) の辞書データと、プログラムの一部 | 変換 | [BSD 3-Clause](licenses/mozc.txt) と、辞書のもとになった IPAdic などの条件 |
| [SCOWL](http://wordlist.aspell.net/) | 英単語の表 | SCOWL の著作権表示にある条件 |
| [Tatoeba](https://tatoeba.org) の例文から作った表 | よく一緒に使われる語 | [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/) |
| [Blood](https://blood-lang.org/) の標準ライブラリ | エンジン | MIT と、含まれる Zstandard などの条件 |
