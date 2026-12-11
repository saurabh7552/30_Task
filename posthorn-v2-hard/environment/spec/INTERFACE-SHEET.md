# Interface sheet: v2.0 wire contracts

Names and formats only. Behaviour beyond what is written here (and in the release notes) is for you to decide
the way the existing v1 code and its documentation under `site/` would.

## Config keys

| Where | Key | Notes |
|---|---|---|
| endpoint | `body_format` = `"text"` (default) or `"html"`; `text_body` | inline or file, same rules as `body`, plus one new rule for every body and `text_body` (text or html endpoints): a value that contains both `<` and `>` is markup and always inline, never treated as a file path (so static HTML such as `<p>Thanks!</p>`, which has `/` but no `{{`, is accepted) |
| endpoint | `webhook_url`, `webhook_secret` | lifecycle callback target; secret at least 16 bytes |
| top level | `[storage]` `path` (required), `retention`, `max_size` | durations such as `720h`; sizes such as `1GB` |
| top level | `[lifecycle]` `basic_auth_username`, `basic_auth_password` | needs `[storage]` |
| endpoint | `[endpoints.attachments]` `allowed_types` (required, non-empty), `max_count` (5), `max_total_size` (`"10MB"`) | |
| endpoint | `[endpoints.transport] type = "webhook"`, settings `url` (absolute http/https), `secret` (at least 16 bytes), optional `headers` | |
| smtp transport | setting `hello_hostname` (default `localhost`) | announced in EHLO/HELO |
| smtp_listener | `trusted_network`, `max_connections` (100), `max_connections_per_ip` (16) | |
| endpoint (form mode only) | `[endpoints.reputation]` `provider = "stopforumspam"`, `check` (`"email"` and/or `"ip"`), `confidence` (90), `fail_open` (true), `timeout` (`2s`), `cache_size` (10000), `cache_ttl` (`1h`), `base_url` | |
| endpoint (form mode only) | `[endpoints.proof_of_browser]` `secret`, `ttl` (`30m`), `min_age` (unset, must be below `ttl`) | |
| endpoint (form mode only) | `[endpoints.captcha]` `provider = "turnstile"`, `secret_key`, `on_provider_error` (`"closed"`), `timeout` (`3s`), `base_url` | |

Config errors are reported by `posthorn validate` and stop `posthorn serve`.

## HTTP and SMTP behaviour on the wire

- Provider formats are the providers' public ones (Postmark `/email`: `From`, `To`, `Subject`, `TextBody`,
  `HtmlBody`, `Attachments[{Name, Content(base64), ContentType}]`; Resend `/emails`: `html`, `text`,
  `attachments[{filename, content, content_type}]`). StopForumSpam: `GET <base_url>?email=..&ip=..&json`, answer
  `{"success":1,"email":{"appears":1,"confidence":99.5},"ip":{...}}`. Turnstile siteverify: form POST with
  `secret` and `response`, answer `{"success":true|false}`.
- HTML mail: the body template is rendered with Go's `html/template`; the plain-text part is derived from the
  HTML (tags removed, `<a href=U>T</a>` becomes `T (U)`, list items become `- item`, `<style>` dropped).
  All transports send both parts; the SMTP listener maps `text/html` through and decodes quoted-printable and
  base64 bodies.
- Queued send (API mode): `202 {"status":"queued","submission_id":"..."}`; form mode keeps its normal success
  response; the SMTP listener answers `250`. Background retry backoff: 1m, 4m, 16m, about 1h, about 4h, then `failed`.
  Idempotency keys keep working across restarts (byte-identical replay).
- `/healthz` answers `{"status":"ok"}`, or `{"status":"ok","storage":"degraded"}` when the storage probe fails.
- Lifecycle: `POST /events/postmark` with HTTP basic auth (`401` otherwise); Postmark `Bounce` (`Type`
  `HardBounce` / `SoftBounce`), `SpamComplaint` and `Delivery` records, correlated by `MessageID`. Hard bounces
  and spam complaints suppress the recipient. A fully suppressed send answers
  `200 {"status":"suppressed","suppressed":{"<address>":"<reason>"}}` (SMTP: `250`).
- Forwarded events and webhook-transport deliveries are JSON `POST`s signed with
  `X-Posthorn-Signature: sha256=<hex HMAC-SHA256 of the exact body under the secret>`.
  Event body: `event` (`delivered`, `hard_bounce`, `soft_bounce`, `spam_complaint`, `opened`, `clicked`, `other`),
  `submission_id`, `endpoint` (the endpoint path), `recipient`, `timestamp` (RFC 3339), `provider` (`postmark`),
  `provider_data` (raw payload). Webhook-transport body: `submission_id`, `from`, `to` (array), `reply_to`,
  `subject`, `body_text`, `body_html` (only for HTML endpoints), `fields` (name to array of raw values; absent for
  SMTP-listener submissions). Receiver answers: 2xx done, 429 / 5xx / timeout retried, other 4xx not retried.
- CLI: `posthorn suppressions list|add <address>|remove <address> --config <path>`.
- Attachments: API mode takes `"attachments":[{"filename":"..","data":"<base64>"}]`; form mode takes multipart
  file fields. Policy is judged on the sniffed content type (`image/*` style wildcards allowed); violations answer
  `422` and send nothing. Filenames are sanitised (path components and control characters removed).
- Spam checks (form mode): reputation rejects with `403`; proof of browser serves `GET <endpoint>` ->
  `{"token":".."}` and expects it back as the `_pob_token` form field, otherwise `403`; captcha reads the
  `cf-turnstile-response` form field and answers a silent `200` (same body as the honeypot's) for a failed or
  missing token.
