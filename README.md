# perula

場所・予定・todo を覚えておき、ちょうどいい時に向こうから動く、身の回りのエージェントアプリ(iPhone)。

- 行きたい店に近づいたら知らせる
- その日どこに行ったかを記録する
- 予定と todo を扱う
- 人のエージェントとやりとりして段取りする

## 開く

Xcode プロジェクトは `project.yml` から生成する(XcodeGen 2.44 以上)。生成物はコミットしない。

```sh
xcodegen generate
open Perula.xcodeproj
```

スキームは 2 つある。

- `Perula`: 本番用。詳しい記録を残すコードも、それを見る画面も入らない。
- `PerulaTestFlight`: TestFlight とテスト用。何が起きたかを会話と予定の中身ごと iPhone の中に残し、右上のメニューの「記録を見る」で見られる。30 日で消え、自動ではどこにも送らない。

置き場所は次のとおり。

- `App/`: 最初の画面と、そこから開く画面(まとまり、ノート、会話、場所、行った所、つながる)
- `Share/`: 共有シート。`Shared/` は、`App/` と `Share/` の両方が使うもの
- `Packages/Modules`: 予定についての会話の画面と、iPhone の機能に触るコード
- `Packages/Assistant`: 画面の要らない判断。`Kept` は iPhone に残す物の型と判断、`Cards` は残す物をカード、項目、値で表す新しい形(まだ使っていない)、`Together` は二人の iPhone の間だけで読める鍵と合わせ方、`Assistant` は会話の進みとサーバーとの通信

残す物の型(`Storage/`)の名前と形を変えると、前の版が残した物を読めなくなる。`Packages/Assistant/Tests/KeptTests/Files` の見本と、`CardsTests` に書いた文字の見本で確かめている。

## 言葉

画面の文は `Localizable.xcstrings`、アプリ名と権限の説明は `InfoPlist.xcstrings` に置く(`App/`、`Share/`、`Packages/Modules` がそれぞれ持つ)。まとまりの種類や事実の名前(「式場」「費用」など)は、残す値としては日本語のままで、画面に出す時に言葉を替える。コードからは `Text(.placesTitle)` のように、キーから作られる名前で使う。

訳の抜けと、コードに直接書かれた文を調べる。

```sh
xcodebuild build -project Perula.xcodeproj -scheme PerulaTestFlight \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/xcode
scripts/check-translations.py .build/xcode
```

## 検査

PR ごとに GitHub が全部走らせる。手元では、コミットしてから走らせる。クラウドのように Swift がない所では、Docker の中の Swift を使う。

```sh
scripts/check          # 全部
scripts/check light    # 訳の抜けと、scripts の書き方とテスト
scripts/check swift    # 書式、Packages/Assistant のテスト、通信コードが openapi.json と合うか
scripts/check server   # 書式、型、lint、テスト、組み立て
```

`develop` に入ると、変えた所に関係するものを GitHub がもう一度走らせる。

Swift の書式の違反は `xcrun swift-format format --in-place --recursive App Packages Share Shared UITests scripts` で直る。直らない違反は手で直す。

サーバーの書式の違反は、`Server/` で `pnpm format` を走らせると、すべて直る。

画面はシミュレータで、代役のサーバーを相手に確かめる(CI では走らない)。アプリを 1 回だけビルドし、専用のシミュレータ(`perula-ui-…`)にテストを分ける。作りたては数分遅いので、終わっても消さずに次の回で使う。

```sh
scripts/ui-test HomeTests/testOpensEverySheet  # 基本の 5 件と、名前を書いたテスト(クラスの名前だけでもよい)
scripts/ui-test --all                          # 全部
scripts/ui-test --simulators 1                 # 同時に使う台数(書かなければ 2)
```

試作を TestFlight に出す前は、基本の 5 件と変えた画面のテストだけでよい。全部は、`main` に出す前にまとめて走らせる。

