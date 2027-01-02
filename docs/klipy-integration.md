# KLIPY integration

The migration uses KLIPY GIF API v1 for native and website search and trending. Build 52 is the current KLIPY review build; its App Store Connect/TestFlight state is not verified in this repository.

## Configuration

- Create/manage a key in the [KLIPY Partner Panel](https://partner.klipy.com/). Testing keys are limited to 100 requests per hour; request production access before expanding distribution.
- Native targets read `KLIPY_API_KEY` from their build configuration. Website builds read `KLIPY_API_KEY`. Never commit keys; client API keys are necessarily included in distributed client builds.
- The compact Messages/keyboard sharing path requires written KLIPY approval for local resizing and retained normalized media. Until that approval is obtained, `KLIPY_MEDIA_PROCESSING_APPROVED` defaults to `NO`; browsing works, provider media processing and sticker cache use are gated, and the release script refuses an archive/upload. `KLIPY_REVIEW_PENDING=YES` alone does not enable media processing and is not accepted for packaging.
- After approval, set `KLIPY_MEDIA_PROCESSING_APPROVED=YES` in the local build environment and implement any expiration/invalidation requirements supplied by KLIPY before distributing.

## Behavior

- Requests originate on the end-user client at `https://api.klipy.com/api/v1/{key}/gifs/{trending|search}`.
- Paging uses `page` and `has_next`. Native searches fetch 24 results; the keyboard fetches 8, respecting KLIPY's minimum page size.
- Search queries preserve submitted text. Requests use `content_filter=high`, `locale=us`, and `format_filter=gif`.
- Result order is preserved. Unsupported ads or incomplete records fail the page instead of silently removing results. Configure a GIF-only, non-ad integration in the Partner Panel; ad rendering is not implemented.
- The grid loads the provider's small GIF previews directly. Only the selected full GIF is downloaded into a temporary local file, which is removed after processing. The normalized 288×288 sticker is then written to the app's Caches/TinyGIFAttachments directory and reused by identifier; iOS may purge it, and the app has no explicit cache expiry.
- Attribution is visible as “Powered by KLIPY”; search placeholders say “Search KLIPY”. The app itself does not create a customer account or send typed text, but KLIPY receives search terms, media requests, IP address, and request metadata under its own privacy policy.
- The existing 288×288 encoder preserves all frames where possible, reduces palette detail before frames, and retains both endpoints and full duration when reduction is necessary.

## Release

Run `scripts/release-testflight.sh <number> --validate` to verify API access without accepting an unresolved media-processing approval. Archive/upload requires written approval (`KLIPY_MEDIA_PROCESSING_APPROVED=YES`). `KLIPY_REVIEW_PENDING=YES` and `KLIPY_INTERNAL_TESTING=YES` are metadata only: they never enable media processing and are blocked for packaging. Review App Store privacy and metadata before a KLIPY release.

## Current terms and privacy review

The KLIPY API Terms (last updated 2026-06-23) allow users to access, select, and post KLIPY content but say: “You may not cache or store KLIPY Content [other than the search results thumbnails stored within a user’s copy of your Application.]” They also require visible KLIPY attribution, prohibit KLIPY marks in the app name/branding, and require the app to make clear it is independently developed and not a KLIPY product. The KLIPY Privacy Policy (last updated 2026-12-24; checked 2027-01-02) says that where KLIPY processes personal information on behalf of a partner through the partner’s integration of KLIPY’s APIs, KLIPY generally acts as a processor or service provider and the partner’s privacy policy applies. Its collection sections say KLIPY collects IP address, the search history and content viewed associated with the requesting IP address, usage and diagnostic information, and may use search terms, content viewed, approximate location from IP address, device type, integration partner, and usage events for analytics and advertising. Its retention section has no fixed period: it keeps personal information while an account is open or as otherwise necessary to provide services, longer where needed for legal obligations or disputes, then retains depersonalized or aggregated data. These are the reasons written approval and a deliberate App Privacy label are required; neither is inferred by the review-pending build flag.

See [KLIPY API documentation](https://docs.klipy.com/), [API terms](https://klipy.com/support/api-terms), and [privacy policy](https://klipy.com/support/privacy-policy).

## Internal-testing metadata

`KLIPY_INTERNAL_TESTING=YES` is retained as build metadata only. It no longer enables compact KLIPY sharing, selected-GIF download, normalization, or cache use, and `scripts/release-testflight.sh` blocks archive/upload because there is no enforced internal-only upload option in the `asc` pipeline. For unapproved local evaluation use the owned starter fixtures and simulator/development builds; KLIPY sharing shows `GIF sharing is not available yet`. Public distribution still requires written KLIPY approval and its caching requirements.

Cache version 16 regenerates attachments at the 50% larger dimensions. Build 50’s preloading and “Preparing…” tile treatment did not resolve the physical-device staging issue and have been removed. The app calls Apple’s direct-send API, but automatic sending remains unverified and reported not working on the owner’s phone.

The owner reproduced staging on iOS 27.0.1 in a blue iMessage conversation with an empty compose box. The simulator did not reproduce the interaction, and protocol-double tests verify API invocation only; they do not establish automatic sending in Messages.

## Owner-requested App Store review while approval is pending

`KLIPY_REVIEW_PENDING=YES` is release timing metadata only. It does not enable the sharing path, selected-GIF download, local normalization, or sticker cache; `KlipyService.mediaProcessingEnabled` returns false unless `KLIPY_MEDIA_PROCESSING_APPROVED=YES` or `KLIPY_INTERNAL_TESTING=YES` is also set. `scripts/release-testflight.sh` blocks archive/upload with `KLIPY_REVIEW_PENDING=YES` alone, so a public review build cannot ship with unapproved or broken processing. Set `KLIPY_MEDIA_PROCESSING_APPROVED=YES` only after written KLIPY approval; that mode does not grant provider approval by itself.
