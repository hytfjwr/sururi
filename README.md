<h1>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="art/mark/logo-dark.svg">
  <img src="art/mark/logo-light.svg" height="96" alt="Sururi（するり）">
</picture>
</h1>

変換エンジンを [Blood](https://blood-lang.org/) で書いた、Mac 専用の日本語入力です。
英単語や URL が混ざった文も、日本語と英字を切り替えずに続けて打てます。
速さと軽さを最優先にしていて、1 打鍵の処理は履歴が 100 万件あっても中央値で <!-- number:key -->0.08 ミリ秒<!-- /number -->、アプリの大きさは <!-- number:app -->27 MB<!-- /number --> です。
確定した文は暗号化し、履歴として Mac の中に保存します。
外部との通信はありません。

[ブラウザで試す](https://hytfjwr.github.io/sururi/) ・ [入れ方](#入れ方) ・ [キーの操作](#キーの操作) ・ [計測の結果](#計測の結果) ・ [設計](docs/design.md) ・ [English](README.en.md)

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/images/still-ja-dark.png">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/still-ja-light.png">
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-ja-dark.png">
  <img src="docs/images/demo-ja-light.png" width="100%" alt="打ったキーと、画面に出る文。英単語の混ざった文、打ち間違い、アドレスを続けて打ち、最後に履歴から文を探して貼り付ける。">
</picture>

## 変換エンジンは Blood 製

かな漢字変換、英単語の見分け、予測、履歴の検索は、すべて [Blood](https://blood-lang.org/) という新しい言語で書いています。

- **ファイルにも通信にも触れない。** エンジンは、使う権限を 1 つも宣言していません（`caps: []`）。触ろうとすると、コンパイルが通りません。
- **ブラウザでも動く。** [サイト](https://hytfjwr.github.io/sururi/)では、同じソースから作った WebAssembly が動いています。

## 切り替えずに打てる

打ったキーの並びから、どこが英単語でどこが日本語かを見分けます。
製品名、人名、アドレス、ファイル名は、そのまま英字で残ります。

| 打つキー | 変換した文 |
| --- | --- |
| `konoapurike-syonhaBlooddekakareteimasu.` | このアプリケーションはBloodで書かれています。 |
| `pullrequestworebyu-site` | Pull Requestをレビューして |
| `kaigihaZoomde15:00karadesu` | 会議はZoomで15:00からです |
| `README.mdwonaosita` | README.mdを直した |
| `siryouhahttps://example.com/kaigiwomite.` | 資料はhttps:<!-- -->//example.com/kaigiを見て。 |

候補の一覧には、打ったキーそのままの英字も並びます。
`demo` や `node` のように、かなとしても読める英単語がかなになったときは、そこから選べます。

## 候補が先に出る

打っている途中から候補が出て、Tab で選べます。
自分がよく使う言い回しほど先に並び、履歴から出た候補には「履歴」の印が付きます。

打ち間違いにも気づきます。
`arigaotu` と打つと、「ありがとう」に「もしかして」の印を付けて並べます。
打ったとおりの読みを勝手に書き換えることはありません。

## 前に打った文を探せる

確定した文は日時と一緒に残り、メニューバーの入力メニューにある「履歴を探す…」から探して貼り付けられます。
`kaigi` とローマ字で打てば、「会議」と書いた文が見つかります。

- **通信できない。** アプリは通信の権限を持たないので、送ろうとしても macOS が止めます。
- **ファイルは暗号化する。** 鍵は Secure Enclave で包んであり、ファイルと鍵をほかの Mac に写しても開けません。
- **残さないものがある。** パスワード欄と、設定で指定したアプリでは記録しません。番号や、パスワードに見える文字列も、それだけでは残しません。入力メニューから記録を止めることもできます。
- **消せる。** 1 文ずつでも、期間を選んでも、すべてでも消せます。残す件数と期間も選べます。

履歴を守る仕組みと、守りきれない場合は、[設計の「履歴の保護」](docs/design.md#履歴の保護)に書いています。

## 自分の言葉と定型文を登録できる

名前や用語を「単語」として登録すると、文の中でも変換に使われます。
住所やメールアドレスのような「定型文」は、短い読みを打つだけで候補に出ます。
設定の「辞書」か、入力メニューの「単語を登録…」から登録します。

## ほかの言い方に変えられる

打っている途中で Shift + Enter を押すと、丁寧な言い方、英語、プログラムで使う名前が並びます。
macOS の翻訳と Apple Intelligence が Mac の中で作り、文は外に出ません。
macOS 26 以降で、設定の「入力」からオンにすると使えます。

## 計測の結果

<!-- numbers -->

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/numbers-ja-dark.svg">
  <img src="docs/images/numbers-ja-light.svg" width="100%" alt="1 打鍵の処理は、履歴が 100 万件あるときの中央値で 0.08 ms。60 Hz の画面が 1 回書き換わる時間の、ごく一部にあたる。アプリの大きさは 27 MB。メモリは、履歴が 10 万件のとき 47.9 MB。">
</picture>

| 測ったもの | 結果 |
| --- | --- |
| 約 60 文字の文を変換する | 99% が 1.8 ms 以内 |
| 履歴 100 万件から文を探す | 99% が 16.7 ms 以内 |
| 起動してから最初の変換が出るまで（履歴 10 万件） | 110 ms |
| メモリ（履歴 100 万件） | 96 MB |
| 人が書いた 1 万の文のうち、違う語が混ざらずに変換できた文 | 91.3% |
| 打ち間違えたとき、正しい語が候補の 3 番目までに出た割合 | 85% |
| 英単語の混ざった文のうち、日本語と英語をすべて正しく見分けた文 | 93.8% |

<!-- /numbers -->

## 入れ方

macOS 15 以降の、Apple シリコンの Mac で動きます。

```sh
brew install --cask hytfjwr/tap/sururi &&
open ~/Library/"Input Methods"/Sururi.app
```

入れ終わると、案内の画面が開きます。
入力ソースに追加するところから、そこで案内します。

更新は `brew upgrade` です。
更新したあとに一度、履歴の鍵を使ってよいかを macOS が尋ねます。
ログインのパスワードを入れて、「常に許可」を選んでください。

### ソースから作る

作るのに必要なのは Xcode だけです。
Blood のコンパイラと辞書のデータは、最初に作るときに取り込みます。

```sh
git clone https://github.com/hytfjwr/sururi.git
cd sururi
make install
```

入れずに試すときは `make try` を使います。
ターミナルでローマ字を打つと、候補と変換の結果が出ます。
`make` だけを実行すると、使えるコマンドの一覧が出ます。

### 取り除く

```sh
brew uninstall --cask sururi
```

ソースから作って入れたときは、`make uninstall` で取り除きます。
取り除いても、履歴と設定は残ります。
履歴も消したいときは、取り除く前に、設定の「履歴」にある「消す」の「すべて…」を選んでください。

## キーの操作

| キー | 動き |
| --- | --- |
| スペース | 変換する。変換中は次の候補へ進む |
| Enter | 確定する |
| Shift + Enter | ほかの言い方を出す（設定でオンにしたとき） |
| Tab、↓ | 打っている途中に出た候補から選ぶ |
| 1〜9 | 選んでいる途中に、その番号の候補を選ぶ |
| ←、→ | 入力中はカーソルを、変換中は文節を移る |
| Shift + ←、→ | 文節を縮める、伸ばす |
| F6〜F10 | ひらがな、全角カタカナ、半角カタカナ、全角英数、半角英数にする |
| Esc | 変換を取り消す。もう一度押すと、打った文字を消す |

Control を使う割り当て（Control + H で 1 文字消す、Control + J でひらがなにする、など）も使えます。

履歴を探す窓、記録の一時停止、設定は、メニューバーの入力メニューから開きます。

## 仕組み

macOS とのやり取りと画面は、Swift と AppKit で書いています。
設計の方針と、それぞれの部分がどう動くかは [docs/design.md](docs/design.md) にあります。

## ライセンス

Sururi のソースは [MIT License](LICENSE) です。

アプリには次のものも含まれます。
ライセンスの全文は、アプリの `Contents/Resources/Licenses` にあります。

| 含まれるもの | 使いみち | ライセンス |
| --- | --- | --- |
| [mozc](https://github.com/google/mozc) の辞書データと、プログラムの一部 | 変換 | [BSD 3-Clause](licenses/mozc.txt) と、辞書のもとになった IPAdic などの条件 |
| [SCOWL](http://wordlist.aspell.net/) | 英単語の表 | SCOWL の著作権表示にある条件 |
| [Wikidata](https://www.wikidata.org) から作った表 | 人、土地、製品などの名前 | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/deed.ja) |
| [Tatoeba](https://tatoeba.org) の例文から作った表 | よく一緒に使われる語 | [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/) |
| [Blood](https://blood-lang.org/) の標準ライブラリ | エンジン | MIT と、含まれる Zstandard などの条件 |
