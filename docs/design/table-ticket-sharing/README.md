# Sharing a table's tickets: run-through

Local copy (local database, test wallet, sign-in code shown on screen, no real text). Phone screens are 390 x 844 at 2x; portal screens are 1280 wide. `-en` English, `-my` Myanmar. Full findings: `.superpowers/sdd/2026-12-02-table-ticket-sharing/task-12-report.md`.

Walked at commit 332b749 (shots re-captured at commit 5fcda3c are listed in the update note below) (API and apps built from that tree). Host Ma Su Su owns table 11 (10 places, bought with the test wallet); Ko Min owns two row seats. Names in the re-captured shots differ (see `../tables-clean-up/README.md`). Names in the original shots: Zaw Zaw (existing user), Ko Aung / Ko Aung Aung, Ko Thant, Daw Mya (guests typed by the host).

Shots 62 (text tick) come from a second API on a throw-away copy of the local database where the SMS provider is pointed at a local stub; every other shot is the main local API with SMS unreadable or disabled. Shot 80 shows "(cannot decrypt, re-enter)" only because the local API's key differs from the key the shared test row was sealed with.

## Host (buyer app)
- `01-tickets-your-places-card-en / -my`: tickets list, the "Your places · 0 of 10 sent" card now sits at the top of the event group, above the tickets.
- `02-my-places-not-sent-en / -my`: My places: table picture, legend, every place "Not sent".
- `03-send-choose-4-places-en / -my`: Send places with four places ticked (from the My places button every place starts ticked).
- `04-send-paste-list-en / -my`: Paste dialog with a mixed list ("09 7900 01301 Ko Zaw", "Ko Aung 09 7812 3456", ...).
- `05-send-rows-filled-en / -my`: rows filled from the list; "09790001302, Ma Hla" lost its name (comma separates numbers).
- `06-message-sheet-en / -my`: "Places sent" sheet with the ready-made message and Share message.
- `07-my-places-after-send-en`: My places right after sending, places "Sent" with typed name and masked number.
- `20-my-places-opened-en`: a place shows "Opened" after the guest viewed the ticket.
- `21-take-back-confirm-en / -my`: confirm before taking a place back.
- `22-after-take-back-en`: place is "Not sent" again, "Place taken back" message.
- `24-send-to-sheet-en / -my`: "Send to someone else" sheet.
- `25-rename-send-to-same-number-en`, `26-after-rename-en`: a place is renamed with the Change name button (no number to retype); the row shows the new name, nothing re-sent. 26 is re-captured, 25 is not and still shows the older send-to flow.
- `27-name-with-phone-refused-en / -my`: a typed name that contains a phone number is refused with "A name can't contain a phone number" under the Name field.
- `28-give-away-warning-en / -my`: give-away-fully warning.
- `29-given-away-row-en`: "Given away" row, masked number only, no buttons.
- `29-given-away-recipient-ticket-my`: the recipient's ticket after a full give-away shows "Whole table · 400,000 MMK".
- `30-message-sheet-one-place-en`: message sheet for a single place.
- `31-send-validation-empty-rows-en`: ticked places with empty rows are refused row by row.
- `44-my-places-all-states-en / -my`: picture and rows with arrived, sent and given-away places.
- `45-tickets-list-after-sending-en / -my`: tickets list after sending: sent places left the list, card reads "3 of 9 sent".
- `70-own-number-refused-en / -my`: own number refused on the row.

## Guests (buyer app)
- `10-guest1-sign-in-code-en`, `10-guest1-inbox-en`, `10-guest1-tickets-en`, `10-guest1-ticket-from-host-en`: existing user signs in, sees the notice, the ticket and "From Ma Su Su's places"; no pass-on or cancel.
- `11-guest2-first-sign-in-code-en`, `11-guest2-finds-ticket-en`: a new number signs in for the first time and finds the ticket.
- `12-guest3-sign-in-code-my`, `12-guest3-inbox-my`, `12-guest3-ticket-from-host-my`: the same in Myanmar.
- `23-guest2-after-take-back-inbox-en / -tickets-en`: after the take-back: notice in the inbox, ticket gone.

## Door (crew app)
- `40-door-scan-hosted-place-accepted-en / -my`: accepted, "Table 11 · N of 10 here", "Guest of Ma Su Su".
- `41-door-scan-taken-back-place-refused-en / -my`: the old code of a taken-back place is refused ("out of date").
- `42-door-lookup-typed-name-en / -my`: lookup by the typed name.
- `43-take-back-checked-in-refused-en / -my`: host's take-back of a checked-in place is refused (buyer app).

## Organizer and admin
- `50-portal-attendees-en / -my`: portal attendee list: "Guest of", masked numbers, given-away row masked.
- `51-organizer-app-guest-list-en / -my`, `52-organizer-app-hosted-guest-en / -my`: organizer app guest list and a hosted guest's sheet (no Call).
- `80-admin-sms-texts-per-shared-place-en / -my`: admin SMS settings with "Texts per shared place".

## Host with every place sent, texts, older app
- `60-host2-tickets-before-en`, `61-host2-my-places-row-seats-en`: a host with two row seats.
- `62-send-also-text-tick-en / -my`, `62-send-also-text-ticked-en`: the "Also text guests who don't have the app (30 left)" tick (second API, stubbed provider).
- `64-host2-all-sent-tickets-list-en / -my`: all places sent: event group and "2 of 2 sent" card stay.
- `65-host2-event-guide-opens-en / -my`: the event guide still opens.
- `66-places-call-blocked-retry-en / -my`: places call blocked: "Couldn't load your places. Retry", with "No tickets yet" shown below it.
- `90-old-app-guest-tickets-en`, `91-old-app-guest-ticket-en`: the older buyer app (commit 5670449): a hosted place is an ordinary ticket, no pass-on or cancel, no error.
- `92-old-app-host-after-sending-en`, `93-old-app-host-all-sent-en`: older app: sent places leave the host's list; with every place sent, "No tickets yet".

## Update note (clean-up run-through, commit 5fcda3c)
Re-captured under the same names (current colours: Sent, Opened, Arrived; card at the top; Change name button): 01, 02, 04, 05, 06, 21, 22, 24, 26, 27, 28, 29-given-away-row-en, 30, 31, 45, 62 (tick, ticked) and 70. See `../tables-clean-up/` for the full new set.

Not re-captured and possibly outdated (old colours or layout): 03, 07, 20, 25, 29-given-away-recipient-ticket-my, 44, and the guest, door, organizer, admin and older-app shots (10 to 12, 23, 40 to 43, 50 to 52, 60 to 66, 80, 90 to 93).
