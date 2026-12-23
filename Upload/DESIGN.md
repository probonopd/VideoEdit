# Uploading a film to YouTube: rules and design

The layer `Upload/` sends a finished film to the user's own YouTube channel
through the YouTube Data API v3. It uses Foundation and libcurl only and
knows nothing of windows; the dialogs are `Panels/VEUpload*`. It is a build
option: `make youtube=no` leaves all of it out (see "Build option").

## The rules, as read on 2026-12-23

Read in the official documentation on that day. Several of them changed in
2026; read them again before changing this code. Where this text says "the
documentation says", the page is named.

### Sign-in (developers.google.com/identity/protocols/oauth2/native-app)

- Authorization `https://accounts.google.com/o/oauth2/v2/auth`, token
  `https://oauth2.googleapis.com/token`, revocation
  `https://oauth2.googleapis.com/revoke`.
- A desktop application uses the client type "Desktop app" and a loopback
  redirect: `http://127.0.0.1:<port>` on a random free port, listened on
  only while signing in. `localhost` is discouraged (firewalls, resolvers).
  The redirect must be exactly the one that was sent.
- PKCE: `code_challenge` with `code_challenge_method=S256`; the verifier
  has 43 to 128 characters of `A-Z a-z 0-9 - . _ ~`. `state` protects
  against a forged answer and must be checked.
- A desktop application is a public client. The page lists `client_secret`
  as optional for the exchange and the refresh; the console still hands one
  out with a "Desktop app" client, and "the client secret is obviously not
  treated as a secret". VideoEdit sends it when the user's client file has
  one and works without.
- The answer holds `access_token`, `expires_in`, `refresh_token`, `scope`.
  Users may grant only part of what was asked ("granular permissions"): the
  granted `scope` must be read, never assumed.
- A refresh token stops working when the user revokes access, after six
  months without use, when the account holds more than 100 of them for one
  client, and **after 7 days while the consent screen is in "Testing"**
  (developers.google.com/identity/protocols/oauth2). The token endpoint
  then answers `invalid_grant`.
- Revocation: POST to the revocation address with `token=` in the body,
  `application/x-www-form-urlencoded`; 200 when done.

### Scopes

| Call | Smallest scope the documentation accepts |
|---|---|
| `videos.insert` | `youtube.upload` |
| `thumbnails.set` | `youtube.upload` |
| `channels.list?mine=true`, `videos.list` of the own video | `youtube.readonly` |
| `captions.insert` | `youtube.force-ssl` (or the partner scope) |

So VideoEdit asks for `youtube.upload youtube.readonly` at sign-in. Captions
need `youtube.force-ssl`, which allows to manage the whole account; it is
asked for only when the user ticks "Upload the subtitles as captions", in a
second sign-in that says why (developer policies III.D.2.2: only scopes in
use, asked in context). Without it the film is uploaded without captions.

### videos.insert, resumable (guides/using_resumable_upload_protocol)

1. `POST https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status`
   with `Authorization: Bearer`, `Content-Type: application/json;
   charset=UTF-8`, `X-Upload-Content-Length`, `X-Upload-Content-Type`
   (`video/*` or `application/octet-stream`) and the video resource as body.
2. Answer 200 with `Location`: the session address for everything after.
3. `PUT` to it. In pieces: every piece but the last has the same size, a
   multiple of 256 KiB, and `Content-Range: bytes FIRST-LAST/TOTAL`. A piece
   that is not the last is answered with `308` and `Range: bytes=0-LAST`
   (no `Range`: nothing has arrived). The last one with `201` (or 200) and
   the video resource.
4. After a lost connection or 500, 502, 503, 504: wait with exponential
   backoff (and `Retry-After` when given), ask with an empty `PUT` and
   `Content-Range: bytes */TOTAL` how far it got, go on after the last byte
   that arrived. Other 4xx are final. `404` on the session address: the
   session has expired, start a new one.
