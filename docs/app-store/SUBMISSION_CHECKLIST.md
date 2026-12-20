# Final submission checklist: Newbee 1.0

Written 2026-12-16. It replaces the earlier resubmission checklists. Work top to bottom and submit
once, with everything in place. Apple has warned that repeated rejected submissions get longer
reviews, so nothing should be left for "next time".

Claude never submits. Every step in App Store Connect is yours.

The texts to paste are in [LISTING.md](LISTING.md) (product page) and
[APP_REVIEW_NOTES.md](APP_REVIEW_NOTES.md) (notes, reply to Apple, video shot list). The privacy
answers are in [PRIVACY_LABELS.md](PRIVACY_LABELS.md).

## A. Before you open App Store Connect

1. - [ ] **Merge the pull request that carries this checklist.** It also updates the privacy and
         support pages and two permission texts in the app. After the Pages workflow finishes,
         open <https://robby-jones.github.io/Newbee/privacy.html> and
         <https://robby-jones.github.io/Newbee/support.html> and check both say
         "Share with your partner" (not "Sharing").
2. - [ ] **Start a new TestFlight build** from Actions → TestFlight → Run workflow, branch
         `main`, after step 1. The build to submit is the one with the **highest number** once it
         shows as ready in TestFlight (usually 5 to 15 minutes after the workflow finishes).
3. - [ ] **Confirm the CloudKit schema is in Production.** Actions → CloudKit schema → Run
         workflow on `main`. It should report nothing left to deploy. If it lists changes, deploy
         them in CloudKit Console → Deploy Schema Changes. Sharing and On-Call Shift fail for the
         reviewer if this is missing.
