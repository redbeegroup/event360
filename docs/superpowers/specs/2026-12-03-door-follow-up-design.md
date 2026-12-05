# Door app follow-up — design (short)

Date: 2026-12-03. Status: approved and built (on dev; prod when the owner asks).

Closes the door leftovers recorded in `2026-12-03-tables-clean-up-design.md`. Door app only (`mobile/apps/crew_app`).

## Must not happen

Any change to the valid/invalid decision, the queue item, the upload body or the notice; a soft keyboard appearing
for staff who only use the camera; the lookup screen losing its own field's focus to the scan screen.

## Approach

One sensible way for each item (the alternatives were rejected: restoring focus after the fact leaves a gap while a
card shows; clearing marks on a timer guesses at the network).

1. **Typed codes are never lost.** Once staff have used the code field on the scan screen, a tap elsewhere on that
   screen does not take its focus (the field's tap-outside action does nothing while it is in use). Focus still
   moves when staff choose another control or screen, and the notice still takes it and gives it back.
2. **No second offline accept after a dropped connection.** The marks of an uploaded batch stay until a ticket
   list generated after that upload has been saved (in memory and in storage), instead of going as soon as the
   upload answers. Counts must not double: a ticket the list already shows as checked in is counted once.
3. **Device name.** Find where a name typed with an event code is replaced by "Crew device" and keep the typed name.
4. **Screen reader on the web build.** Time-boxed investigation (two hours) of why the code field loses focus
   after each typed scan with web accessibility on. Fix if it is ours; if it is the framework's, record it and stop.

## Checks

Tests first for 1–3; independent review of the diff; a browser walk with mouse and touch (typed code while a result
card shows; offline accept, upload, connection dropped before the new list, same ticket refused offline).
Dev first; prod when the owner asks.

## Built: what changed during the build

Screenshots of the browser walk: `docs/design/door-follow-up/`. Door app tests: 217.

- **Item 2** uses no clocks: each event counts its upload answers, and a list clears the marks of the uploads that
  had answered before its fetch started. The record of uploaded marks is stored beside the marks; a mark with no
  queued scan and no record is cleared by the first list after a restart.
- **Added from review:** an undo fetches a fresh list at once (so re-entry is possible straight away); a late, older
  list can no longer overwrite a newer saved one, and a list is always saved under its own event (it could be saved
  under another event's key after a switch).
- **Item 3:** the cause was the name field coming up empty after changing the gate or signing in again with the
  code; the app remembers the last name typed on the device. "Crew device" itself is never remembered.
- **Item 4 (not fixed):** with web accessibility on, the web framework's own text field loses focus after the first
  Enter; a one-field app outside our code does the same. Nothing changed for it.

## Known and left for later

- (Closed 5 Dec, owner's choice.) A finger tap outside the code field now puts the on-screen keyboard away and the
  field stops being "in use" until tapped again; a mouse click still keeps it, and so does a finger tap while a
  result card is showing. Cost: a phone with a paired handheld scanner must tap the field again after tapping
  elsewhere (also after opening Find guest by finger). Checked by widget tests only, not in a browser or on a phone.
- Marks of scans the server rejected stay until the next list (the table's arrived count can be one high for up to
  two minutes).
- Screen reader on the web build: every typed code after the first is lost until the field is clicked again.
- Walked in a desktop browser with mouse and emulated touch, not on real phones or handheld scanners.
