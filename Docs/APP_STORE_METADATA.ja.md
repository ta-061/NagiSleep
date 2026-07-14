# App Store metadata draft (Japanese)

## Name

Nagi – スマート睡眠アラーム

## Subtitle

眠ってから、起きやすい時間に

## Promotional text

目標は「眠ってから7時間」。Apple Watchが起床時刻の前後で、自然に近い目覚めを探します。

## Description

Nagiは、入眠時刻から考えるシンプルな睡眠・アラームアプリです。

「7時間眠りたい」と設定して、寝る前にiPhoneまたはApple Watchで開始。ペアリング済みのWatchが利用できる場合は同じプランをWatchへ安全に引き継ぎます。開始後の最長2時間だけ作る動きの参考値と、ヘルスケアの睡眠記録から普段の入眠時間を学び、設定した前後の範囲で起きやすい瞬間を探します。

主な機能:

- 眠ってからの目標睡眠時間を設定
- 前後5分・10分・15分のスマート起床
- 手首の動きと心拍変化を端末内で分析
- 条件が揃わなくても終端を守るWatch・iPhoneの独立した安全アラーム
- ヘルスケアの睡眠時間とリズムを見やすく表示
- 日本語・英語、ダークモード、VoiceOver対応

プライバシーを大切に:

Nagiはヘルスケアを読み取り専用で使います。睡眠分析はiPhoneとApple Watchの中で行い、アカウントや広告SDK、独自サーバーへの睡眠データ送信はありません。

Nagiは一般的なウェルネスを支援するアプリで、医療機器ではありません。

## Keywords

睡眠,目覚まし,アラーム,Apple Watch,スマートアラーム,睡眠記録,ヘルスケア,起床

## Review notes draft

Smart wake uses the documented watchOS Smart Alarm `WKExtendedRuntimeSession` background mode. A plan may start on Watch or iPhone. The phone keeps an independent hard-deadline alarm after the exact Watch session has been reserved. watchOS schedules a 5–30 minute monitoring session around the target wake time. The app calls `notifyUser(hapticType:repeatHandler:)` during that session and also schedules a Watch safety alarm at the window end. For up to two hours after start, `CMSensorRecorder` records accelerometer data in the system-managed store; Nagi later reduces it to 30-second activity summaries, saves only a derived low-confidence onset clue, and never moves the current night's already reserved alarm from that clue. HealthKit access is read-only and later Health sleep records take priority. No workout session or app-owned sensor loop is used for all-night background execution.

For a practical review, set the shortest allowed sleep duration or use an agreed review build with a shortened clock while preserving the same runtime path. A paired physical Apple Watch is required to validate the scheduled Smart Alarm session.
