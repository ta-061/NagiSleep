# Real-device test plan

Smart Alarm, HealthKit background delivery, haptics, paired notification routing, and battery behavior cannot be accepted from Simulator tests alone. Complete this plan on release hardware for every App Store candidate.

## Recommended matrix

- Current iOS / watchOS on a recent Apple Watch
- Minimum iOS 18 / watchOS 11 supported device
- iOS 26 or later for AlarmKit
- Japanese and English device language
- 24-hour and 12-hour time formats
- Light and dark appearance, largest Dynamic Type, VoiceOver

## Functional cases

### First run and permissions

- Fresh install presents all three onboarding pages.
- Health and alarm prompts only follow the explanatory page.
- Denying either permission leaves the app usable and shows a clear recovery path.
- Re-enabling permissions in Settings changes readiness after returning.
- No Health data is written by Nagi.

### Exact schedule

- Start at a controlled time with 7 hours and ±10 minutes.
- Confirm target = effective sleep onset + 7 hours.
- Confirm window start = target −10 minutes and end = target +10 minutes.
- Repeat with ±5 and ±15 minutes, and 4-hour / 12-hour limits.
- Cross midnight, month end, year end, daylight-saving transitions, and a time-zone change.

### Watch start and recovery

- Start directly on Watch and confirm iPhone displays the same session.
- Start on iPhone while the Watch app is active; confirm the iPhone first shows “waiting,” the Watch schedules the exact same session, then both show Watch ready.
- Confirm the iPhone safety alarm exists before the Watch acknowledgement and remains scheduled after `smartAlarmReady` for the same session ID.
- Start on iPhone with the Watch app closed; confirm the iPhone fallback remains and opening Nagi on Watch completes the handoff.
- Disable Wi-Fi/Bluetooth temporarily or make Watch unavailable; confirm the session remains usable as an iPhone safety alarm and does not show a false “ready” state.
- Force a Watch reservation or permission failure; confirm the failure reaches iPhone and its fallback remains scheduled.
- With Watch below 30%, confirm a new Smart Alarm is blocked with a charge warning while an iPhone-started safety alarm remains scheduled.
- Confirm a Watch-owned plan can only be ended on Watch; before handoff, a phone-owned fallback can be ended on iPhone.
- Leave Nagi, lock both devices, and confirm watchOS relaunches it at window start.
- Force-quit the UI before the window and verify the scheduled system session behavior.
- Disable Background App Refresh and confirm the error plus safety alarm behavior.
- Relaunch each app in both orders and confirm there is no “WCSession has not been activated” warning and the latest state converges.

### Smart wake

- During a shortened internal test window, keep the wrist still and confirm no early haptic before the hard boundary.
- Introduce sustained small movement and confirm a haptic inside the window.
- Introduce clear waking movement and confirm natural-awakening behavior.
- Verify repeating haptics and the system Stop action while Nagi is in the background.
- Verify the in-app Stop button while Nagi is active.
- Confirm the Watch safety notification is cancelled after a smart wake.
- At the hard boundary, confirm the runtime haptic wins by a few seconds and no duplicate notification appears.
- Confirm a Watch-started plan registers the matching iPhone hard-deadline alarm after its event reaches iPhone.
- Confirm an iPhone-started plan retains its iPhone hard-deadline alarm after Watch acknowledgement.
- Confirm an early Watch alarm event cancels the iPhone hard-deadline alarm when connectivity is available.
- Delay connectivity after an early Watch alarm and confirm a later iPhone hard-deadline alert is treated as the intentional safety fallback.

### Sleep onset correction

- Start with Watch active and confirm Core Motion recording is requested for no more than the first two hours.
- Reopen Nagi after at least 24 minutes and confirm processing produces only 30-second summaries and never persists raw samples.
- Feed sustained awake-like motion followed by at least 20 minutes of quiet and confirm a low-confidence onset clue is saved for future nights.
- Confirm the motion-only clue never moves the current session's already reserved wake window.
- Confirm a later matching Health sleep record supersedes the motion-only clue in the learned estimate.
- Deliver a Health correction more than five minutes after its corrected window end and confirm Nagi does not create a surprise immediate alarm.
- Confirm no Nagi sensor loop runs between the two-hour recording end and the wake-window start.
- Supply a HealthKit sleep sample after session start and confirm “detected” replaces “estimated.”
- For either start origin, confirm the iPhone safety alarm moves by the same offset.
- After Watch handoff, keep Watch foreground-active and confirm a still-scheduled Watch window is replaced and re-acknowledged.
- After Watch handoff with Watch inactive, confirm the UI remains explicit about pending correction and the known-working Watch schedule is not silently deleted.
- With HealthKit delayed until morning, confirm the learned-latency schedule and safety alarm remain intact.

### Alarm fallbacks

- iOS 26: inspect AlarmKit authorization, Lock Screen presentation, sound, and stop.
- iOS 18+: verify the time-sensitive notification fallback.
- Verify paired Watch routing with iPhone locked and unlocked.
- Test Focus, silent mode, low-power mode, airplane mode, and no network.
- Confirm the app explains that Sleep Focus must be enabled manually and does not claim to toggle it through a private API.
- Confirm cancellation on the current owning device removes that mode's Nagi alarm.

### History and quality

- Compare seven nights with Apple Health totals and stage order.
- Add overlapping samples from another source; total duration must not double.
- Test an empty Health store, one night, 14 nights, and 45 nights.
- Inspect all screens at 40/41/44/45/49 mm Watch sizes.
- Run Instruments Energy Log through a complete 30-minute Smart Alarm session.
- Measure energy for the first two-hour system motion recording and verify there is no app-owned continuous loop.
- Confirm motion sampling is 5 Hz and UI evaluation is 1 Hz.

## Release evidence

Record for each candidate:

- app version and build
- iPhone / Watch model and OS
- exact requested and observed alarm times
- runtime invalidation reason, if any
- battery percentage before and after
- screenshots of scheduled, monitoring, and alarm states
- pass/fail and a linked issue for every failure
