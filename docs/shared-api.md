# Cheers shared inbox v1

A single user's devices share one inbox. Each device has a unique, revocable bearer token. Use `Authorization: Bearer <device-token>` for inbox reads and changes. Use HTTPS with system trust or an explicit SHA-256 certificate DER pin (64 hex digits) for a private server. Plain HTTP is limited to loopback. JSON keys are case-sensitive. No redirects. Errors return non-2xx with {"error":"reason"}.

## QR pairing

`cheers-server pair --qr` encodes a single-use invitation in the following format.

```json
{"endpoint":"https://192.168.1.20:8743","pin":"64_HEX_DIGITS","invite":"BASE64URL_SECRET"}
```

The invitation contains 32 random bytes encoded as unpadded base64url. It expires five minutes after creation. An empty pin requires system trust. Verify the HTTPS address and certificate before sending the invitation. Send an empty `POST /v1/pair` with `Authorization: Bearer <invite>`. On success the server consumes the invitation, registers the named device and returns HTTP 200 with `{"token":"DEVICE_TOKEN"}`. Store that token securely. If the response is lost, generate a new code and revoke any unused device.

Expired, unknown or previously used invitations and device tokens receive HTTP 401 at the pairing endpoint. Invitations cannot read or change the inbox. Keep codes private until used or expired.

### Client-initiated pairing invitations

Any already-paired device can request a single-use invitation for a new device via an authenticated `POST /v1/invites` (Content-Length required, up to 4 KiB):

```json
{"name":"Z Fold 8"}
```

Device names must be 1–100 printable characters without control characters or non-space whitespace. Success returns HTTP 200 with `{"invite":"BASE64URL_SECRET","expires":1798200000}` (five-minute TTL). The calling client combines its own HTTPS `endpoint`, `pin`, and the returned `invite` into the standard QR pairing payload above. Active invites are capped at 32; expired entries are pruned automatically. Older servers return HTTP 404.

## iPhone alert preferences

An authenticated `POST /v1/push` replaces the calling device’s settings. Send a JSON body up to 128 KiB with a Content-Length header.

```json
{"deviceToken":"APNS_TOKEN_IN_LOWERCASE_HEX","settings":{"mode":"attention","sound":"silent","privatePreview":true,"sourceSounds":{"CI":"Clink"},"mutedDevices":[],"mutedSources":["Background jobs"]}}
```

Modes are `off`, `attention` and `all`. Omit the APNs token for `off`. The server deletes that device’s registration and pending alerts. A new pairing using an existing APNs token replaces the previous registration. Success returns `{"ok":true}`. A server with no provider configured returns 503 for opt-in and still accepts opt-out.

The optional `mutedSources` list suppresses alerts for exact source names on this phone, including attention alerts. It leaves the shared items and sound choices intact. Omit the field when empty for compatibility with older servers. Each device list, source mute list and source sound map accepts up to 256 entries.

Sounds are `silent`, `default`, `Bloom`, `Clink`, `Drift`, `Failure`, `Knock`, `Pebble`, `Pop` or `Success`. Source names match exactly. Muted devices are sending device UUIDs. Every new push carries the exact case-sensitive UUID in a top-level `itemID` alongside `aps`. The phone resolves it against the paired inbox. Set `privatePreview` to true for a fixed generic alert with just that ID and an optional sound. Full previews send up to 120 characters of title and 440 of message. The subtitle combines source (80), device name (100), progress percentage and item subtitle (120), skipping empty or duplicate fields. The server never includes the attached `url` field in the push. URLs written into preview text may still reach Apple.

Only new, unread puts from other devices qualify. Older messages arriving more than 15 minutes late and incomplete progress updates without attention are skipped. Replayed operations, reads and edits do not trigger alerts. Changing settings cancels queued alerts for that phone. An alert already sent to Apple cannot be recalled.

## Inbox

GET /health returns {"ok":true}.
GET /v1/inbox returns a complete snapshot, newest first. Optional ?revision=<opaque string> returns 304 if unchanged. Device names and IDs are assigned by server admin. Use a different token per installation.

