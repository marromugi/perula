---
name: run-it
description: "Starts and drives perula's own server on this machine to check a change: from a clean state, on its own port, with a log kept as evidence, and stopped at the end. Use when a change to Server/ has to be shown working in the real software, not only in tests. The iPhone app is not covered yet."
---

# 動かして確かめる

サーバー(`Server/`)を手元で動かす。iPhone アプリの動かし方は、まだここにない。README の「検査」の UI テストで見る。

以下は `Server/` で、同じシェルの中で続けて行う。

## 始める

1. **場所と番号を自分だけのものにする。** 自分の worktree で動かす。保存先は `Server/.cloudflare/state` なので、worktree が違えば混ざらない。ポートはほかのセッションと違うものを選ぶ。

   ```sh
   port=8931
   log=$(mktemp -d)
   ```

2. **秘密の値を作る。** `.dev.vars` はコミットされない。すでにあれば、本人の本物の鍵かもしれないので、上書きせずそのまま使い、下の `CHECK_SECRET` はその中の値にする。

   ```sh
   export CHECK_SECRET=local-check
   [ -e .dev.vars ] || printf 'ANTHROPIC_API_KEY=not-set\nSESSION_SECRET=%s\nCHECK_SECRET=%s\n' "$(openssl rand -hex 32)" "$CHECK_SECRET" > .dev.vars
   ```

3. **空から始める。** 自分の worktree の `.cloudflare/state` を消す。前の記録が要る確認なら消さない。

4. **起動し、使えるようになるのを待つ。** ポートが開くだけでは足りない。`/mcp` が 401 と `resource_metadata` を返せば、サーバーのコードまで動いている。

   ```sh
   pnpm install --frozen-lockfile
   NO_COLOR=1 CI= FORCE_COLOR= node_modules/.bin/vite dev --port "$port" --strictPort > "$log/server.log" 2>&1 &
   server=$!
   ready=
   for _ in $(seq 60); do
     sleep 1
     kill -0 "$server" 2>/dev/null || break
     grep -q "Local:" "$log/server.log" && curl -s -m 5 -i -X POST "http://localhost:$port/mcp" | grep -q resource_metadata && ready=yes && break
   done
   echo "ready: ${ready:-no}"
   ```

   `ready: no` なら、先へ進まず `server.log` を読む。ポートが使われていた時もこうなるので、番号を変える。そのまま進むと、ほかのセッションのサーバーを確かめてしまう。

## 操作する

口の名前は `Server/openapi.json` にある。サインインは Apple の代わりに、確認用の人の印を作って通る。

```sh
token=$(pnpm --silent exec tsx -e 'import { CHECKER, sessionFor } from "./src/signin.ts"; sessionFor(CHECKER, process.env.CHECK_SECRET ?? "").then((token) => console.log(token))')
curl -s -i -w '\n%{method} %{url}\n' -H "authorization: Bearer $token" "http://localhost:$port/v1/conversation" | tee -a "$log/run.log"
```

置いた後の確認と同じ流れも通せる。Claude を呼ぶので、`.dev.vars` に本物の鍵がある時は料金がかかる。その時は、走らせる前に本人に聞く。

```sh
pnpm check:deploy "http://localhost:$port" 2>&1 | tee -a "$log/run.log"
```

`ANTHROPIC_API_KEY` が `not-set` なら、誘い、写真、エージェントの入口の 3 つは通り、会話(`unanswered`)とレシート(`/v1/tools` の 500)の 2 つは落ちる。それが正しい結果。

## 記録を残す

`$log` の `run.log`(返ったものと、どの口に聞いたか)と `server.log`(サーバーのログ)が証拠になる。止めても消えない。PR には、要る行と、動かしたコミットを貼る。トークンと `.dev.vars` の中身は貼らない。

## 止める

自分が起動したものだけを止める。

```sh
kill "$server"; wait "$server" 2>/dev/null
curl -s "http://localhost:$port/" || echo stopped
```

`.dev.vars` は、自分で作った時だけ消す。

## ここでは分からないこと

| 分からないこと | だれが、どこで確かめるか |
|---|---|
| Claude の本当の返事 | `develop` に入った後、CI が検証用サーバーで `check:deploy` を通す。手元で本物の鍵を使うと料金がかかるので、先に本人に聞く |
| Apple での本当のサインイン | 本人が TestFlight で |
| Cloudflare の上での動き(回数の上限、起こす時刻、ログの残り方) | 検証用サーバーで、CI の `check:deploy` と Cloudflare のログ |
| iPhone の画面 | Mac で、README の「検査」の UI テスト。位置、通知、カメラは本人が TestFlight で |
