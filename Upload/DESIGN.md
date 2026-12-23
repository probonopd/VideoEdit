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

## Live streaming

File > Record... > Record and Stream... records as always and sends the
same picture and sound to YouTube. It has never been tried against YouTube
itself: everything below was run against `Tests/Upload/standin.py` (the
API) and `Tests/Upload/rtmpgate.py` (a server that takes RTMP and RTMPS)
on 127.0.0.1. See "Check list for the first real try" at the end.

### The rules, as read on 2026-12-23

support.google.com/youtube/answer/2853702 (encoder settings):

- RTMPS is recommended; the address is
  `rtmps://a.rtmps.youtube.com:443/live2` and the Stream Key is the name of
  the stream behind it.
- H.264, constant Bitrate (CBR), a Keyframe every 2 seconds (4 at most),
  2 B-frames, 1 reference frame, Rec. 709.
  720p: 3 Mbit/s at least, 8 recommended; 1080p30: 5 and 14; 1080p60: 6 and
  17; 1440p30: 7 and 21.
- Sound: AAC or MP3, 128 kbit/s, stereo, 44.1 kHz.

developers.google.com/youtube/v3/live/docs (liveBroadcasts, liveStreams,
errors):

- `liveStreams.insert` needs `snippet.title`, `cdn.ingestionType`,
  `cdn.resolution`, `cdn.frameRate`; its answer has
  `cdn.ingestionInfo.streamName` (the Stream Key) and
  `rtmpsIngestionAddress`.
- `liveBroadcasts.insert` needs `snippet.title`,
  `snippet.scheduledStartTime` and `status.privacyStatus`.
  `contentDetails.enableAutoStart` and `enableAutoStop` are false unless
  set; with auto stop the broadcast ends about a minute after the stream
  stops. `monitorStream.enableMonitorStream` is true unless set; false lets
  a broadcast go live without the testing step.
- Both, and `bind` and `transition`, accept the scopes `youtube` and
  `youtube.force-ssl` and no smaller one. VideoEdit asks for
  `youtube.force-ssl`, the one that captions of an upload already use, and
  only when a stream with the channel is started.
- `streamStatus` is `ready`, `active` or `inactive`; `lifeCycleStatus`
  `created`, `ready`, `testing`, `live`, `complete` and others.
- Errors: `liveStreamingNotEnabled`, `livePermissionBlocked`,
  `insufficientLivePermissions`, `userBroadcastsExceedLimit`,
  `userRequestsExceedRateLimit`, `invalidTransition`,
  `redundantTransition`, `errorStreamInactive`, and more.

Not read, because the pages could not be fetched any more that day: what
the calls cost in quota, the preconditions of each `transition`, and the
guide "life of a broadcast". The code therefore assumes nothing about
them: it never transitions to `testing` or `live` itself (auto start does
that), treats every refusal of `transition` to `complete` as "YouTube ends
it by itself", and reports a used up quota with the advice to use a Stream
Key, which needs no request at all.

### What is where

- `Workers/VELiveFeed`: named pipes in a folder for the user alone and
  a thread that empties them. `VECaptureSession` uses it, inside
  `#if VE_UPLOAD`, only when a `VECaptureSetup` has a `feed`.
- `Workers/VELiveSender`: the FFmpeg that encodes and sends, started
  again when it dies.
- `Upload/VELiveSettings`: qualities, the suggestion, the checks of server
  address and key. `Upload/VELiveBroadcast`: the API.
- `Panels/VELivePanel`: the window before. `Panels/VELiveCoordinator`:
  connect, watch, end, report.
- `Panels/VECapturePanel`: the button, inside `#if VE_UPLOAD`.

### The recording comes first

Measured alternatives, each with a server that reads, one that stops
reading, and none:

- A second output of the recording's FFmpeg straight to the server: a
  server that stops reading stops the recording. Not usable.
