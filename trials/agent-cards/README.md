# 小さなモデルが、会話と部品で答えられるか試す

作り物のデータの上で、37 の場面に答えさせて採点する。人、店、金額、天気はすべて作り物。`develop` には入れない。

- `src/world.mjs` 作り物のデータ。`src/perula.mjs` は `run` の窓口、`src/show.mjs` は `show` の部品
- `src/scenes.mjs` 場面と採点。中身が正しいかと、話し方の決まりを別々に見る
- `npm run check` Claude を呼ばずに、採点と仕組みを確かめる
- `npm run trial -- --yes` 本物の Claude で試す。費用がかかる。既定は Haiku 5.5 で 3 回ずつ、Sonnet 5.6 で 1 回ずつ、上限 2 ドル