本番用のビルドに記録のコードが入っていないことは、できたファイルを調べて確かめる。

```sh
xcodebuild build -project Perula.xcodeproj -scheme Perula -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .build/production CODE_SIGNING_ALLOWED=NO
scripts/check-no-log .build/production/Build/Products/Release-iphoneos/Perula.app
```

## サーバー

`Server/` は Claude を呼ぶ Cloudflare Worker。Node 24 と pnpm で動かす。iPhone との約束は `Server/src/contract.ts` の型と `Server/src/index.ts` の口で決まり、`Server/openapi.json` はそこから書き出す。

```sh
cd Server
pnpm install
pnpm check      # 書式、型、lint
pnpm format     # 書式をそろえる
pnpm test       # Claude と Apple は代役
pnpm openapi    # 約束を変えたら書き出す
pnpm mutate src/talk/numbers.ts:1-40  # その行を壊して、テストが気づくか見る(数分)
```

iPhone の通信コード(`Packages/Assistant/Sources/ServerAPI`)は `openapi.json` から作る。手で直さず、約束を変えたら `scripts/generate-client` で作り直す。

`Server/` を変えて `develop` に入ると検証用の `perula-staging` へ、`main` に入ると本番の `perula-production` へ CI が置き、会話を 1 往復し、誘いを 1 つ作って消し、作り物の写真を 1 枚預け、作り物のレシートを 1 枚分け、作り物のカードについて 5 つ、ウェブについて 2 つ聞いて確かめる。手で本番には置かない。

答えが終わるごとに、Cloudflare のログへ `"event":"answer"` の 1 行を書く。メッセージの ID、かかった時間(iPhone を待った時間を含む)、モデル、トークンの量、Claude を呼んだ回数、結果だけで、文、予定、利用者は入れない。ID は iPhone の「記録」に出るものと同じ。

共有されたものを読むたびに、`"event":"shared_read"` の 1 行を書く。かかった時間、モデル、トークンの量、答えの終わり方だけで、共有されたものと読んだ結果は入れない。

写真やお願いを読んでノートに残すことを決めるたびに、`"event":"notebook_read"` の 1 行を書く。入れるものは `shared_read` と同じで、渡されたものと答えは入れない。

画面を組み立てるために Claude に聞くたびに、`"event":"screen_composed"` の 1 行を書く。1 回の頼みで、直させた時は 2 行になる。入れるものは `shared_read` と同じで、集めたもの、言葉、画面は入れない。

名前だけではアイコンが決まらないポケットのアイコンと色を選ぶ(`/v1/pocket-looks`)ために Claude に聞くたびに、`"event":"looks_chosen"` の 1 行を書く。入れるものは `shared_read` と同じで、ポケットの名前と選んだものは入れない。送るのは名前だけで、1 回に 50 個まで。1 日の回数では 1 回と数える。

レシートを分けるような、押せる画面を作るために Claude に聞くたびに、`"event":"tool_made"` の 1 行を書く。数え方と入れるものは `screen_composed` と同じで、レシートの中身、名前、言葉、画面は入れない。

会話への返事が終わるたびに(長すぎて止まった時と、Claude が断った時も)、`"event":"talked"` の 1 行を書く。項目は `shared_read` と同じものと、出せなかった UI の数(`lost`)。会話の中の押せる画面に誤りがあって、直すように頼み直した時は、`"event":"tool_mended"` の 1 行を `shared_read` と同じ項目で書く。Claude が途中で失敗した時は、`"event":"talk_broke"` に種類だけを書く。どちらにも、言葉と集めたものは入れない。