- FFmpeg's `fifo` muxer with `drop_pkts_on_overflow` in front of that
  output: the recording goes on, but at the end FFmpeg waits for the
  stalled connection (15 s, then it has to be killed, and a killed
  recording loses its last seconds).
- A UDP hop to a second FFmpeg: never blocks, but every program on the
  computer can read it, and the stream does not end when VideoEdit dies.
- Chosen: the recording's FFmpeg writes its encoded picture through `tee`
  into the film as before and, behind `fifo` (drop on overflow, recover
  from any error, `onfail=ignore`), as MPEG-TS into a named pipe.
  VideoEdit itself reads that pipe at once, always, and hands on to a
  second pipe for the sender with a buffer of 24 MB; what does not fit is
  dropped and counted. So the recording's FFmpeg never waits for anybody.
  The sender is a second FFmpeg, started with `nice`, that decodes, scales,
  encodes for YouTube and sends. If the computer is too slow it is the
  sender that falls behind and loses pictures.

`t_Workers_CaptureFeed`: the arguments of five kinds of plain recording
are identical to those before the stream existed (they are kept in the
test); with a feed the film has every picture with a reader that reads,
one that is stopped and none at all, megabytes are dropped in the two
latter cases, and the recording ends in under half a second.
The film written through `tee` is packet for packet the plain one.

`t_Controllers_LiveStream` (the real session on a test display, sound from
a JACK server of its own): the received stream is H.264 High, yuv420p,
1280x720 at 30 fps with a Keyframe exactly every 2.00 s, AAC 44.1 kHz
stereo, 3975 of 4000 kbit/s, sound and picture 13 ms apart compared with
the recording. With a server that stalls, then cuts, then refuses, then
accepts again over 78 s: three interruptions noticed and mended, the
recording has all 2351 pictures and all sound, and it ended in 1.7 s while
the server was stalled.

### The key

