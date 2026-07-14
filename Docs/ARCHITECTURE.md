# Architecture

## Design goals

Nagiは「寝る前の操作が短い」「朝に鳴らない失敗を最小化する」「HealthKitを医療診断のように扱わない」の3点を中心に設計しています。iPhoneとWatchのどちらか一方が一時的に利用できなくても、起床ウィンドウ終端のアラーム経路を残します。

## Components

### NagiCore

Foundationだけに依存するローカルSwift Packageです。iOS、watchOS、macOSで同じロジックをコンパイルできます。

- `SleepPlan`: 睡眠時間、スマート起床ウィンドウの範囲と時刻計算
- `SleepSession`: 予測入眠・検知入眠・状態遷移
- `SleepOnsetEstimator`: 最近21夜を使う外れ値に強い入眠時間推定
- `MotionOnsetDetector`: 30秒動作量から持続した静止を探す、低信頼度の入眠参考値
- `SmartWakeAnalyzer`: 動き、心拍変化、起床終端を扱う説明可能な判定器
- `SleepMetrics`: 睡眠時間、効率、起床時刻の規則性
- `ConnectivityModels`: iPhone / Watch間のCodableメッセージ

### iPhone app

- `AppModel`: UI状態とユースケースの統括
- `HealthKitService`: 読み取り許可、背景更新、睡眠区分の取得・重複区間統合
- `AlarmCoordinator`: iOS 26 AlarmKit、旧OSのローカル通知、安全アラームの差し替え
- `PhoneWatchConnectivity`: 有効化待ち送信キュー、最新application context、Watchイベント
- `LocalStore`: 設定、進行中セッション、直近の入眠参考値をUserDefaultsへ保存

### Apple Watch app

- `WatchSessionModel`: Watch起点の開始、iPhoneセッションのSmart Alarm引き継ぎ、補正保留、同期競合の解決
- `SmartAlarmRuntimeController`: Smart Alarm予約・復元・通知・状態遷移
- `WatchMotionMonitor`: 5 Hzのdevice motionから1秒ごとの正規化RMSを生成
- `WatchSleepOnsetRecorder`: Core Motionのシステム記録を最長2時間だけ依頼し、後から30秒要約へ縮約
- `WatchHealthMonitor`: HealthKitの直近・更新心拍を取得
- `WatchSafetyAlarm`: ウィンドウ終端の独立したローカル通知

## Session flow

```text
User starts sleep on Watch
        │
        ├─ create SleepSession from learned latency
        ├─ schedule Watch Smart Alarm at windowStart
        ├─ schedule Watch safety notification at windowEnd
        ├─ ask Core Motion to record at most the first two hours
        └─ send session to iPhone
                     │
                     ├─ display the same session
                     ├─ schedule an independent phone safety alarm
                     └─ observe HealthKit sleep samples
                                  │
                     actual onset arrives (best effort)
                                  │
                     move the phone safety alarm and request Watch correction

First two hours after start
        │
        ├─ Core Motion records while Nagi is suspended
        ├─ Nagi later reduces raw samples to 30-second activity epochs
        ├─ sustained quiet becomes a low-confidence onset clue
        └─ current alarm does not move; future estimates may use the clue

After recording and before windowStart
        │
        └─ no continuous Nagi monitoring

At windowStart, watchOS relaunches Nagi
        │
        ├─ restore WKExtendedRuntimeSession in app delegate
        ├─ sample movement + available heart rate
        ├─ light moment / natural awakening ──> repeating haptic
        └─ no qualifying moment by windowEnd ─> repeating haptic

User starts sleep on iPhone
        │
        ├─ first schedule a phone safety alarm
        ├─ publish the same session plus a Smart Alarm request
        └─ wait for an acknowledgement from Watch
                     │
          Watch app opens / is active
                     │
                     ├─ schedule Watch Smart Alarm + safety notification
                     ├─ acknowledge the exact session ID
                     └─ phone keeps its independent hard-deadline alarm

          Watch unavailable or reservation fails
                     │
                     └─ retain the already scheduled phone safety alarm
```

## Smart-wake decision

The classifier is intentionally deterministic and on-device. It does not label a medical sleep stage.

- 90-second rolling buffer
- 45-sample feature window after a 20-sample calibration period
- movement score favors small but present wrist motion
- pulse score measures rise from the local baseline when fresh samples exist
- three consecutive high-movement observations indicate natural awakening
- five consecutive combined scores above 0.62 indicate a lighter moment
- `windowEnd` always returns a wake decision

Thresholds are isolated in `SmartWakeAnalyzer` and covered by unit tests. Real-device tuning must use consenting testers and preserve the hard end boundary.

## Reliability layers

Watchが予約を保持するモードは、公式Smart Alarm runtimeの繰り返し振動と、同じWatch上の終端ローカル通知の2経路です。さらにiPhoneにも同じセッションIDの終端アラームを残します。早いタイミングでWatchが振動し、そのイベントがiPhoneへ届いた場合は、両端末の終端アラームを取り消します。通信が遅れた場合はiPhone側が終端で鳴ることを、電源切れに対する安全側の挙動として許容します。

iPhone開始時は、iOS 26以降のAlarmKitまたは旧OSのTime Sensitiveローカル通知を先に予約します。Watchは同じセッションIDのSmart Alarm予約に成功した後、`smartAlarmReady`を返して所有権を引き継ぎますが、iPhoneの終端アラームは維持します。引き継ぎ後のユーザーキャンセルはWatchで行い、その正確なセッションIDをiPhoneにも伝えます。

Watchのバッテリーが30%未満と判明している場合は、新しいSmart Alarm予約を開始しません。iPhone開始プランならiPhone安全アラームを維持し、充電後の再試行を案内します。睡眠集中モードは公開APIからアプリが直接オンにできないため、UIで就寝前の手動設定を案内します。

`WCSession.isReachable`は「現在、両アプリ間で即時メッセージを送れる」ことしか示しません。ペアリング、コンパニオンアプリの有無、最新application context、Smart Alarm予約状態を別々に保持し、UIの「利用可能」「通信中」「確認待ち」「準備完了」へ対応させています。設定とセッションはapplication context、Watchからの確認・完了イベントはdurable user infoを正経路とし、live messageは表示を速める補助経路です。

Device shutdown, exhausted battery, disabled alarms, or an uninstalled app cannot be bypassed by an App Store app and must be covered in user guidance.

## Privacy boundary

No application code opens a network connection. HealthKit samples remain in HealthKit. Core Motionの生サンプルはNagiの永続領域へ保存せず、Watch上で30秒要約へ縮約し、判定後はその要約も破棄します。ローカル保存するのは設定、進行中セッション、直近21件までの派生した入眠参考値です。WatchConnectivity is limited to the user's paired devices. There is no CloudKit container, account identifier, analytics SDK, or advertising identifier.