`/v1/turns` は、道具を使いながら答えるエージェントの 1 歩を進める。アプリの会話はこれを使う。Claude が使える道具は、短い JavaScript でカードを調べ、変える `run`、部品を出す `show`、ウェブを検索する `search_web`、ウェブのページを読む `read_page` の 4 つ。`run` と `show` は iPhone が `Server/src/turn/cards.mjs` で行い、結果と、それまでに Claude が書いたものを添えて次の 1 歩を頼む。サーバーは下の `kept` のほかは何も残さず、Claude が書いたコードも動かさない。カードを変えるのは答えが最後まで届いてからで、カレンダーに入るものと、ほかの人にも見えるものは、本人が押すまで変えない。押してもらうかどうかは iPhone が決める。1 つの問いは 8 歩までで、何歩かかっても 1 日の回数では 1 回と数える。1 歩ごとに `"event":"turned"` の 1 行を書く。項目は、かかった時間、モデル、何歩目か、トークンの量、道具の数、終わり方、引き継げなかった考えの数(`dropped`)だけ。Claude が途中で失敗した時は、`/v1/talks` と同じ `talk_broke` だけを書く。

検証用だけは、`/v1/turns` の会話を中身ごと `"event":"kept"` の行に残す。1 つの問いの行は `question` の ID でたどれる。`what` が、問い(`asked`)、道具の結果(`found`)、Claude が返したものと終わり方(`answered`)、途中の失敗(`broke`)を分ける。残すのは、置いた後の確認の作り物の会話と、本人が許した(`mayKeep`)会話だけで、ほかの人がいる会話は許しがあっても残さない。利用者がだれかは入れない。`KEEPS_TALKS` が `yes` の時だけ残す。Cloudflare のログは 7 日で消える。

`search_web` と `read_page` はサーバーが 1 歩の中で行い、読んだ文は Claude が書いたものと一緒に iPhone へ渡す。サーバーには残さない。開けるのは、本人の言葉、カード、検索の結果、前に開いたページに出てきた、外から見られるアドレスだけ。1 つの問いで 6 ページ、1 ページ 2 MiB、8 秒まで。まず普通に取得し、文がほとんど無くスクリプトがあるページだけ、Cloudflare の Browser Run の Kitesurf(ベータの間は無料)で開く。1 ページごとに `"event":"page_read"` の 1 行を書く。項目は、かかった時間、ブラウザを使ったか、結果だけで、アドレスは入れない。ブラウザで開けなかった時は `page_not_drawn` に種類だけを書き、取得した文で続ける。

ウェブで見つけたものは、`show` の `found` で見せる。場所、品物、催し、比べる、ひとつの答え、手順の 6 つの形があり、`Server/src/turn/templates.ts` が、Claude も使う `screen` の部品に直してから iPhone へ渡す。形を足すだけなら、アプリは変えなくてよい。合う形が無い時は、Claude が同じ部品で組む。場所の住所が分からない時は、iPhone が名前と市区町村で Apple の地図を探し、1 つに決まる時だけ地図に出す。画面から開けるのは、読んだことのあるアドレスだけで、ほかは渡す前に外す。描けない版の iPhone(`drawsFound` を送らないもの)には、この道具を教えない。

Claude が自分で組んだ `screen` は、`keep` を付けると、並べ方だけが iPhone に残り、次から `form` で中身を入れ替えて使える。中身(名前、値段、アドレス)が混ざったものは `Server/src/turn/cards.mjs` が断る。サーバーには残さない。できない版の iPhone(`keepsForms` を送らないもの)と、ほかの人がいる会話には教えない。

検索は Tavily で行う。検索サービスについてほかのコードが知るのは `Server/src/web/search.ts` の `Search` だけで、替える時は、`tavily.ts` と同じ形のものを足し、`searchOf` で選ぶ。`TAVILY_API_KEY` が無い間は、`search_web` を Claude に見せない。1 つの問いで 4 回まで。1 回ごとに `"event":"web_searched"` の 1 行を書き、失敗した時は `search_failed` に番号だけを書く。検索した言葉は入れない。