FFmpeg gets the server on its command line (`rtmps://host:443/live2`) and
the key from a preset file (`-fpre`, `rtmp_playpath=`) that only the user
can read and that is removed at the end; the tests search `ps` and
`/proc/*/cmdline` for it. It is in no log (the sender's log is checked), no
defaults, no project. With the channel the key comes from the API and is
never stored; of the broadcast only the ids are written down, to end it
after a crash. A pasted key is kept only on request (`live-key.plist`,
0600). `-tls_verify 1` is always passed (FFmpeg does not check
certificates unless told); a certificate that does not fit ends the try at
once and is never retried. `rtmp://` is accepted for this computer itself
only, which the tests use.

### Order of events

1. Go Live. With the channel: `liveStreams.insert` (not reusable),
   `liveBroadcasts.insert` with the visibility, the declaration for
   children, auto start, auto stop and no monitor stream, then the answer's
   visibility is compared with what was chosen (anything else removes both
   again), then `bind`.
2. The pipes are made, black with silence is sent, the sender connects.
   The stream has to run for 3 s, and with the channel YouTube has to
   report `streamStatus` `active`; 40 s are allowed. Everything that fails
   until here is a sentence with its reason; the broadcast and the stream
   are deleted, nothing was recorded.
3. The countdown, during which viewers see black, then the recording.
4. Pause: the last picture of the film with silence, so that the stream
   does not end and auto stop does not strike. Resume goes on in the same
   stream.
5. Stop: the recording ends as always and goes into the project. Then the
   pipes are closed, which is the end of the sender's input: it sends what
   it has and closes the stream. `transition` to `complete` if the
   broadcast was live, else it is deleted; the stream is deleted.
6. The report.

While it runs nothing is shown about the stream on a whole screen that is
captured, also not when it is interrupted: the user asked for that, and
the report says it afterwards. The sender tries again by itself with
pauses of 2 to 15 s.

If VideoEdit dies, the pipes close with it, the sender ends, and YouTube
ends the broadcast by auto stop about a minute later. The recording's
FFmpeg would wait for ever for somebody to read its pipes; the shell
around it notices that the application is gone and empties them until
FFmpeg has ended (`-[VECaptureProcess orphanPipes]`), so the recording is
offered at the next start as after any crash. Found by `kill -9` on a
test display; `t_Workers_CaptureFeed` repeats it. At the next start
`live-event.plist` is found, the broadcast is asked to end, and the user
is told.

### Quality and load

Qualities: 720p30 at 4 and 8 Mbit/s, 1080p30 at 8 and 14, 1080p60 at 17.
The upload speed is not measured: that would need a test against a server
of somebody, behind the user's back. The first suggestion is therefore the
lowest; after a stream without losses the quality that was used is
suggested again (the user can choose more), after one with losses the
next lower one.

Processor time on this machine (4 cores of a Xeon at 2.1 GHz, shared with
other work), in cores, for a 1920x1080 picture in which everything moves
all the time, which is far more than a desktop does:

| | recording | stream | together |
|---|---|---|---|
| 720p30, 4 Mbit/s | 0.8 | 0.7 | 1.5 |
| 1080p30, 8 Mbit/s | 0.8 | 1.1 | 1.9 |
| 1080p30, 14 Mbit/s | 0.8 | 1.2 | 2.0 |
| 1080p60, 17 Mbit/s | 1.6 | 2.2 | 3.8, did not keep up |

With the idle test display: 0.8, 1.0 and 1.7 cores. The suggestion never
goes beyond 1080p30 at 8 Mbit/s with fewer than 8 processors, and stays at
the lowest with fewer than 4.

### Left out

Shortcuts as captions and rings around clicks are added to the recording
after it has ended, from the events file. To show them live they would
have to be drawn into the stream's encoder while it runs, from text that
changes every moment; FFmpeg can do that only by re-reading a file, with a
delay that nobody controls, and a mistake there could show typed text to
viewers. They are not in the stream.

The small control beside a window or an area does not say "live"; the
Record window does, when it is visible.

### Check list for the first real try

1. YouTube Studio: the channel is enabled for live streaming (Create > Go
   live shows the stream page, not a waiting period).
2. First with a Stream Key: in Studio > Go live > Stream set the
   visibility to Private, copy the key. In VideoEdit Record and Stream...,
   A Stream Key, record a window, 10 seconds countdown.
3. Expect "Connecting to the server..." for a few seconds, then the
   countdown. Studio's preview shows black, then the window, about 10 to
   30 s late. If VideoEdit says the server did not take the stream, the
   log is `Library/ApplicationSupport/VideoEdit/Upload/live-stream.log`
   (it holds no key).
4. Pause for 20 s and resume: the preview holds the last picture and the
   stream stays "live" in Studio.
5. Stop with the shortcut. The report appears within seconds; the
   recording is in the project. In Studio the stream ends (by itself after
   about a minute if auto stop is on there).
6. `ps aux | grep ffmpeg` while it runs: the key is not in it.
7. Then with the channel: Private, made for children No. Things that the
   stand-in cannot prove: that YouTube accepts the request bodies as they
   are (`cdn.resolution` "720p", `cdn.frameRate` "30fps",
   `ingestionType` "rtmp", `isReusable` false), that `streamStatus`
   becomes `active` within 40 s of the first data, that auto start takes
   the broadcast to `live` without a monitor stream, that `transition` to
   `complete` is accepted then, and what all of it costs in quota. Each of
   these failing ends in a sentence with YouTube's own reason, before the
   countdown, with the recording untouched; note the reason.
8. Pull the network cable for 20 s during a private stream: the recording
   must be complete, the report must count one interruption.
9. Only then Public.

## Build option

`make youtube=no` builds VideoEdit without any of this: no `Upload/*.m`, no
`Panels/VEUpload*.m`, no `Panels/VELive*.m`, no `Workers/VELive*.m`, no
button in the Record window, no libcurl, no menu item, no texts (they are in the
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
