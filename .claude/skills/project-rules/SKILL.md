---
name: project-rules
description: "perula's own rules for code, checks, and reviews. Read whenever writing, changing, or reviewing code in this repo; where these and mgstack's rules differ, these hold."
---

# Project rules

## 言葉

- 画面、通知、権限の説明に出す文は、すべて String Catalog(`.xcstrings`)に置き、対応する全言語の訳を同じ PR で入れる。対応言語は英語(元の言語)と日本語。
- 日付、時刻、距離、通貨は `formatted()` 系で作り、文字列の連結で文を組み立てない。
- 幅を固定した文字の枠を作らない。
- 日本語の画面と通知の文は、です・ます調で書く。「〜したよ」「〜だね」のような話し言葉にしない。ボタンや見出しなどの短い言葉と、利用者が言う側の例は、そのままでよい。会話の返事の口調は、利用者が選ぶ設定に従う。
- 操作が終わったことを文で知らせない(「変えました」「作りました」など)。変わった中身と「元に戻す」を見せ、状態は「新しい予定」「取り消し済み」のような短い言葉で示す。エラー、確認、許可の文は残す。

## 個人の情報

- 移動の記録と登録した場所は端末に置く。サーバーと Claude へ送るのは、その依頼に要る分だけ。
- 外部の AI へ初めて送る前に、送る先と内容を示して許可を得る。
- 予定の確定と居場所の共有は、本人の確認を経てから行う。
- 位置、予定、店の名前はログに出さない。`Logger` では `.private` にする。TestFlight 版が iPhone の中に残す記録(`PhoneLog`)だけは別で、中身ごと残してよい。そこにもトークンと鍵は残さない。
- `PhoneLog` を本番用のビルドに入れない。使ってよいのは `PhoneLogScreens`、テスト、`App/` の `#if TESTFLIGHT` の中だけ。

## モデル

- アプリはモデル名を知らない。どのモデルを使うかは Worker が決める。
- API キーは Worker の secret に置き、アプリとリポジトリには置かない。
- テストは Claude の代役で行う。手元から本物の Claude を呼ぶ時は、走らせる前に毎回本人に聞く。検証用サーバーに置いた後に CI が行う `check:deploy` は、今までどおり聞かない。

## 置き場所

- 画面も UIKit も要らない判断(どこを見張るか、いつ知らせるか、何に確認が要るか)は `Packages/Modules` に書かず、別のパッケージに置く。テストは `swift test` で、シミュレータなしで走らせる。
- 保存する形式を決める型は `Storage/`、本人の確認と外部への送信の許可を決めるコードは `Consent/` という名前のフォルダに置く。`impact.md` がこの名前で重要な場所を見分ける。

## 壊して確かめる

- マージの前に `break-it` を行うのは core だけ。10 分で打ち切り、残りは PR に書いて毎日の整理に回す。
- 毎日の整理で、前回から `develop` に入った判断のコードを壊す。画面、文言、設定は壊さない。30 分で打ち切り、残りは次の日に回す。
- 壊す時に走らせるのは `swift test` か、サーバーのテストか、`scripts/` のテスト(`python3 -m unittest discover --start-directory scripts`)だけ。シミュレータが要るテストは使わない。
- サーバーは `pnpm mutate <ファイル>:<始め>-<終わり>` で壊す。手で壊した時は `pnpm test --bail 1` を走らせ、`vitest related` は使わない。`related` は HTTP 越しにだけ届くテストを見落とし、壊れても通ったように見える。
- 気づかれなかった穴は、その場でテストを足す。直すのに動きの変更が要るなら Issue にする。

## シミュレータ

- セッションごとに自分のものを `perula-<Issue 番号>` の名前で作り、終わったら消す。ほかのものには触らない。`scripts/ui-test` が使う `perula-ui-…` だけは、どのセッションも使い、消さない。
- 画面の操作は UI テスト(XCUITest)で確かめ、`scripts/ui-test` で走らせる。`xcodebuild test` を直に使う時は `-collect-test-diagnostics never` を付ける。
