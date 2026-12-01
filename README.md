# thankyou

端末の黒い画面に、12言語の「ありがとう」をASCIIの濃淡で描くmacOS向けコマンドです。文字は左から現れ、ゆっくり上下に動き、次の言語に切り替わります。

## 起動

macOSとSwiftが必要です。

```sh
make
./.build/thankyou
```

`make install` で `~/.local/bin/thankyou` にインストールできます。`~/.local/bin` がPATHに入っている端末では `thankyou` で起動します。

| 操作 | 動作 |
|---|---|
| `Space` | 次の言語へ |
| `q` / `Esc` / `Ctrl+C` | 終了 |
| `thankyou --once` | 12言語を1周して終了 |
| `thankyou --still` | 英語の静止フレームを標準出力に表示 |

Core Textで各言語の文字を描画し、端末サイズに合わせてASCIIへ変換します。 `Sources/main.swift` の `messages` で表示する文言を編集できます。
