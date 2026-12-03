# Door app follow-up — design (short)

Date: 2026-12-03. Status: approved by the owner; build in progress.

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
