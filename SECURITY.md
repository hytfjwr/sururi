# セキュリティ

*[English below](#security)*

## 弱点の知らせ方

Sururi の弱点を見つけたら、公開の Issue には書かず、[GitHub の非公開の報告](https://github.com/hytfjwr/sururi/security/advisories/new)から知らせてください。
リポジトリの「Security」タブにある「Report a vulnerability」からも開けます。
内容を読めるのは、報告した人とリポジトリの管理者だけです。

次のことが分かると、早く確かめられます。

- 何が起きるか
- どうすると起きるか
- macOS の版と、Sururi の版またはコミット

実際に打った文、履歴のファイル、パスワードは送らないでください。
再現には作った文を使ってください。

返事の期限は約束できません。
直したあとで、弱点の内容と直した版を公開します。
名前を載せてよいかは、そのときに尋ねます。

## 特に知りたいこと

- 打った文や履歴が、Mac の外、ログ、クラッシュの記録に出る
- 記録しないはずの場面（パスワード欄、除外したアプリ、一時停止中）で記録される
- 履歴を、鍵を使わずに読める
- 消した文が、候補やファイルに残る
- ほかのアプリや Web ページから渡された文字で、Sururi を思いどおりに動かせる
- 取り込むデータ、GitHub のワークフロー、公開しているサイトをすり替えられる

ログインしている利用者の権限で動くプログラムから履歴を守りきれないことは、分かっています。
理由は[設計の「守れないこと」](docs/design.md#守れないこと)に書いています。

## 直す対象

直すのは、いちばん新しい版だけです。
アプリは、[このリポジトリのリリース](https://github.com/hytfjwr/sururi/releases)と、そこから取り込む Homebrew の `hytfjwr/tap` だけで配っています。
ほかの場所で配られている「Sururi.app」は、このプロジェクトのものではありません。

---

# Security

## Reporting a vulnerability

Please do not open a public issue. Use [GitHub's private reports](https://github.com/hytfjwr/sururi/security/advisories/new) instead, also found under "Report a vulnerability" in the "Security" tab. Only you and the maintainers of the repository can read the report.

It helps to know what happens, how to make it happen, and which versions of macOS and Sururi (or which commit) you use. Please never send text you have really typed, files of your history, or passwords. Made-up sentences will do.

We cannot promise a time for an answer. Once the problem is fixed, it is published together with the version that fixes it. We will ask whether you want to be named.

## What matters most

- Typed text or the history gets out of the Mac, into a log, or into a crash report
- Something is recorded where nothing should be: in password fields, in excluded apps, or while recording is paused
- The history can be read without its key
- Deleted sentences remain among the suggestions or in the files
- Text from another app or a web page can make Sururi do what an attacker wants
- The downloaded data, the GitHub workflows or the published site can be tampered with

A program that runs with the rights of the logged-in user can get at the history. This is known, and [the design document](docs/design.md#守れないこと) explains why (in Japanese).

## Supported versions

Only the latest version is fixed. The app is handed out in the [releases of this repository](https://github.com/hytfjwr/sururi/releases), and by the Homebrew tap `hytfjwr/tap`, which takes it from there. A "Sururi.app" offered anywhere else does not come from this project.
