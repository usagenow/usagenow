# UsageNow 1.4.2

Build 25 · macOS 15 or later · Apple silicon and Intel

## Usage limits for added Claude Code accounts

In Settings › General, turn on Fetch Claude usage limits, then choose which added accounts to include. Each account stays local-only until you enable it, even if you added it before this update.

For each account you enable, UsageNow reads its Claude Code access token from macOS Keychain and sends it only to `api.anthropic.com` to fetch limits. Removing an account clears its cached limits and discards pending results.

This feature is experimental. Choose the same folder you use for `CLAUDE_CONFIG_DIR`. [Learn how to set up multiple accounts](https://docs.usagenow.com/providers/claude-code#more-than-one-account).

## Special Thanks

Thank you to [@ReBel-devv](https://github.com/ReBel-devv) for adding per-account Claude Code limits, making access opt-in and testing what happens when an account is removed during a refresh in [PR #3](https://github.com/usagenow/usagenow/pull/3). See all contributors in **Settings › About › Special Thanks** and on [usagenow.com](https://usagenow.com/special-thanks).

## Update

Choose **Settings › General › Check Now** or download **UsageNow-1.4.2.dmg** below.

Signed with Developer ID and notarized by Apple.

SHA-256 `e154a35229d96a8c78be8db9249c39ef95a6c2699603e004691ca62d5210a136`
