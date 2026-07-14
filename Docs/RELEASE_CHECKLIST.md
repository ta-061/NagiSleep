# App Store release checklist

## Identity and signing

- [ ] Clear the “Nagi” name and icon for trademark / App Store conflicts.
- [ ] Replace `com.example.NagiSleep` IDs in `Config/Base.xcconfig`.
- [ ] Select the production Developer Team for both targets.
- [ ] Register the iOS app and companion Watch app Bundle IDs.
- [ ] Confirm HealthKit, HealthKit Background Delivery, and Time Sensitive Notifications on the iOS App ID.
- [ ] Confirm HealthKit and Smart Alarm Background Mode on the Watch target.
- [ ] Create App Store distribution profiles or verify automatic signing.

## Product behavior

- [ ] Complete every case in `Docs/TEST_PLAN.md` on physical devices.
- [ ] Archive with the Release configuration and run Validate App.
- [ ] Confirm AlarmKit on iOS 26 and the local-notification fallback on iOS 18.
- [ ] Run a full overnight test for at least seven nights across multiple testers.
- [ ] Measure Watch energy use with Instruments and review runtime invalidations.
- [ ] Confirm no duplicate alarm after a Watch smart wake.
- [ ] Confirm iPhone-to-Watch handoff retains the independent iPhone hard-deadline alarm after Watch acknowledgement.
- [ ] Confirm Watch unavailable/reservation-failed cases retain the iPhone safety alarm and show the correct state.
- [ ] Confirm Watch-started plans also create the matching iPhone hard-deadline alarm after synchronization.
- [ ] Verify the two-hour Core Motion cap, 30-second reduction, raw-sample non-retention, and no middle-of-night app loop.
- [ ] Verify the 30% Watch battery gate and the manual Sleep Focus guidance.
- [ ] Verify sleep-onset wording remains “detected” or “estimated,” never a medical diagnosis.

## Store content

- [ ] Finalize localized name, subtitle, keywords, description, and release notes.
- [ ] Capture required iPhone and Apple Watch screenshots on current devices.
- [ ] Host the final privacy policy at a public HTTPS URL.
- [ ] Provide a public support URL and monitored support email.
- [ ] Replace the placeholder operator/contact fields in `PRIVACY_POLICY.md`.
- [ ] Complete age rating and Health & Fitness category information.
- [ ] State clearly that Nagi is a wellness app, not a medical device.

## App privacy and review notes

- [ ] Re-audit the binary for new SDKs or network calls before answering App Privacy.
- [ ] If data remains strictly on device and is not transmitted to the developer, verify whether “Data Not Collected” is still the accurate App Store Connect answer under the current definitions.
- [ ] Explain HealthKit usage, Smart Alarm background execution, and the safety fallback in Review Notes.
- [ ] Provide review steps and, if requested, a shortened test configuration that does not change production behavior.
- [ ] Confirm the privacy manifest requirements for every linked third-party SDK; this project currently links none.
- [ ] Complete export-compliance questions; Nagi contains no custom cryptography.

## Operational readiness

- [ ] Add a support process for missed-alarm reports that captures model, OS, permission state, battery, and runtime invalidation reason without requesting raw health data.
- [ ] Define a staged rollout and rollback threshold.
- [ ] Monitor App Store crashes, hangs, and energy reports after release.
- [ ] Never remotely change wake thresholds without a versioned test and release note.
