# データの形の検証

カードとノートの形が、複雑な使い方と、つながらない間の同時の変更に耐えるかを確かめる。`develop` には入れない。

- `Tree.tla`: 2 台でばらばらにノートを動かし、消し、後で合わせる。`loop`、`lost`、`deep` は穴が見つかる設定、`fixed`、`fixed4` は直した設定
- `Seen.tla`: 入れた人の承知なしに、ほかの人に見えないか。`s_naive` は穴が見つかる設定、`s_asked` は直した設定。`s_reach` は、承知すれば見えるようになることを、わざと破らせて確かめる
- `shapes.py`: 26 の構造を入れて、質問に答えさせる
- `sync.py`: 3 台の変更を順番を変えて合わせる。最後に 5 万枚の速さを測る
- `notes.py`: 並べるだけで、見える人が増えないか

```sh
java -cp tla2tools.jar tlc2.TLC -config fixed.cfg Tree.tla   # TLA+ 1.7.4
python3 -I shapes.py
```