二人で一緒に使うものは、iPhone の中で閉じてから `/v1/meetings` と `/v1/spaces` に預ける。鍵は二人の iPhone だけが持ち、サーバーに残るのは、だれとだれか、時刻、閉じたままの中身、その量だけ。つながる途中のものは 10 分(つながった後は、相手が知るまでもう 10 分)、片方がやめた後のものは 30 日で消える。見せるだけの所には、書ける 1 人も残し、どちらかがやめると、閉じたという印だけを残してすぐ消す。ログには、失敗した時の `request_failed`(口の名前とエラーの種類)だけを書く。

公開したものの写真は、iPhone の中で閉じてから `/v1/pictures` に預け、見せる所ごとに `/v1/spaces/{spaceId}/pictures` で取り出せるようにする。Cloudflare R2 の `perula-pictures-<モード>` に 1 枚を 1 つだけ置く。取り出せるのは、その所にいまいる人だけ。どこからも見えなくなった写真は、その場で R2 から消す。一緒に使うのをやめた所のものは、残った人が文字と同じく 30 日まで取り出せ、その人もやめれば消す。だれにも見せないままの写真は 1 日で消す。上限は、1 枚 1 MiB、1 人 300 MiB、1 人 1 分 300 回。消せなかった時は 1 分後にやり直し、ログに `pictures_not_deleted`(共有の所が棚に返せなかった時は `pictures_not_returned`)とエラーの種類だけを書く。

外のエージェント(Claude など)は `/mcp` につなぐ。本人が iPhone で QR を読み、見せるまとまりと書き込みの可否を選ぶと、二人で使う時と同じ所に、エージェントの分の写しを閉じて預ける。鍵はエージェントの通行証の中だけにあり、呼び出しの間だけサーバーが開く。保存先に、中身、鍵、通行証は読める形で残らない。本人がやめると写しはすぐ消える。つなげるのは、アプリの説明を自分のサイトに置いているものだけ(Client ID Metadata Documents)。呼び出しは 1 つのエージェントに 1 分 60 回まで。ログには、断った時の `agent_refused`(番号と理由の種類)と、失敗した時の `request_failed`(口の名前とエラーの種類)だけを書く。

使うモデルと 1 日の回数は `Server/cloudflare.config.ts` の `MODEL` と `DAILY_LIMIT`。置いた後の確認だけは `CHECKER_DAILY_LIMIT` で、検証用は 300 回。Worker の秘密の値は次の 4 つで、検証用と本番で別のものを入れる。

- `ANTHROPIC_API_KEY`: Claude の API キー
- `TAVILY_API_KEY`: 検索サービス Tavily の API キー。無くても動き、検索だけができない
- `SESSION_SECRET`: サインインした印の署名に使う、ランダムな値。変えると全員がサインインし直しになる
- `CHECK_SECRET`: 置いた後の確認だけに使う、ランダムな値

GitHub Actions の秘密の値は次の 4 つ。GitHub の environment の `staging`(`develop` だけ)と `production`(`main` だけ)に、それぞれ入れる。

- `CLOUDFLARE_API_TOKEN`: 権限は Workers Scripts の編集だけ。写真のバケットは CI では作れないので、モードごとに、置く前に Cloudflare の画面で作る(`perula-pictures-staging`、`perula-pictures-production`)
- `CLOUDFLARE_ACCOUNT_ID`
- `CHECK_SECRET`: Worker の `CHECK_SECRET` と同じもの
- `SERVER_HOST`: 置いた先のアドレス(`https://` は付けない)

本番に初めて置く時は、次の順に行う。

1. 写真のバケットを作り、`production` の 4 つを入れて、リリースの PR をマージする。Worker がまだないので、この時の CI の配置は落ちる。
2. `main` で Server の workflow を手動で動かす。Worker と、`ANTHROPIC_API_KEY` 以外の秘密の値ができる。
3. `ANTHROPIC_API_KEY` を入れる。

   ```sh
   pnpm exec cf workers secrets update ANTHROPIC_API_KEY --worker perula-production --type secret_text
   ```

4. 1 で落ちた CI をやり直す。会話の確認まで通れば終わり。
