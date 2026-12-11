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

## 確認

MacとiPhoneで同じBl!nkアカウントにログインし、ペアリング済みのApple WatchでBl!nkを開いて通知を許可します。Macで自動休憩提案が表示されたら、同じタイミングを起点にWatch宛ての配信が行われます。通知の「休憩」は元の作業セッションでのみ有効です。APNsの配信期限および操作期限は提案から約60秒です。

開発用の「OS通知を試す」は、実機の登録やFirebaseを使わずにWatchの通知外観を確認できます。
