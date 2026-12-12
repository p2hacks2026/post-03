# blink 記録カードのWeb版

ブラウザのCanvasで1200 × 630のカードを描きます。フレームワークやSwiftへの依存はありません。リポジトリのルートをHTTPで配信すると、`/prototypes/record-share-card/` でサンプルを確認できます。

LPでは `card.mjs` の `renderRecordCard(canvas, { date, imageURL, slots })` を呼び出します。`imageURL` には同一オリジンのミーアキャット画像、またはCORSで許可された画像を指定してください。

`slots` は左上・右上・左下・右下の順です。各項目に `{ label, value }` を渡し、空欄は `null` にします。サンプルページは右下の表示切替とPNG保存に対応しています。LPで実際の記録を表示する場合は、取得済みの値を各スロットに渡してください。

リンクプレビューに使う場合は、出力したPNGを公開し、公開ページの `og:image` と `twitter:image` に画像の絶対URLを設定します。
