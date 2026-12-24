# TestFlight release (internal testing)

The first release has Health and 一念 only. 钱袋 and 家当 are hidden. Health and 一念 data lives in Supabase, so the phone holds only the in-progress training draft. Testers are added as internal testers, so there is no Beta App Review and no privacy policy URL is needed.

## Once

1. Join the Apple Developer Program (Individual, 99 USD/year).
2. In Xcode → Settings → Accounts, add the same Apple Account. Select the paid team in each of the targets PRP, PRPWidget, PRPTests and PRPUITests (Signing & Capabilities).
3. Bundle IDs:
   - App: `com.personal.prp`
   - Widget: `com.personal.prp.PRPWidget`
   - App Group: `group.com.personal.prp`
   - If Xcode says an ID is taken, change all three to one prefix of your own. The App Group is in `PRP/PRP.entitlements`, `PRPWidget/PRPWidget.entitlements` and `WidgetSnapshot.swift` (`appGroup`).
4. In App Store Connect → Apps → ＋ New App, choose iOS, name PRP, primary language Chinese, Bundle ID `com.personal.prp`, and SKU `prp`.
5. `.env` must hold the real `SUPABASE_URL` / `SUPABASE_ANON_KEY`. Run `python3 scripts/sync_env.py` before archiving. Without it the App says 「App 还没有连上服务器」.

## Every build

1. Raise the build number (target PRP → General → Build, `CURRENT_PROJECT_VERSION`). Every upload needs a new one. Change the version (`MARKETING_VERSION`, now 1.0) only for a real new version.
2. Choose the destination **Any iOS Device (arm64)**, then Product → Archive.
3. In the Organizer, choose Distribute App → TestFlight Internal Only (or App Store Connect) → Upload.
4. `ITSAppUsesNonExemptEncryption = NO` is in `PRP/Info.plist`, so App Store Connect does not ask about encryption. The App uses only HTTPS.
5. Processing takes a few minutes to half an hour. Then the build shows in TestFlight for the internal group.

## Testers

1. In App Store Connect → Users and Access, invite each tester's Apple Account email.
   - Give the smallest role (e.g. Customer Support).
   - Under App access, choose PRP only.
2. After they accept, add them to the TestFlight internal group. They install **TestFlight** from the App Store and then PRP.
3. Create one invite code per person in the admin page (`cd admin && python3 -m http.server 8787`). They register in the App with it.
4. Each build expires after 90 days.

## Check on a real phone before inviting others

- Log in, register with an invite code, log out, log in again, and delete the account (in the admin page, the user and their data are gone).
- Add a training, a meal and a 一念. They show under 查看 in the admin page.
- Turn on Airplane mode, start a training and record sets. Turn it off and tap 完成: the training is saved. With Airplane mode still on, 完成 says the training stays in progress.
- Kill the App during a training, reopen it: the training is paused, not lost.
- The widget shows today's data.
