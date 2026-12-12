# Watchへの休憩通知

Macの自動休憩提案を、iPhoneには表示せず、登録済みのApple WatchへAPNsで直接送信します。iPhoneはWatchの登録と、通知の「休憩」を押した後のMacへの操作中継に使います。

## Apple DeveloperとFirebaseの準備

1. Apple Developerで `jp.p2hacks2026.blink.gonzo.watchkitapp` のPush Notificationsを有効にし、Watch用のプロビジョニングプロファイルを更新します。DebugはAPNs sandbox、配布用Releaseはproductionを使います。
2. Firebaseプロジェクト `blink-11f1c` のCloud Functionsで `WATCH_APNS_TEAM_ID`、`WATCH_APNS_KEY_ID` を設定し、APNs署名鍵をSecret Managerの `WATCH_APNS_PRIVATE_KEY` に登録します。鍵をリポジトリに置かないでください。
3. 本番のFirestoreルールで `watchPushRoutes` と `watchPushDelivery` 以下をクライアントが読み書きできないことを確認します。これらはCloud FunctionsのAdmin SDK専用です。既存の `users/{uid}/watchWorkRequests` は、本人の操作要求と応答に使用します。
4. 現在のFirebase構成にこのfunctions定義を取り込み、対象を指定してデプロイします。

   ```sh
   firebase deploy --project blink-11f1c --only functions:registerWatchPush,functions:sendWatchRestPrompt
   ```

5. 重複防止記録を自動削除するには、Firestoreのコレクショングループ `watchRestPromptDedup` に `expiresAt` TTLを設定します。未設定でも配信はできます。

## 実機確認の引き継ぎ

対象ブランチは `feature/watch-rest-notification-test` です。Mac・iPhone・Watchのビルドと、Watchシミュレータへの模擬通知の送信までは確認済みです。Firebaseへのデプロイと、Macの自動判定からWatch実機までの配信は未確認です。

### 確認環境

- Mac・iPhone・Apple Watchにこのブランチのアプリを入れます。WatchをiPhoneとペアリングし、MacとiPhoneは同じBl!nkアカウントでログインします。
- WatchでBl!nkを開いて通知を許可します。実機ビルドに含まれるAPNs環境と、サーバーの送信先が一致していることを確認します。
- Watchのベルにある「OS通知を試す」は、MacやFirebaseなしで通知の見た目を確認するためのボタンです。実機の通し確認は、Macの自動休憩提案から行います。Debugで確認する場合は、Macのカメラ動作確認ウィンドウを開いたまま計測します。

### 確認してほしいこと

1. Macで計測を開始し、自動の休憩提案でミーアキャットが出たら、同じ提案のOS通知がWatchに1件届くこと。本文と振動を確認し、Macの表示から腕に届くまでの時間を記録します。
2. iPhoneを操作中、かつWatchアプリを開いていない状態でも、Watchに届くこと。iPhoneに同じ通知が出ないことも確認します。
3. Watchの通知詳細にミーアキャットと「休憩」が出ること。「休憩」を押すとMacの現在の作業が休憩に切り替わり、通知を閉じるだけならMacの計測が続くことを確認します。
4. Macですでに休憩・停止した場合や、休憩後に再開してから前の通知を押した場合に、計測状態が二重に切り替わらないこと。通知は提案から約60秒が期限です。
5. Macの疲労度が「低・中・高」で変わるとWatchの表示も変わり、Macで計測を停止するとクリアされること。

届かない場合は、どの段階まで確認できたかを記録します。Watchの通知許可と実機署名、iPhone経由の登録、`registerWatchPush`、`sendWatchRestPrompt` の順に切り分けます。届いても「休憩」が反映されない場合は、同じアカウントでログインしているかと、`watchWorkRequests` の操作要求・応答を確認します。報告には端末・OS・Debug/Release・エラー文を添え、APNs鍵や端末トークンは載せないでください。

### TestFlight前に確認・削除するもの

「控えめ・強め・緊急」の3段階デモは、Macの自動休憩判定では表示されません。ただし現在は、ReleaseでもWatchの作業中ページにベルが残っていて、そこから手動でデモを開けます。「画面を試す」と「OS通知を試す」はDebug限定です。

実機確認が終わったら、TestFlightに出す前に以下を外し、Releaseビルドに手動プレビューへの入口が残っていないことを確認してください。

- Watchの開始画面の「画面を試す」と、Mac未接続で作業画面を試すための仮のセッション操作。
- Watchのベルから開く通知プレビューと、その中の「OS通知を試す」、レベル別の手動プレビュー、およびプレビュー専用の状態とローカル通知の生成処理。

配布用のOS通知詳細と「休憩」アクションは、実機で確認した経路を引き続き使います。