```json
{"revision":"42","device":{"id":"uuid","name":"Office"},"items":[{"id":"uuid","deviceID":"uuid","deviceName":"Office","date":1760000000.2,"source":"Run","title":"Build","message":"Done","attention":true,"read":false,"pinned":false,"subtitle":"optional","thread":"optional","replacement":"optional","progress":100,"url":"https://example.org/review/42"}]}
```

POST /v1/changes accepts a batch in order (1–100 changes), atomically, returns {"ok":true}. Each op has a client-generated unique UUID opID, reused for retries. IDs are UUID strings treated as case-sensitive. A put includes a fresh item id and Unix seconds date. Server stamps deviceID and deviceName from auth. Optional fields are `subtitle`, `thread`, `replacement`, `progress` and `url`. Clients omit replacement for --keep-history. A new put with same (deviceID, source, replacement) supersedes the previous unsaved row. Saved snapshots detach permanently from replacement. Patches target exact item IDs from any device. Patching or deleting absent IDs succeeds as a no-op. Deleted rows cannot be restored by an old patch or retried put. Concurrent patches apply in server order. An attached `url` must be an absolute HTTP(S) web address with a host, no credentials, raw whitespace, control characters or backslashes, and at most 2,048 UTF-8 bytes. Open it only after a separate user action. Remote rows never carry executable commands, local file destinations or custom URL schemes as actions. Max request 2 MiB. Maximum encoded item 64 KiB. Server retains up to 2000 unsaved rows for 30 days plus saved rows.

```json
{"changes":[{"opID":"uuid","kind":"put","item":{"id":"uuid","date":1760000000.2,"source":"Run","title":"Build","message":"Done","attention":true,"read":false,"pinned":false}},{"opID":"uuid","kind":"patch","id":"uuid","read":true,"pinned":true},{"opID":"uuid","kind":"delete","id":"uuid"}]}
```

Bulk clear uses a delete with `"ifUnsaved":true` for each item, protecting concurrent saves. Individual deletion is unconditional. A patch includes read, pinned or both. No client should infer a shared delete from local cache expiry. Do not upload pre-connection local history. Remote rows enter history silently.

## Shared questions (3.4+)

Add `questions=1` to the Inbox GET query to receive optional item metadata such as `"question":{"choices":["Yes","No"],"expires":1798200000.5,"answered":false,"cancelled":false}`. Revisions are scoped to the selected representation. Expiry is a Unix timestamp and can pass without a revision change. Legacy snapshots omit this field. Both snapshots and pushes omit reply text.

Send authenticated JSON to `POST /v1/questions` (128 KiB maximum, Content-Length required). Each request is one operation. Questions bypass the offline changes queue.

| Request | Result |
| --- | --- |
| `{"kind":"ask","source":"Agent","message":"Run tests?","choices":["Yes","No"],"timeout":300}` | A new attention item and `{"id":"uuid","state":"pending"}`. Use an empty array for free text. Each ask creates a fresh question. |
| `{"kind":"reply","id":"uuid","answer":"Yes"}` | Any paired device can answer once before expiry. Only the winning submission returns `"accepted":true`. |
| `{"kind":"status","id":"uuid"}` | Only the sender can poll for state and receive the `answer` when answered. |
| `{"kind":"cancel","id":"uuid"}` | Only the sender can cancel a pending question. Success includes `"accepted":true`. |

Success returns HTTP 200 with `id` and one of `pending`, `answered`, `cancelled`, `expired` or `removed` in `state`. A late or duplicate reply returns the terminal state without acceptance. Unknown or deleted IDs return `removed`. Invalid requests return 400 and unauthorized requests return 401. An older server returns 404.

The server assigns the deadline from a timeout of 1–86,400 seconds. Provide a nonblank source of up to 256 UTF-8 bytes, a nonblank message within the item limit and up to eight distinct trimmed choices of 1–80 bytes. Choices must match exactly. Text responses must be nonblank and at most 4,096 bytes. Source, choices and responses exclude control characters. Server storage follows the parent item, including saved items. Reading and answering are independent.
