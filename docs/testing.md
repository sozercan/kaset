# Testing Kaset

Run [Scripts/test.sh](../Scripts/test.sh) for unit tests or `Scripts/test.sh --filter YouTubeCommentTimestampsTests` for one suite. The [CI workflow](../.github/workflows/tests.yml) lists the supported runners. See the [unit tests](../Tests/KasetTests/) for examples.

## Environment isolation

Use temporary storage and mock transports. Keep tests isolated from actual accounts, cookies, notifications and Spotlight. [Issue #606](https://github.com/sozercan/kaset/issues/606) tracks the remaining test-host assumptions. UI tests take over the desktop and require approval.

YouTube Ask compatibility checks may inspect the initial panel without submitting a prompt. Generating a response from a suggestion or typed prompt requires separate approval. Keep fixtures synthetic. Localize interface text and preserve server-provided content.

## Manual release checks

- Use a disposable profile to check login, Home, search, sign-out and re-login.
- Check playback, track changes and media keys. Close the main window during inline YouTube playback. Audio should continue without a floating window. Reopen it and check that the same video returns without a second audio stream.
- Navigate by keyboard with VoiceOver. Check that controls, especially icon-only buttons, have meaningful spoken labels.
- Verify Ask stays hidden on unsupported profiles. On eligible watch pages, open the panel from the toolbar. Dismiss it with Escape and by clicking outside, then confirm the conversation survives reopening.
