# Nagi

Nagiは、iPhoneとApple Watchで動く睡眠・スマートアラームアプリです。ユーザーが「眠ってから7時間」のように睡眠時間を指定すると、入眠時刻をHealthKitの記録と過去の睡眠傾向から補正し、目標時刻の前後5〜15分で起きやすい瞬間を探します。

初期値は「7時間、前後10分」です。画面は「今夜」「睡眠」「設定」の3タブに絞り、就寝前の操作を最小限にしています。

## 実装済みの機能

- iPhone / Apple WatchのSwiftUIアプリ
- 4〜12時間（15分刻み）の目標睡眠時間
- 前後5分・10分・15分のスマート起床ウィンドウ
- HealthKitの睡眠区分を使った入眠時刻の自動補正
- 最近21夜の重み付き中央値による個人別入眠時間の学習
- watchOS `WKExtendedRuntimeSession` のSmart Alarmモード
- 起床ウィンドウ内での手首の動き・心拍変化によるオンデバイス判定
- ウィンドウ終端で必ず通知する安全アラーム
- iOS 26以降のAlarmKitと、iOS 26未満向けローカル通知フォールバック
- WatchConnectivityによる設定・セッション同期と、iPhoneからWatchへのSmart Alarm引き継ぎ
- HealthKitから読み取る睡眠履歴、睡眠時間、効率、規則性
- 初回オンボーディング、権限状態、空状態、エラー表示
- 日本語・英語ローカライズ
- VoiceOver向けラベル、Dynamic Type、ダークモード対応
- HealthKitデータの書き込み・外部送信なし
- UserDefaults利用理由を宣言したPrivacy Manifest

## 動作要件

- Xcode 26.0以降（AlarmKitをコンパイルするため）
- iOS 18.0以降
- watchOS 11.0以降
- Smart AlarmとHealthKitの最終確認には実機のiPhoneとApple Watchが必要

## セットアップ

1. [Config/Base.xcconfig](Config/Base.xcconfig) の `NAGI_IOS_BUNDLE_ID` と `NAGI_WATCH_BUNDLE_ID` を所有するBundle IDへ変更します。
2. [Nagi.xcodeproj](Nagi.xcodeproj) をXcodeで開き、`Nagi` と `NagiWatchApp` のTeamを選びます。
3. Signing & Capabilitiesで次を確認します。
   - iOS: HealthKit、HealthKit Background Delivery、Time Sensitive Notifications
   - watchOS: HealthKit、Background Modes > Smart Alarm
4. ペアリング済みのiPhone / Apple Watch実機を選び、`Nagi` スキームを実行します。
5. 初回画面でヘルスケアとアラームを許可します。

`WKBackgroundModes = alarm`、HealthKit entitlement、利用目的文はリポジトリ内に設定済みです。Developer Teamと本番Bundle IDだけは、所有者ごとに異なるため設定が必要です。

## 確認コマンド

```sh
./Tools/verify.sh
```

このスクリプトは次をまとめて確認します。

- NagiCoreの17ユニットテスト
- iOS 18 SDKでの全iPhoneソースのSwift 6オブジェクトコンパイル
- watchOS 11 SDKでの全WatchソースのSwift 6オブジェクトコンパイル
- plist、entitlement、strings、asset JSON
- 日本語・英語のローカライズキー一致

通常の環境では、続けて以下も実行してください。

```sh
xcodebuild -project Nagi.xcodeproj \
  -scheme Nagi \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

## 公開API上の重要な制約

watchOSのSmart Alarmセッションは、起床直前に最大30分だけアプリをバックグラウンド実行する公式APIです。第三者アプリが一般用途でセンサーを夜通し連続処理する公開APIはありません。Nagiは擬似的なワークアウトを一晩中動かさず、次の順で安全に動作します。

Watchで開始した場合は、その場でSmart AlarmとWatch側の安全通知を予約します。iPhoneで開始した場合は、まずiPhone側に安全アラームを確保してから同じセッションをWatchへ送ります。WatchアプリがSmart Alarmの予約に成功して応答した時だけWatchへ引き継ぎ、iPhone側のアラームを取り消します。Watchが未装着・未起動・通信不能・予約失敗の場合はiPhone側の安全アラームを残すため、瞬間的な「到達可能」表示をアラーム成立条件にはしていません。

1. HealthKitに睡眠開始が届いた場合は、実際の入眠時刻でプランを再計算します。iPhoneがアラームを保持している間はiPhone側の予約を差し替え、Watchへ引き継いだ後はWatchアプリがアクティブな時だけ予約を差し替えます。
2. 記録がまだ届かない場合は、最近の夜から学習した入眠時間を使用します。
3. Apple Watchは予測した起床ウィンドウでSmart Alarmセッションを開始し、動きと心拍を評価します。
4. 条件が揃わなくてもウィンドウ終端で安全アラームが鳴ります。

HealthKitの睡眠サンプルが書き込まれる時刻はOSとデータ提供元が決めるため、一般の第三者アプリが夜通しリアルタイム入眠検知を保証することはできません。また、予約済みWatchセッションの変更はWatchアプリがアクティブな間だけ許可されます。このため、UIでは「検知済み」と「予測中」、さらに「Watch確認待ち」と「Watch準備完了」を分けています。

公式資料:

- [Using extended runtime sessions](https://developer.apple.com/documentation/watchkit/using-extended-runtime-sessions)
- [HKCategoryValueSleepAnalysis](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis)
- [AlarmKit](https://developer.apple.com/documentation/alarmkit)

## プロジェクト構成

```text
NagiSleep/
├── NagiApp/           iPhone UI、HealthKit、AlarmKit、Watch同期
├── NagiWatchApp/      Watch UI、Smart Alarm、モーション・心拍監視
├── NagiCore/          共有モデル・判定ロジック・ユニットテスト
├── Config/            Bundle ID、バージョン、ビルド設定
├── Docs/              設計、実機テスト、リリース資料
└── Tools/             プロジェクト生成・検証スクリプト
```

詳細は [Docs/ARCHITECTURE.md](Docs/ARCHITECTURE.md)、実機確認は [Docs/TEST_PLAN.md](Docs/TEST_PLAN.md)、公開前の作業は [Docs/RELEASE_CHECKLIST.md](Docs/RELEASE_CHECKLIST.md) を参照してください。

## プライバシー

Nagiは睡眠区分と心拍を読み取り専用で利用します。履歴はHealthKitから都度読み取り、アプリが永続化するのは設定と進行中セッションだけです。アカウント、広告SDK、分析SDK、独自サーバー通信はありません。

公開用の文案は [PRIVACY_POLICY.md](PRIVACY_POLICY.md) にあります。リリース前に運営者名・連絡先・公開URLを確定してください。
