# Tables clean-up: run-through

Local copy (local database, localhost only, test wallet, sign-in code shown on screen). No real text was sent: the SMS provider was blocked or redirected to a local stub. Phone screens are 390 x 844 at 2x; portal screens are 1280 wide. `-en` English, `-my` Myanmar. Walked at commit 5fcda3c (apps built from that tree; later commits not included). Full findings and defects: `.superpowers/sdd/2026-12-03-tables-clean-up/task-12-report.md`.

Shots with `large` in the name use 2x text size.

Re-walk (HEAD e9ce3ec, apps and API rebuilt from that tree, local database, sign-in code shown on screen, SMS guarded): shots 02, 15, 16, 17, 41-44, 50, 60-66, 81-83, 85, 86 were replaced; 22, 33, 34, 49, 49b, 53, 67, 68 were added. Portal and phone shots are at 2x pixel density.

## A. Host send flow (buyer app)
- 01 your places card, 02 my places, 03 send screen with nothing ticked (en only)
- 04 warning when sending all places, 05 paste list, 06 rows filled
- 07 name with a phone number refused, 08 own number refused, 09 empty rows refused
- 10 message sheet, 11 message sheet for one place
- 12 take-back confirm, 13 after take-back, 14 send-to sheet
- 15 Change name sheet, 16 wrong number refused, 22 the error clears while the right number is retyped, 17 saving an unchanged name just closes the sheet
- 02 my places now shows the Opened pill
- 18 give-away warning, 19 given-away row, 20 tickets list after sending, 21 guest ticket

## B. Cut-off
- 30 portal cut-off setting, 31 my places "changes close", 32 my places after the cut-off
- 33 new event form with "Close changes to shared places" at 24 hours and passing-on off, 34 the saved event reopened: both values kept

## C. Door app offline and notice (crew app)
- 40 offline scan accepted (en), 41 notice (new title, "I've seen this", capital reason), 42 scan attempt while the notice is up (en), 43 after restart (en), 44 dismissed (en), 45 held while a result card is open (en), 46 before menu (en), 47 second door shows banner only (en), 48 activity after the second door (en)
- 49 a code typed right after dismissing the notice, without tapping the field: nothing happened (known defect); 49b the same code after tapping the field works (control)

## D. Refund and cancellation notices
- 50 host refund notice (order with a sent place: says the sent places are no longer valid), 53 host refund notice with nothing sent (no such sentence), 51 guest refund notice, 52 host event-cancelled notice

## E. Portal map editor
- 60 before, 61 drag onto another table, 62 overlap (real seat total, message names both tables, problems box below the map) and save disabled, 63 after undo, 64 Escape during drag, 65 moved to free space, 66 saved and reloaded, 67 a table labelled A"1 dragged onto another, 68 the same table dragged off again (editor not stuck)

## F. Payouts and SMS ceiling
- 70 portal payouts, 71 organizer app payouts, 72 admin "texts per day", 73 and 74 "Also text guests" tick (second API on a throw-away DB, stubbed provider)

## G. 2x large text
- 80 send hint, 81 send-all warning, 82 and 83 my places, 84 door notice, 85 and 86 organizer payouts

Where only `-en` exists for a number, the Myanmar capture was not taken.
