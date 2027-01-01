# Comparing and shuffling picks

On Home or a connected service, load a profile and tap **Compare picks** under
the search field. The initial order is the existing result list. The same
local evidence appears in **Why this pick?**, including the top card's
comparison with the next visible result. If the signals tie, the app says so.
**Shuffle** makes a weighted draw on device. It skips hidden and unrelated
titles, favors matches with more positive evidence, discounts conflicting
signals, and avoids up to five recent draws while alternatives exist. It can
repeat when only one match remains. Steam play time is distinct from ratings.
The independent Offline picks shelf stays private and separate.

## Optional OpenAI comparison

**Compare with OpenAI → Send once** requests one separate ranking of up to
24 eligible results. No search, model failure, provider switch or shuffle
invokes this gateway. The device sends the submitted search (up to 500 UTF-16
units), filters, short catalog descriptions, tags, formats and matched signals
including overlap with saved, hidden or low-rated items. Do not submit sensitive
search text. No account name, access token, full history or saved list is given
to OpenAI. Firebase authenticates the caller separately. The model selects one
or two evidence indices per item. Both ends reject duplicates, unknown IDs,
extra fields and unsupported evidence. Only catalog facts and local templates
appear in explanations. The comparison does not overwrite your original order.

The last valid comparison is reused in memory for an identical payload while
the control is mounted. Close or cancel to discard late responses. A sent
request can still incur costs. No auto-retry. The server aborts upstream after
40 seconds. The client stops waiting after 50. The Responses request sets
`store: false`, which does not override provider abuse-monitoring policies.

## Owner setup

This repository contains code only. The callable must be installed by the
Firebase project owner for cloud comparison. The app needs no OpenAI key.
Local features remain available without setup. Do not deploy if billing,
Firestore or Secret Manager is unavailable or costs are not approved.

1. Run `node --test functions/ranking.test.js` from the repository root with
   Node 20+. It exercises the gateway with a synthetic authenticated owner,
   a fake quota reservation and a mock Responses transport. No keys, Firebase
   services or paid calls are required. Run
   `flutter test test/pick_comparison_test.dart test/viewport_test.dart`
   for the app and confirmation flow.
2. Confirm that the Firebase project matches the mobile app. Use the owner’s
   Firebase Authentication UID, not an email or Google ID. Confirm Firestore
   denies client writes to `_usage/comparePicks` (already covered by the
   repository default deny rule). The callable reserves at most ten attempts
   per UTC day in this document, including failed upstream calls. No media data
   is stored there. This is a request limit, not a dollar limit.
3. Check model access and costs for the owner’s restricted OpenAI project.
   Select [GPT-6 Luna](https://developers.openai.com/api/docs/models/gpt-6-luna)
   or [GPT-6 Astra](https://developers.openai.com/api/docs/models/gpt-6-astra).
   Both document Responses and [structured output](https://developers.openai.com/api/docs/guides/structured-outputs).
   The server sends a strict JSON schema and a 6,000 output-token ceiling.
   There is no legacy temperature, max_tokens or automatic model substitution.
4. In the ignored file `functions/.env.<PROJECT_ID>` set these two lines,
   replacing the UID and choosing one supported model. Keep secrets out of it.

   ```dotenv
   MAJIKA_OWNER_UID=REPLACE_WITH_FIREBASE_UID
   MAJIKA_MODEL=gpt-6-luna
   ```

5. Only after approval, use the Firebase CLI in a trusted terminal. Set
   PROJECT_ID to the verified project. Enter a **new** restricted project
   key at the interactive Secret Manager prompt. Never pass it as a command
   argument or put it in the app. Deploy just the named callable.

   ```sh
   npm --prefix functions ci
   firebase functions:secrets:set MAJIKA_OPENAI_KEY --project "$PROJECT_ID"
   firebase deploy --only functions:comparePicks --project "$PROJECT_ID"
   ```

6. Sign in through Profile using that UID. A live **Send once** can now
   charge the project. A different UID, missing configuration, rate limit,
   invalid result or provider failure leaves the original list available.
   Disable the callable or revoke the project key to stop access.

## Previous keys

Revoke any previously exposed key in the OpenAI project immediately. Review
usage. Never reuse a key previously pasted in a client. Settings no longer
automatically imports or synchronizes provider-key maps with Firebase. Other
provider presets still use local preferences, which are not a secure vault.
OpenAI endpoints and likely OpenAI keys are blocked on the legacy adapter.
Ambiguous legacy sk-prefixed keys are left in place for manual review and
excluded from use. Existing remote fields are not silently erased. If an old
copy exists, the owner should remove only the affected entry from
`users/<uid>.cloudApiKeysJson` and the affected local preferences
(`settings.cloudApiKeys` and `settings.cloudApiKey`) using trusted tools.
Preserve other entries, saved sessions and unrelated credentials. Do not clear
all app data. Revocation is essential even if old copies have been removed.