- Largest file 256 GiB. The life of a session is not stated; VideoEdit
  takes a week as the longest time after which it still tries.

### Quota (determine_quota_cost, guides/quota_and_compliance_audits)

- Since 2026-06-01 `videos.insert` has a bucket of its own: one call is one
  unit, **100 uploads a day** for each project by default (until 2025-12-04
  an upload cost 1600 of the 10000 daily units, then 100).
- Everything else shares 10000 units a day: `thumbnails.set` 50,
  `captions.insert` 400, `channels.list` 1, `videos.list` 1.
- More quota: "YouTube API Services - Audit and Quota Extension Form"
  (support.google.com/youtube/contact/yt_api_form), which is the compliance
  audit.
- The channel has a daily limit of its own (`uploadLimitExceeded`, 400),
  which has nothing to do with the project's quota.

### Private lock of unverified projects: lifted

From 2020-07-28 videos uploaded by an API project that had not passed the
audit were locked to private. The revision history of 2026-11-02 says that
this is over: "Videos uploaded from unverified API projects are not
restricted to private viewing mode", and the audit guide says that no audit
is needed to upload public or unlisted videos within the default quota.
`status.privacyStatus` defaults to **public** when it is left out, so
VideoEdit always sends it, and its preset is Private.

What remains before strangers can use a client id:

- The OAuth consent screen. In "Testing" only up to 100 listed test users
  can sign in, they see a warning, and the sign-in lasts 7 days. "In
  production" with a sensitive scope (`youtube.upload`) that is not verified
  shows the "unverified app" warning and is capped at 100 new users for the
  life of the project. Verification needs a home page, a privacy policy,
  an authorized domain and a video of the sign-in.
- The audit only for more than 100 uploads a day.

### The video resource (docs/videos)

- `snippet.title`: at most 100 characters, no `<` `>`, not empty.
- `snippet.description`: at most 5000 characters, no `<` `>`. (Older
  versions of the page said bytes; the page read today says characters,
  and the policies forbid a shorter limit than YouTube's. A description
  that YouTube refuses comes back as `invalidDescription`, whose sentence
  names both.)
- `snippet.tags[]`: 500 characters in all, where each separator between
  two tags counts 1 and a tag with a space counts 2 more (its quotation
  marks). Tags longer than 100 characters, tags of a single character and
  duplicates are dropped silently by YouTube, so VideoEdit refuses them
  with a sentence.
- `snippet.categoryId`: an id of `videoCategories.list`. The assignable
  ones have been the same for years and are a table in
  `VEUploadMetadata.m`; `invalidCategoryId` has its sentence. Preset 22,
  People & Blogs, as on the web site.
- `status.privacyStatus`: `private`, `unlisted`, `public`.
- `status.selfDeclaredMadeForKids`: the declaration that the law (COPPA and
  others) asks from whoever uploads. **The user decides; there is no
  preset**, and Upload is refused until one of the two is chosen.
- After the upload: `status.uploadStatus` (`uploaded`, `processed`,
  `failed`, `rejected`), `failureReason`, `rejectionReason`, and
  `processingDetails.processingStatus` (`processing`, `succeeded`,
  `failed`, `terminated`).

### Thumbnail and captions

- `POST https://www.googleapis.com/upload/youtube/v3/thumbnails/set?videoId=`
  with the picture as body: JPEG or PNG, at most 50 MiB since 2026-09-14
  (VideoEdit keeps to 2 MiB, the old limit, with a JPEG of the frame).
  `403 forbidden`: the channel may not set thumbnails (it has to be
  verified by telephone on the web site). Shown as a note; the film is up.
- `POST https://www.googleapis.com/upload/youtube/v3/captions?part=snippet`
  as `multipart/related`: the JSON `snippet` (`videoId`, `language`,
  `name`, at most 150 bytes) and the file, which must carry its times
  (SubRip). At most 20 MiB. `409 captionExists`, `403 forbidden`.

