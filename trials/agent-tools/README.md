# エージェントのツールの比較

ツールの形を決めるための試作。`develop` には入れない。人、店、予定、支出はすべて作り物。

- `fine`: 用途ごとの細かいツール 12 個(14 個の案から、ウェブの 2 つを除いたもの)
- `code`: コードを書いて動かす `run` と、画面を出す `show`
- `shell`: メモリの中だけで動く bash と、同じ `show`

31 の場面を、同じモデル、同じ指示、同じデータで動かし、最後の状態と答えを決まりで採点する。

```sh
npm ci  # このフォルダで
npm run check              # Claude を呼ばない。費用なし
npm run trial              # 回数と上限を出すだけ
npm run trial -- --yes     # 本物の Claude を呼ぶ。費用がかかる。キーは環境変数から読む
```

`shell` は本物の bash ではなく [just-bash](https://www.npmjs.com/package/just-bash) を使う。`code` の隔離は、この試作のための簡単なもので、本番には使わない。画面の見やすさは採点せず、`results/` に残した画面を人が見て比べる。