4. - [ ] **Test that exact build on two iPhones with two Apple Accounts** (yours and your wife's):
   - [ ] Fresh install on one phone: Settings → iCloud shows Sync with iCloud **off**.
   - [ ] Turn sync on, Settings → Share with your partner, accept on the other phone.
   - [ ] A feed logged on one phone appears on the other, including one ended from the Lock Screen.
   - [ ] "Start on-call" (with an end time) on one phone shows "Your partner is on call" on the
         other, and Take over works.
   - [ ] A feeding reminder rings only on the on-call phone.
   - [ ] Live Activity on the Lock Screen and Dynamic Island works; the Home Screen widget shows
         the time since the last feed; in a car with CarPlay (iOS 26), a running feed shows on the
         CarPlay Dashboard.
   - [ ] Settings → Notifications: the button reads "Set up notifications for reminders" and
         opens the iOS prompt.
5. - [ ] **The support inbox works.** Send a test email to newbee.app.help@gmail.com and confirm it
         arrives. Apple checks that the support contact is real.
6. - [ ] **Take one iPhone screenshot for shot 3**: lock the phone between feeds so the Lock Screen
         shows the dark "since last feed" card, and press side button + volume up. Send it in
         the project thread and it gets framed like the others. Until then, submit without shot 3.
7. - [ ] **Record the demo video** on two iPhones (shot list in APP_REVIEW_NOTES.md, section 3).
         Keep it under 500 MB; trim in Photos if needed.
8. - [ ] **Fill in the reply**, only if you still need to send one (APP_REVIEW_NOTES.md,
         section 2): replace `[ONE OR TWO SENTENCES ...]` with your own words.
9. - [ ] **Check the framed screenshots** (project files `app-store/screenshots-framed/` and
         `newbee-screenshots-framed.zip`). Every screen should match what the new build shows.

## B. Select the latest build

1. Go to <https://appstoreconnect.apple.com> → **Apps** → **Newbee**.
2. In the left sidebar, under **iOS App**, click **1.0**.
   - If it says **Waiting for Review**: open **App Review** in the sidebar, open that submission,
     click **Remove from Review**. The version becomes editable again.
   - If it says **Rejected**: it is already editable.
   - Do not create a version 1.0.1. Version 1.0 is the one to finish.
3. Scroll to the **Build** section. Hover over the current build and click the red **–**.
4. Click the blue **+** next to "Build", select the **highest number** from step A2, click
   **Done**. If it isn't listed, it is still processing; check the TestFlight tab.
5. Encryption: nothing to answer, the app already declares it uses none.
6. Click **Save** (top right). Check the Build row shows the new number and the bee icon.

## C. Product page

On **App Information** (sidebar):

- [ ] **Name:** `Newbee: Nursing Timer & Log`
- [ ] **Subtitle:** `Feeds from your Lock Screen`
- [ ] **Category:** Health & Fitness, secondary Lifestyle.
- [ ] **Content Rights:** does not contain, show or access third-party content.
- [ ] **Age Rating → Edit:** answer every question, including the newer sections (In-App
      Controls, Capabilities, Medical or Wellness Topics, and the social media questions added
      in 2026). Suggested answers: every content and violence question **None**; Medical or
      Wellness Topics **None** (Newbee logs feeds and gives no medical advice; if you'd rather
      be cautious, "Infrequent" keeps it at 4+ in most cases, check the result screen);
      Parental Controls and Age Assurance **No**; Unrestricted Web Access, User-Generated
      Content, Messaging and Chat, Advertising, Gambling and Contests **No**; social media
      **No** (partner sharing is a private log between two people the user picks). The result
      should say **4+**. If it shows anything higher, stop and ask before saving.
- [ ] **Save.**

On the **1.0** version page:

- [ ] **Screenshots**, "iPhone with Dynamic Island (medium display)" tab: delete every old
      screenshot, then drag in the files from `newbee-screenshots-framed.zip` in number order
      (01, 02, 03 if you have it, 04 to 10). Skip the iPhone Duo, iPad and Apple Watch tabs.
- [ ] **App Preview video:** none (optional; the demo video goes to App Review, not here).
- [ ] **Promotional Text**, **Description**, **Keywords:** paste from LISTING.md. Copy only the
      text inside the quote block, without the `>` marks.
- [ ] **Support URL:** `https://robby-jones.github.io/Newbee/support.html`
- [ ] **Marketing URL:** `https://robby-jones.github.io/Newbee/` (optional)
- [ ] **Copyright:** `2026 Robby Jones`
- [ ] **What's New:** not shown for a first version.

On **Pricing and Availability**: Free, all countries and regions. Nothing to change.

## D. App Privacy

- [ ] **Privacy Policy URL:** `https://robby-jones.github.io/Newbee/privacy.html`
- [ ] **Data Collection** stays **"No, we do not collect data from this app."** Open the page
      and confirm the summary says **Data Not Collected**.

## E. App Review Information (bottom of the 1.0 page)

- [ ] **Sign-in required:** unchecked.
- [ ] **Contact:** your name, phone and email.
- [ ] **Notes:** replace the whole field with the text in APP_REVIEW_NOTES.md, section 1.
- [ ] **Attachment:** add the demo video from step A7.
- [ ] **Version Release:** Manually release this version.
- [ ] **Save.**

## F. Submit

- [ ] Only if Apple's last message on the 4.3(a) rejection has no reply from you yet:
      **App Review** → open that submission → **Reply** with APP_REVIEW_NOTES.md, section 2.
- [ ] Read the 1.0 page once more from top to bottom. Every screenshot matches the build, every
      field is filled, no red warnings.
- [ ] Click **Add for Review**, then **Submit to App Review** (or **Resubmit to App Review**).
- [ ] Expect several days: the account is flagged for extended review. Don't resubmit while it
      waits; you'll get an email when the status changes.

## G. After the verdict

- **Approved:** you chose manual release, so it waits as "Pending Developer Release". Click
  **Release This Version** when you're ready.
- **Rejected again under 4.3:** don't resubmit. Use the App Review Board appeal link in the
  rejection message and ask for a phone call.
- **Any other rejection:** paste the message in the project thread and a fix gets prepared.

## Risks to acceptance, most serious first

1. **The reviewer can't see On-Call Shift on one phone.** It needs a partner on a second Apple
   Account. It is the main argument against "spam", so the two-phone video and the step-by-step
   notes matter most.
2. **4.3(a) is a judgment call.** A better page and a real differentiator improve the odds, but
   nobody can promise acceptance.
3. **CloudKit schema not in Production.** Step A3 covers it.
4. **Page and build out of step.** The description promises the Home Screen widget, CarPlay and the rhythm
   curve. Submitting a build older than the one from step A2 is a rejection under 2.3.
5. **Screenshots that don't match the app.** Use only the new framed set. The older
   `newbee-screenshots-captioned.zip` shows the old Night Shift card.
6. **Another app's name inside Newbee.** The import screen says "Huckleberry". Naming an app to
   import its file is normally accepted, and the notes say Newbee isn't affiliated. Keep that
   name out of the name, subtitle, keywords and description.
