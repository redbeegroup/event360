# Door app follow-up: browser walk

These screenshots come from the crew web build at commit 53c20c2. The walk was done on 2026-12-03 in Chromium, driven by Playwright, at 390×844 with deviceScaleFactor 2. Web semantics were off.

The setup:
- The local API ran against the local database, with the SMS guard preload on and the `sms` setting disabled. No SMS left the machine.
- Typed codes are 8-character ticket codes of the walk's door event.
- Every check-in made during the walk was undone afterwards.

## W1: a typed code while an ACCEPTED card still shows (PASSED, mouse and touch)

**Steps:** tap the code field, type a code and press Enter. An ACCEPTED card appears. Click or tap the camera area, then type the next code and press Enter.

**Result:**
- The field kept its focus: `document.activeElement` stayed INPUT.
- The next code was sent: a search followed by a check-in answered ACCEPTED, and its card replaced the first one.
- The build before the fix lost focus to FLUTTER-VIEW on the click, and the second code was never sent.

**Screenshots:**
- `w1-mouse-1-accepted-card.png`: the first card is showing.
- `w1-mouse-2-next-code-sent.png`: the next code's card, after a mouse click on the camera area.
- `w1-touch-2-next-code-sent.png`: the same, after a touch on the camera area.

## W2: connection dropped between the upload and the new list (PASSED, English and Myanmar)

**Steps:**
1. Go offline and accept a guest by typed code. The card shows "Checked offline".
2. Go back online. The upload answers ACCEPTED.
3. Cut the request for the ticket list that follows the upload (the network test aborts it).
4. Go offline again and type the same code.
5. Restore the network. The next list arrives about 2 minutes later.
6. Go offline and type the same code again.

**Result:**
- **Step 4:** the device answered "Already checked in". The device's offline mark was still stored, and the saved list still said VALID.
- **After step 5:** the mark was gone. The saved list says CHECKED_IN, generated after the upload.
- **Step 6:** the device answered "Already checked in" from the list. The line has no gate, because it comes from the list rather than from the device's own mark.
- The attendance count stayed at 6 / 10 throughout, so the guest was counted once.

**Screenshots:**
- `w2-1-offline-accepted.png`: step 1.
- `w2-2-same-code-refused-offline.png` and `w2-2-same-code-refused-offline-my.png` (Myanmar): step 4.
- `w2-3-checked-in-from-list.png`: step 6.

## W3: device name (PASSED)

**Steps and results:**
- Redeem the code with "Gate tablet 7" typed as the device name, then choose "Change event or gate". The name field holds "Gate tablet 7" (`w3-1-change-gate-name-kept.png`).
- Change only the gate. The device becomes "VIP entrance · Gate tablet 7".
- Sign out, then open "Event code". The name field holds "Gate tablet 7" (`w3-2-sign-in-again-name-kept.png`).
- Sign in with the code only. The device is again "Gate tablet 7".
- On a fresh device, redeem with no name typed. The device is called "Crew device", but at the gate setup the name field is empty and shows its label as a hint (`w3-3-no-name-typed-hint.png`).

## Not covered

- Real phones and handheld scanners.
- Web semantics on. With semantics on, the field still loses focus after each typed code. That is a Flutter web engine issue, recorded in the follow-up report.