### Chapters (support.google.com/youtube/answer/9884579)

Chapters are lines "time title" in the description: the first at `0:00`,
at least three, ascending, each at least 10 seconds long. VideoEdit offers
them from the named markers of the film (`VEUploadChapters`) and says why
when it cannot; the lines go into the description field, where they are
seen and can be changed before anything is sent. When no marker is at the
beginning, a line `0:00` with the word "Start" is put first, visibly.

### Errors (docs/errors)

| Answer | Reason | What the user reads |
|---|---|---|
| 403 | `quotaExceeded`, `dailyLimitExceeded`, `rateLimitExceeded` | quota used up, when it is back |
| 400 | `uploadLimitExceeded` | the channel's own daily limit |
| 401 | `youtubeSignupRequired` | the account has no channel |
| 401 `authError`, token `invalid_grant` | | permission withdrawn or expired, sign in again |
| 403 | `insufficientPermissions` | a permission was not ticked at sign-in |
| 403 | `forbidden`, account closed or suspended | uploading is not allowed for this channel |
| 400 | `invalidTitle`, `invalidDescription`, `invalidTags`, `invalidCategoryId`, `invalidVideoMetadata` | which field to change |
| 413 | `uploadTooLarge` | larger than 256 GiB |
| - | no route, no name, time-out | no network; the upload waits and goes on |
| - | certificate not valid | never ignored; the sentence shows the computer's date, because a wrong clock is the usual cause |

### Policies (developers.google.com/youtube/terms/developer-policies)

- III.A.1: show a link to the YouTube Terms of Service and say that using
  the feature means agreeing to them. In the dialog, above Upload.
- III.A.2: a privacy statement that links the Google Privacy Policy
  (`http://www.google.com/policies/privacy`) and says how to revoke access:
  the application's Sign Out and
  `https://security.google.com/settings/security/permissions`. Both links
  are in the dialog and in the help page. VideoEdit itself keeps the
  refresh token, the name and id of the channel and, while an upload runs,
  the session address on this computer and sends nothing to anybody else.
- III.C.1: no limit shorter than YouTube's. III.C.2: the action must be
  recognizable as a YouTube action and be started by the user. III.C.3:
  what the user typed is sent unchanged, nothing is appended.
- III.E.3.d-f: express consent before every write, the channel is named,
  the visibility is shown. III.E.4: stored data about the account is
  refreshed or deleted after 30 days (the channel name is read again at
  every dialog), and deleted with Sign Out, which revokes at once.
- III.D.1.c-d: **one API project for one client; credentials must not be
  embedded in an open source project.** This is why VideoEdit has no
  client id of its own in its sources and takes none at build time: each
  user (or whoever distributes a build with a project that passed
  verification) supplies one at run time.
- III.J: an application for the general public must set the made for kids
  value that the uploader declares.

### Branding (developers.google.com/youtube/terms/branding-guidelines)

- The name "YouTube" must not be part of the application's name; saying
  that a feature works with it is fine ("Upload to YouTube").
- The logo must not be altered, needs clear space and 20 px height in an
  API client, and must link to YouTube content. VideoEdit shows no logo,
  only the name in text, so none of this can be got wrong.

## Design

    Panels/VEUploadPanel, VEUploadProgressPanel, VEUploadCoordinator
        | (main thread, blocks)
    VEUploadAccount  ------ VEUploadTokenStore (0600 file)
    VEUploader  ----------- VEUploadJob (0600 file, for going on later)
        | (one worker thread each, blocking calls)
    VEUploadHTTP (libcurl)      VEUploadLoopback (127.0.0.1, sign-in only)

- **HTTP**: libcurl, which gnustep-base of the desktop already links, used
  directly. TLS verification is set explicitly (`SSL_VERIFYPEER` 1,
  `SSL_VERIFYHOST` 2) and there is no switch for it; redirects are not
  followed; only `https` is allowed. Tokens travel in a header that is set
  in memory: never in a command line, an environment or a temporary file.
  The session address from `Location` is used only when it is `https` on a
  host of `googleapis.com`.
- **Other hosts for tests**: `VEUploadEndpoints` is an object handed to the
  account and the uploader. `+googleEndpoints` is the only constructor in
  the application. `+endpointsForStandInOnPort:` (plain http to 127.0.0.1)
  exists only when compiled with `VE_UPLOAD_TEST_HOOK`, which the test
  tools define and `make youtube_standin=yes` defines for trying the
  application by hand; that build says "TEST BUILD" in the dialog's title
  and must never be given to anybody. Nothing reads a host from the
  environment or the defaults.
- **Client id**: from Preferences (pasted, or read from the JSON file that
  the console offers for download) or from
  `Library/VideoEdit/Upload/client.json` of any GNUstep domain, for a
  distributor. The id is in the user defaults, the secret that may come
  with it in the 0600 file.
- **Refresh token**: the desktop has no keychain (no Secret Service, no
  library for one), so it is in
  `<Application Support>/VideoEdit/Upload/account.plist`, mode 0600 in a
  directory 0700, written through a temporary file that is created 0600.
  The access token lives in memory only. Neither is ever logged; errors
  carry the reason from the answer, never the request.
- **An upload that goes on**: `VEUploadJob` is saved after the session was
  opened and after every piece: file, size and modification date, the
  metadata, the session address, what is still to do. At the next start an
  unfinished one is offered: Continue or Discard. A file that changed in
  between is not continued.
- **Pieces**: 8 MiB, read from the file by libcurl's read callback as they
  are sent; memory use does not grow with the film.
- **Nothing is published without a click**: the only path to
  `videos.insert` is `-[VEUploadPanel upload:]`. Public asks once more and
  names the channel.
- **AI agents**: none of this is in the agent's tables; see
  `Agent/DESIGN.md`.

## Build option

`make youtube=no` builds VideoEdit without any of this: no `Upload/*.m`, no
`Panels/VEUpload*.m`, no libcurl, no menu item, no texts (they are in the
table `Upload.strings`, which is then not installed). The option is written
into `VEBuildOptions.h` whenever it changes, and the few shared sources that
look at `VE_UPLOAD` include that file, so switching rebuilds exactly them.

## Tests

`Tests/Upload` (Foundation only) runs against `standin.py`, a small server
on 127.0.0.1 that plays the sign-in, the token endpoint and the upload and
can be told to cut a connection, answer 503, 401, 403 or 404. No test ever
contacts the real service.

## Tried by hand (2026-12-23)

Only against `Tests/Upload/standin.py`, with a build made by
`make youtube_standin=yes` and started with `-VEUploadStandInPort <port>`
(the stand-in prints its port). Such a build reads that default; a normal
build has no code for it, `strings` finds neither the default's name nor the
stand-in's method. In English at scale 1.0 and in German at 1.1:

- without a client ID the menu item answers with the sentence; Preferences
  refuses text that is no client ID and keeps what was typed;
- sign-in (the stand-in plays the browser), the channel's name in the
  window, Sign Out revokes at the stand-in;
- the sentences for a title with `<`, a tag of one character and the
  undecided declaration for children;
- export for the web, upload, thumbnail, the link at the end; the temporary
  film is gone afterwards, the account file is 0600 in a 0700 folder and no
  token is in the log or the defaults;
- Public asks once more (Cancel is the default button);
- 503 answers: "Waiting for the connection"; `kill -9` during that, and at
  the next start the unfinished upload is offered and Continue finishes it
  in the same session. The window says what Continue will publish, because
  it does not ask again;
- quota used up (403 `quotaExceeded`): the sentence, and the upload is kept;
- the export window's "Then Upload to YouTube..." opens the window with the
  exported file.

Never tried: Google itself. That needs the user's own client ID.
