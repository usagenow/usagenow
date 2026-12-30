![UsageNow](docs/banner.png)

# UsageNow

**AI coding usage tracker for macOS.** Monitor usage, limits, reset times, and activity across Codex, Claude Code, Gemini CLI, Antigravity, Kiro, Warp, OpenCode, Qoder, Qwen Code, Cline, Grok Build, Mistral Vibe, Windsurf, and JetBrains AI — plus explicit connections for DeepSeek, Kimi, OpenRouter, Ollama Cloud, Cursor, GitHub Copilot, Perplexity, ElevenLabs, Z.ai, MiniMax, v0 by Vercel, OpenAI API, and Anthropic API — from the menu bar.

*See what's left. Keep building.*

[usagenow.com](https://usagenow.com) · [Documentation](https://docs.usagenow.com) · [Download](https://github.com/usagenow/usagenow/releases/latest)

## Install

Download the disk image from [usagenow.com](https://usagenow.com) or the [releases page](https://github.com/usagenow/usagenow/releases), then drag UsageNow to Applications. From 0.4.0 onwards UsageNow updates itself; see [Updates](#updates).

A Homebrew cask is written and tested ([docs/homebrew-cask.rb](docs/homebrew-cask.rb)), but not submitted yet: Homebrew accepts a new cask only once the upstream repository is 30 days old and has 30 forks, 30 watchers, or 75 stars.

Requires macOS 15 or later. The app is signed with a Developer ID and notarized by Apple.

## New in 1.6.0

- **Overview** adds an activity heatmap for each account. Choose 30 or 90 days, then hover over a day or use the arrow keys for its exact value. Outlines indicate missing readings. A filled gray cell means zero. Available metrics depend on the provider. Privacy Mode hides credit amounts.
- UsageNow keeps up to 90 days of daily token, request and credit totals on this Mac. It reuses available history and fills gaps as readings arrive. Disabling a provider or changing or deleting a connection clears the corresponding archive. Local tools may supply history again when reconnected. These aggregates stay out of telemetry and the widget snapshot.
- **Settings › Providers** supports search, filters and pins. Pins also appear first in the popover, respecting the active account set. **Connection health** shows the last successful sync and ways to resolve connection problems.
- **Settings › Menu Bar** previews three icon sizes and an optional low-quota indicator. The arrow marks a fresh limit with 15% or less left. Resetting the style preserves each icon's display mode.
- **Usage forecasts** favor recent trends and wait for a second increase after an isolated spike.

## New in 1.5.0

- **Usage forecasts** in the popover and Overview now follow each supported quota window and model family independently. The trend needs at least three fresh observations over 15 minutes. Stale or failed readings, long gaps, resets and unknown window lengths suppress it.
- **Daily allowance** divides the remaining share of a multi-day limit by the time left in 24-hour days. For example, 42% remaining with three days to go gives 14% of the total limit per day. The last partial day gets at most the remaining share. This is a guide based on the latest reading.
- **Settings › Notifications › Smart alerts** is off by default. Turn it on for a single warning per account and limit when the current pace points to exhaustion within an hour and before the next reset. Provider choices, quiet hours, pauses and Privacy Mode apply.
- **Overview › Compare accounts** shows the same limit across your selected accounts, sorted by the most remaining or soonest reset. Select a row to inspect an account. Stale or missing values stay unknown.
- **Overview › Export CSV** saves 7 or 30 days for the current account and provider selection. The CSV includes account labels. Local activity, daily quota peaks and reported organization costs are separate records with explicit time zones. Estimated API prices and reported charges have separate columns. Export is disabled in Privacy Mode.
- **Daily allowance** and **Upcoming resets** are two additional desktop widgets in small, medium and large sizes. Edit each widget to pick its accounts. Both read the same sanitized snapshot as the original widget.

## New in 1.4.2

You can now see usage limits for each added Claude Code account. In Settings › General, turn on Fetch Claude usage limits, then choose which added accounts to include. Each account stays local-only until you enable it, even if you added it before this update.

## New in 1.4.1

The refresh indicator now stops when the refresh finishes, even if you closed the menu bar popover while it was running. This prevents the hidden animation from using CPU while UsageNow is idle.

## New in 1.4.0

- **Overview › Quota history** shows each account’s highest observed daily usage for each limit over 7 or 30 days. Recording starts with the first fresh reading. Empty dates are gaps, and multiple cycles in a day use the highest reading. Disabling a provider, removing an account or replacing its connection clears its history.
- **Interactive widgets** open the matching account in Overview when you click a row or column. A single-account widget opens that account anywhere you click. Your active account set stays the same.
- **Snooze notifications** from the menu bar bell or Settings › Notifications for one hour, until the next local midnight or until the nearest known reset. This applies to usage, reset, balance and budget alerts. Quiet hours still apply when the pause ends.
- **Settings › Providers › Connection health** lists enabled accounts, the time of the last successful sync and any connection problems. The refresh button retries just that account.
- **Settings › Menu Bar › Compact mode** collapses each account into a summary. Click to open the detailed reading.
- **v0 by Vercel** is an optional experimental connection. Add a [v0 API key](https://v0.app/settings/keys) under Settings › Providers. The [billing response](https://v0.app/docs/api/platform/reference/user/get-billing) must include a usable plan limit and remaining amount. Extra on-demand funds are separate.
- **Widget repair** is available in Settings › General. [See the recovery steps](#if-the-widget-shows-gray-bars-or-old-readings).

## New in 1.3.0

- **Settings › Menu Bar › Provider icons** remembers the display mode for each selected account. Choose Automatic, 5-hour, Weekly, 5h + weekly, Time until reset or Icon only. In the paired view the five-hour amount comes first. A dash means that limit is unknown. Billing-only connections have no quota to display.
- **Overview** compares the last seven calendar days, including today, with the previous seven. Missing days or a zero baseline suppress the percentage change. The daily average uses recorded days. The busiest day and top model follow the selected period. Expand Last 30 days to see daily activity.
- **Privacy Mode** is available from the eye in the popover and Settings › Privacy. It hides account and set names, plans, balances, costs and credit amounts. Percentages stay visible. Settings that reveal private details are hidden and alerts pause. The underlying readings remain available when you turn the mode off. WidgetKit can take time to replace a previously rendered widget.
- **Apple Shortcuts** offers Get remaining usage (0–100), Get reset time (date), Switch account set, Open Overview and Refresh usage. Finish setup first. Limit queries use the chosen account and fail on expired or stale readings. Refresh usage runs the normal manual refresh.
- **OpenAI API and Anthropic API** are optional, separate organization expense reports. Their USD amounts use UTC calendar days and may lag activity. Local session estimates remain separate. See [credential requirements](docs/provider-connections.md).

## New in 1.2.0

Mistral Vibe Code shows local models, tokens, and estimated costs. Overview follows the selected remaining or used format and shows account status before the first reading. Antigravity can use the official CLI when the IDE's local quota source is unavailable.

## 1.1.2 widget hotfix

Improves widget recovery after app updates and keeps the last-updated time accurate between refreshes. Existing widget selections and placement are preserved. See [release notes](docs/release-notes-1.1.2.md).

## 1.1.1 hotfix

Fixes the freeze and excessive memory use when enabling Provider icons or reopening the app in that mode. Provider logos now have a consistent menu bar size, including a transparent Antigravity mark. See [release notes](docs/release-notes-1.1.1.md).

## New in 1.1.0

UsageNow 1.1.0 adds Overview (today / 7 / 30 days), Work/Personal/custom account
sets, separate provider icons in the menu bar, per-account Adaptive refresh, balance and reported-spend budget alerts,
and global MiniMax M Plan support. See the
[release notes](docs/release-notes-1.1.0.md) and [acceptance checks](docs/validation-1.1.0.md).
For local development, `scripts/build-local.sh` creates a signed universal app and ZIP,
with update checks and telemetry disabled. It does not install or upload anything.

Settings > Menu Bar > Provider icons shows up to four selected accounts side by
side, with their most critical current limit. Selection and order are remembered;
each icon opens that account first in the shared popover. The UsageNow icon is
the default and returns when the current set has no selected available sources.

Sets change display selection and order; all enabled accounts keep updating and
notifying. Personalized widgets and the CLI still read the full safe snapshot.
Daily/monthly budgets require reported spend with a known reporting calendar
(initially OpenRouter's UTC counters). They warn at 80% and 100%; API-price
estimates are excluded and budgets do not block spending. Other supported
accounts can warn about a low balance, credits or characters.

## What it reads

UsageNow reads what each tool already keeps on your Mac and the usage services you explicitly connect. Undocumented endpoints are labeled Experimental. Which data is available depends on the tool:

| Provider | Usage limits and resets | Activity | Where it comes from |
|---|---|---|---|
| Codex | ✓ from the official `codex app-server` | tokens, requests, models, cost, 30 days | the app-server; `~/.codex/sessions` |
| Claude Code | ✓ experimental, opt-in (see below), plus limits Claude Code reports hitting | tokens, requests, models, cost, 30 days | `~/.claude/projects`, `~/.claude.json` |
| Gemini CLI | — not exposed locally | tokens, requests, models, cost, 30 days | `~/.gemini/tmp` |
| Antigravity | ✓ | — | the app's server on `127.0.0.1`; official `agy /usage` fallback in 0.9.0 |
| Kiro | ✓ monthly credits | credits and prompts, 30 days | Kiro's own log; `~/.kiro/sessions` |
| Warp | — | requests, credits, models; requests over 30 days | Warp's database, read-only |
| OpenCode | — | tokens, requests, models, cost, 30 days | OpenCode's database, read-only |
| Qoder | — | credits and requests, 30 days | `~/.qoder/projects` |
| Qwen Code | — | tokens, requests, models, cost, 30 days | `~/.qwen/projects` |
| Cline | — | tokens, requests, models, the cost Cline records, 30 days | the editor extension's tasks; `~/.cline/data` |
| Grok Build | — | tokens, model calls, models, the cost xAI reports, 30 days | `~/.grok/sessions` |
| Mistral Vibe | — | tokens, models, estimated cost, 30 days by session start | `~/.vibe/logs/session` |
| Windsurf | daily and weekly limits, or billing-cycle credits on older plans | — | Windsurf's cached plan in its local database, read-only |
| JetBrains AI (0.9.0) | monthly AI Assistant quota, or total allowance when monthly counters are absent; reported refill only | — | experimental, local quota XML and bounded quota events from the same IDE's log; live subscription validation pending |
| OpenAI API | — | reported organization spend in USD | OpenAI organization Costs API, Admin key |
| Anthropic API | — | reported organization API spend in USD | Claude Analytics cost report, organization key |
| DeepSeek, Kimi, OpenRouter | balance and spending; OpenRouter's key limit | — | the official API, with your key |
| Ollama Cloud | ✓ session and weekly, experimental | — | `ollama.com`, with your key |
| Cursor | reported personal plan allowance; no team-wide analytics | — | experimental `cursor.com/api/usage-summary`, with your web session |
| GitHub Copilot | reported allowances and absolute credits; no percentage for unlimited/zero-cap placeholders | — | experimental GitHub Copilot endpoint, with your own GitHub token |
| Perplexity | web credit counters; percentage only for a reconciled reported allowance | — | experimental web billing endpoint, with your web session; not a Perplexity API key |
| ElevenLabs | monthly characters and explicit reset date | — | official subscription API, with a restricted `user_read` key |
| Z.ai | Coding Plan quota windows and MCP allowance | — | experimental global `api.z.ai` endpoint, with your key |
| v0 by Vercel (1.4.0, experimental) | included plan allowance and reported reset | — | `api.v0.dev/v1/user/billing`, with your v0 API key |
| MiniMax (1.1.0 candidate) | global M Plan windows and reported resets | — | official `www.minimax.io/v1/token_plan/remains`, with an explicitly supplied subscription key; live account validation pending |

All connections that need an explicit key or session are off by default.
Enable one under **Settings › Providers › Connect**. For Cursor and Perplexity,
**Sign In** opens the official website in an isolated, temporary window. After
**Connect**, press **Check and Save** (or **Check and Add Account**). Only the selected session cookie
is saved in this Mac's Keychain. Existing browser profiles are never imported.
Some SSO providers refuse embedded browsers; a manually supplied named session
cookie (`name=value`) is the fallback. Expired sessions require signing in again.

Copilot uses your token, not VS Code's OAuth client or identity. GitHub may refuse
some token types; a successful billing-API request alone does not validate this
experimental integration. Availability depends on the account, plan, and endpoint;
not every paid plan or token type has been verified. See [connection details](docs/provider-connections.md).

Plans appear when the tool states them — for Codex including Team, Business, and Enterprise, and for Claude a Team seat. Limit windows are whatever the provider reports. An account may have only a weekly limit, for example, and UsageNow never invents a missing window or shows a fake 0%.

**Account limits aren’t model limits.** A 5-hour or weekly window belongs to your account. The **Models today** list shows how today’s activity split across models — tokens and requests — and never a percentage, because no provider reports limits per model.

Counts labeled **today** are local activity observed in files on this Mac. They
include cached input and don’t necessarily match billing or quota consumption.
Account credit/character counters are shown separately and are never labeled
as today's activity unless the source explicitly reports that period.

## Highlights

- **macOS native.** SwiftUI and `MenuBarExtra`. Lives in the menu bar, not the Dock.
- **Optional first-run setup.** Choose providers or skip setup; reopen it in Settings. Existing installations keep their choices without an automatic welcome window.
- **Optional command line.** Install `usagenow status` and `usagenow status --json` in Settings › General. It reads only the safe snapshot, without provider requests or sign-in. [CLI details](docs/cli.md).
- **Codex, Claude Code, Gemini CLI, Antigravity, Kiro, Warp, OpenCode, Qoder, Qwen Code, Cline, and Grok Build** side by side: usage limits and reset times where the tool reports them, and daily token, credit, and request activity.
- **The last 30 days.** A bar per day under each provider, with the month's tokens, estimated cost, and top model — hover a bar for that day.
- **More than one account.** A second Codex or Claude Code folder, or another explicitly connected account, shows as its own section — "Codex · Work" — under a name you choose.
- **Six new providers in 0.8.0.** Windsurf's locally cached limits, plus Cursor, GitHub Copilot, Perplexity, ElevenLabs, and Z.ai connections. Credentials are checked with a read-only usage request before saving, and rate-limit cooldowns apply to manual refresh too.
- **DeepSeek, Kimi, and OpenRouter** balances and spending, and **Ollama Cloud** limits (experimental), with your own API key — kept only in your Keychain and sent only to that provider.
- **Activity by model.** See which models today’s tokens and requests went to — any model, including ones released after this version.
- **What it would have cost.** An estimate of today’s activity at published API prices, with cached tokens priced as cached. A sense of scale, never a bill.
- **Pick your providers, in your order.** Turn each one on or off in Settings › Providers, and drag them into the order the popover and widget should use. A provider that’s off is never refreshed and never read from disk.
- **Left or used.** Every percentage — popover, menu bar, and widget — reads as what's left or what's used, your choice.
- **Notifications about limits.** Optional thresholds per provider (20% and 5% initially), independent reset alerts, and quiet hours in this Mac’s time zone. Quiet alerts are skipped and stale readings do not trigger low-limit alerts.
- **A keyboard shortcut of your own** to open UsageNow from any app, with no extra permissions.
- **Desktop widget.** Small, medium, and large widgets showing what’s left at a glance. In 0.9.0, choose providers and accounts per widget; the large size shows up to four detailed rows with two windows each.
- **Honest widget freshness.** A clock marks old readings per provider. Countdown timers keep ticking between reloads, and a limit's old percentage expires at its reset time until new data arrives. The main app must be running to fetch new usage; the widget reads only its safe snapshot.
- **In your language.** English, German, Spanish, French, Portuguese, Russian, Hebrew, Japanese, Korean, Dutch, Kazakh, Uzbek and Turkish — thirteen languages in 1.0.0. Choose in Settings › General, or follow macOS. Uzbek copy uses the requested Ö, Ğ, Ş and Ç spelling. Widgets and What's New follow the same language.
- **What's New** in Settings › About: every version's changes, shipped inside the app.
- **Any account in the menu bar.** Settings › Menu Bar can show an added account, such as "Codex · Work", instead of the first one.
- **Report a Problem.** Shows you the whole diagnostic report first — versions, screens, settings, what each provider shows, never names, paths, keys, or prompts — and lets you copy it into a blank GitHub issue or open a draft in your mail app.
- **Local-first.** Your usage data stays on your Mac.
- **Updates itself**, and only from a signed release.
- **Open source** under the MIT License.
- **No accounts required.**

## Building

Requires macOS 15 or later and Xcode 26 or later.

Clone the repository, open `UsageNow.xcodeproj`, and run the **UsageNow** scheme. The UsageNow symbol appears in the menu bar; click it to open the popover.

From the command line:

```sh
xcodebuild -project UsageNow.xcodeproj -scheme UsageNow build
xcodebuild -project UsageNow.xcodeproj -scheme UsageNow test
```

### Data sources

- **Codex:** limits and plan come from the official Codex CLI’s app-server (`codex app-server`, `account/rateLimits/read`), which UsageNow runs locally. The app-server authenticates itself, so UsageNow never reads Codex credentials. The CLI is found inside the Codex or ChatGPT app (including `Resources/codex-cli/bin`, where ChatGPT 26.9 moved it), in Homebrew, `/usr/local/bin`, `~/.local/bin`, Bun, or nvm, and last inside the Codex extension for VS Code and the editors built on it. If it’s unavailable, UsageNow falls back to the latest limits recorded in `~/.codex/sessions` and marks them as stale.
- **Claude Code:** activity comes from `~/.claude/projects`, and the plan from `~/.claude.json`. Only timestamps, identifiers, model names, and token counts are extracted. Prompts, responses, and code are never stored, logged, or sent anywhere.
- **Claude usage limits:** experimental and off by default — see below.
- **Gemini CLI:** activity comes from the session recordings Gemini CLI writes to `~/.gemini/tmp/<project>/chats/`. Only message identifiers, timestamps, model names, and token counts are extracted; prompts, responses, thoughts, and tool calls are never decoded. See below.
- **Kiro:** the plan, credit amounts, and reset date from the usage answer Kiro writes to its own log, and each prompt's credits from `~/.kiro/sessions`. UsageNow sends no request to Kiro and never reads the account identifiers on the same log lines.
- **Warp:** request times and outcomes, per-conversation credits, and tokens per model from Warp's SQLite database, opened read-only. Prompt and reply text is never selected.
- **OpenCode:** each answer's time, model, and token counts from `~/.local/share/opencode/opencode.db`, opened read-only. SQLite extracts only those numbers with `json_extract`, so reply text stored in the same JSON never leaves the database.
- **Qoder:** each answer's time, request identifier, and credits from the transcripts in `~/.qoder/projects`. Prompts, replies, and tool results are never decoded, and Qoder's sign-in is never opened. Qoder zeroes token counts, so it shows credits only.
- **Qwen Code:** each answer's identifier, time, model, and token counts from the session recordings in `~/.qwen/projects/<project>/chats`. Messages are never decoded, and `~/.qwen/oauth_creds.json` is never opened. Not yet verified against a live install.
- **Cline:** each API request's time, model, token counts, and the cost Cline recorded, from the tasks the extension saves in VS Code, Cursor, Windsurf, Kiro, VSCodium, or Trae (`…/globalStorage/saoudrizwan.claude-dev/tasks`) and the sessions the CLI saves in `~/.cline/data`. In an editor task, only API request messages are read; the request Cline stored beside the numbers passes through memory and is never kept or logged. Cline's `secrets.json` and the editor's secret storage are never opened.
- **Grok Build:** each finished turn's time, models, token counts, model calls, and the cost xAI reported, from the `turn_completed` lines of `~/.grok/sessions/<project>/<session>/updates.jsonl`. The turn's result text and every other line are never decoded. Not yet verified against a live install.
- **Windsurf:** only `windsurf.settings.cachedPlanInfo` in `~/Library/Application Support/Windsurf/User/globalStorage/state.vscdb`. Daily and weekly limits, reset dates and plan, or billing-cycle credits on older plans. The database is opened read-only; its sign-in entries are never selected. Windsurf needs to run to refresh its cache. This integration provides no token activity; available fields depend on the plan and Windsurf version.
- **Connections you add** (API keys, your GitHub token, or Cursor/Perplexity sessions): stored only in this Mac's Keychain, sent over HTTPS only to the provider's catalog host, for read-only usage requests. Redirects are refused; credentials are deleted when you turn the provider off. The new browser sign-in window is temporary and never imports an existing browser profile. See [connection details](docs/provider-connections.md) for endpoint and permission requirements.
- **JetBrains AI (0.9.0):** experimental, local-only AI Assistant quota. Reads `options/AIAssistantQuotaManager2.xml` under versioned JetBrains IDE configuration folders, and at most the last 4 MiB of that IDE's `idea.log` for a newer complete quota event. Android Studio uses the equivalent Google directories. The newest XML selects one IDE; another IDE's log never replaces it. Without XML, the most recently modified IDE log is selected. The card identifies the IDE and keeps the quota's original timestamp. Monthly percentages exclude purchased top-ups; a total-only cache is labelled Allowance, without a monthly reset. No inferred plan, token activity, currency, credit conversion or top-up counter. Open the IDE with AI Assistant enabled to update its local data. Active-subscription validation remains pending; the cache found on the development Mac only reports Unknown. See [JetBrains integration details](docs/provider-connections.md#jetbrains-ai-local-source-090).

The last 30 days of token and credit activity are computed from the same files each time. Starting in 0.9.0, **quota pace** separately keeps a bounded local history of reported percentages, window labels and reset/capture times in app preferences. A window label may name a model group, but no credentials, account names, prompts, paths or token-activity records are kept. This history is never sent to telemetry or the widget. Disabling a provider, removing an account or changing its connection deletes that source's quota history. A forecast needs at least three fresh samples spanning 15 minutes; unknown durations, stale data, resets and gaps over 35 minutes suppress it. It is an estimate, not a promise, and cannot be reconstructed from token counts.

**Service incidents** (0.9.0) are optional and off by default. Only enabled providers' public OpenAI, Claude, Cursor and GitHub Copilot status pages are checked, at most once every ten minutes during refreshes. Requests contain no account or usage data and use no cookies, credentials, persistent HTTP cache or redirects. Overall service incidents are not a diagnosis of an account connection; a failed status lookup is unknown, not healthy. GitHub incidents are filtered to Copilot components.

UsageNow honors `CODEX_HOME` and `CLAUDE_CONFIG_DIR` when they’re set.

**Added accounts.** In **Settings › Providers**, Codex and Claude Code accept more folders — each read exactly like the first, as the tool would with `CODEX_HOME` or `CLAUDE_CONFIG_DIR` pointing at it — and the API key providers accept more keys, kept and sent like the first. An account's name is the label you type; UsageNow never reads an account's own name or email, and the diagnostic report numbers accounts rather than naming them. An added Claude Code account stays local-only until you turn it on under **Settings › General › Fetch Claude usage limits**, for all added accounts or one by one; its limits are then read with that folder’s own sign-in. Claude Code names the keychain item after the exact `CLAUDE_CONFIG_DIR` path, so choose the same path you start it with.

### Team plans

UsageNow shows the plan of the account signed in on this Mac, and only that account’s own usage. For Claude Team and Enterprise it adds the seat — for example **Team · Premium** — from Claude Code’s cached profile; for Codex it reads the plan the app-server reports, even when rate limits aren’t available. Limits appear exactly when the provider returns them for your session; when it doesn’t, UsageNow says so and keeps showing activity, without estimating anything. It never asks for organization or admin credentials and never shows other members’ usage.

Team support is built from the fields these tools document and cache, and hasn’t yet been checked against a live Team account. If your plan shows incorrectly, please open an issue with the plan label you expected.

### Claude Code usage limits

Claude Code does not currently expose subscription limits through a supported local API. UsageNow can optionally read the existing Claude Code access token from macOS Keychain and query Anthropic’s usage endpoint. This integration is experimental and may require launching Claude Code in Terminal periodically to refresh your session — the Claude app keeps its own sign-in and doesn’t renew the one in your keychain.

**UsageNow never modifies or stores your Claude Code credentials, and never uses your refresh token.**

**No macOS prompt appears — turning on the setting is your consent.** Claude Code saves its sign-in with macOS’s `security` tool, and every save resets which apps may read the item, so reading it through the Keychain API would ask for your login password after each renewal, even after **Always Allow**. UsageNow reads it the way Claude Code itself does, with `/usr/bin/security find-generic-password`, which the item already trusts. The output goes through a pipe into memory; only the access token and its expiry are kept, nothing is written to disk or logged, and the token is sent only to `api.anthropic.com`.

Claude Code’s saved sign-in lasts a few hours and is renewed only when Claude Code itself runs. UsageNow picks up a renewed sign-in on its own: while the saved one is unusable, it checks only when the keychain item last changed — which reads no secret and never shows a prompt — and reads the token again once Claude Code has saved a new one. After you use `claude` in Terminal, limits come back on the next refresh, with no **Try Again**. UsageNow doesn’t run Claude Code itself.

Turn it on in **Settings › General › Fetch Claude usage limits**. When limits can’t be fetched, UsageNow says why in one line — the session needs refreshing, keychain access was denied, or Anthropic’s endpoint didn’t answer — and keeps showing local token, request, model, and plan data. The last limits it did read stay on screen for a day, marked stale and with the fix beside them, even across quitting or updating the app, so a sign-in that expires overnight doesn’t leave an empty panel in the morning. A window that reset since then keeps its row without a percentage (“Reset Mon 22:59 · not updated since”), because nothing says how much of the new window is used.

Independently of that setting, when Claude Code stops a request because a limit was reached, it records the window and its reset time in the session transcript. UsageNow shows that window as used up until it resets. This needs no sign-in and also works when you use Claude Code inside the Claude app, whose sign-in UsageNow can’t read.

### Gemini CLI

UsageNow detects Gemini CLI from its data folder, `~/.gemini`, or an installed `gemini` executable. It reads one setting — which sign-in method is configured — and checks only whether a saved Google sign-in exists. It never opens credential files and never talks to Google.

Gemini CLI doesn’t record usage limits locally, and its quota service needs the Google sign-in, so **UsageNow shows no limits for Gemini CLI** — the card says limits are unavailable and shows today’s tokens, requests, and models. The “Gemini CLI usage” menu bar mode shows the icon until a limit exists.

Google no longer lets personal Google accounts sign in to Gemini CLI; it still works with a Gemini API key, Vertex AI, or Gemini Code Assist Standard and Enterprise.

### Mistral Vibe

Enable **Mistral Vibe** under Settings › Providers and run a Vibe Code CLI session. UsageNow reads token totals, cached tokens and the model saved with each session. The Overview and menu bar charts group cumulative totals by session start. Estimates use bundled API prices for known models. A session that used several models is attributed to the model saved with it.

The reader supports current Vibe session projections and older session metadata. It looks in `~/.vibe/logs/session` by default and accepts absolute paths or `~/` paths from `VIBE_HOME` and `VIBE_SESSION_LOGGING__SAVE_DIR` in UsageNow’s environment. The integration is read-only and has no account connection.

[Vibe CLI session logging](https://docs.mistral.ai/vibe/code/cli/configuration-reference) · [Mistral Vibe icon source](https://github.com/mistralai/mistral-vibe/blob/v3.2.0/distribution/zed/icons/mistral_vibe.svg)

### Antigravity

Older versions of the Antigravity app expose a local language server with a CSRF token in its command line. UsageNow uses that server on `127.0.0.1` to read the quota summary. If the app uses Host Bridge, as reported with Antigravity 2.34.0, use the CLI report below. Antigravity’s limits are shared by groups of models, so each appears as its own window, such as **5-hour · Gemini** or **Weekly · Claude and GPT**.

**UsageNow never reads the Google sign-in Antigravity saved or other processes’ memory.** This IDE path sends requests only to `127.0.0.1`. The loopback server uses a self-signed certificate, which UsageNow accepts for loopback addresses only.

Install Antigravity CLI and sign in using `agy` in Terminal. When the desktop app cannot supply limits, UsageNow can use the official `agy -p /usage --output-format json` report. It checks the CLI version first (1.x, at least 1.1.11), accepts only a successful built-in `usage` command with zero agent turns, and caches reports for at least five minutes. In the menu bar window, the **Antigravity CLI** label identifies reports from the account signed in through the CLI. Sign in to the same account in both tools if you want to compare readings.

If neither source answers, last known limits stay for a day, marked stale. There’s no token or model activity for Antigravity, because it stores conversations in an undocumented binary format and UsageNow doesn’t guess at numbers. UsageNow does not call Google's private quota service directly or extract the CLI's in-memory CSRF token.

### New connections in 0.8.0

Cursor and GitHub Copilot are now **experimental connections**, alongside Perplexity and Z.ai; ElevenLabs uses an official API. All five require an explicit connection. Experimental APIs can change, and plan or token compatibility is not universal. No future provider is represented as working before it has an implementation.

## Updates

UsageNow checks for and installs signed updates. **Settings › General** holds the switch and a Check Now button.

An update is installed only if it is signed with the private half of the EdDSA key whose public half is in the app’s `Info.plist`. That private key lives in the maintainer’s keychain and is in no build, no script, and no part of this repository, so nothing published here can produce an update UsageNow will accept. A build without the public key — anything not made by the release process, including a build you make yourself — doesn’t start the updater at all.

A check asks `usagenow.com` for the feed and nothing more: system profiling is off, so no identifier, version history, or hardware information is sent.

Releases are signed into the feed with `scripts/appcast.sh`, which refuses to publish a feed where two releases share a build number — the updater compares those, and the update would silently never appear.

## Desktop widget

UsageNow ships a WidgetKit extension with small and medium sizes; 0.9.0 adds a large size and per-widget selection.

- **Small** is a glance: each enabled provider’s tightest window — the one with the least left — plus the next reset. With a single provider it expands to show the window name and reset time.
- **Medium** gives each provider a column with its windows, percentage, and reset times. With three or more providers it switches to one row per provider, so each stays readable.
- **Large** shows up to four provider/account rows, with two reported quota windows and their reset times per row.
- **Edit Widget › Providers and accounts** chooses this widget's sources. An empty selection follows the app, preserving the previous default. Local stable identifiers preserve a choice across account renames; a removed or disabled account never falls back to another account. The configuration query reads only the sanitized snapshot.
- With more providers than fit, the ones closest to a limit are shown. Model details stay in the app.
- Percentages follow **Settings › General › Show limits as**: left by default, or used. A provider without limits shows today's tokens, or credits for Kiro, Warp, and Qoder, and in the medium widget's rows a chart of its last two weeks — the shape of the activity as shares of the busiest day, never amounts.
- An added account has its own row, such as "Codex · Work".
- Disabled providers never appear, quota that isn’t available reads “Usage limits unavailable”, and old data stays visible with an “Updated … ago” note. No placeholder or fabricated values.
- The snapshot reader tolerates unknown providers and fields from newer app versions. An unreadable or missing snapshot asks you to open UsageNow instead of guessing values.

**The widget never touches providers.** It can’t read any tool's files or databases, reach Antigravity, open the keychain, run `codex app-server`, or call any service. The main app publishes a sanitized snapshot to a shared App Group container, and the widget only renders that. The provider and credential code isn’t compiled into the widget target at all.

### If the widget shows gray bars or old readings

Open **Settings › General › Widget › Check and Repair** in the installed release. The panel checks whether macOS reports a UsageNow widget and shows the newest reading in the shared data. A widget can appear in this list while Notification Center still displays a placeholder.

1. Choose **Repair Widget** to rebuild the shared data from the current readings, register the installed UsageNow extension again and request a redraw. This keeps widget placements, account selections and Privacy Mode. It makes no provider requests.
2. Click the date in the menu bar to check the result. If gray bars remain, choose **Restart Notification Center** in the same panel and confirm. All widgets and notification banners on this Mac may disappear briefly. UsageNow waits for macOS to relaunch the current user's Notification Center before requesting another redraw.

The second step only runs after confirmation. Launching UsageNow, installing updates and checking or repairing the widget never restart Notification Center.

### Signing and the widget

The widget reads from an App Group, which needs a signing team. Signing settings live in a git-ignored `Config/Local.xcconfig`:

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
# then set DEVELOPMENT_TEAM to your team ID
```

Without it, UsageNow builds ad-hoc and works normally; the widget just shows “Open UsageNow to load usage data.”

### Trying different states

Real providers run by default. For development, mock providers accept a scenario at launch: `normal`, `high`, `critical`, `unavailable`, `notInstalled`, `notAuthenticated`, `failing`, or `loading`.

```sh
open UsageNow.app --args -UsageNowMockCodex critical -UsageNowMockClaude failing -UsageNowMockGemini normal -UsageNowMockAntigravity high
```

The shared scheme includes these as disabled launch arguments, which you can enable under **Product › Scheme › Edit Scheme › Run › Arguments**. SwiftUI previews cover the same states without running the app.

## Architecture

```
Shared/         Code in both the app and the widget: provider catalog,
                usage models, formatters, widget snapshot, widget views
UsageNowWidget/ The extension itself: entry point and timeline provider
UsageNow/
  App/          Entry point and composition root (AppState)
  Domain/       Normalized models: ProviderSnapshot, UsageWindow, UsagePercentage, UsageLevel…
  Providers/    UsageProvider protocol; one folder per tool (Codex, Claude Code, Gemini,
                Antigravity, Kiro, Warp, OpenCode, Qoder, Qwen Code, Cline, Grok Build, Windsurf),
                API-key providers, mocks,
                and shared readers (incremental JSONL, read-only SQLite)
  Services/     UsageStore, auto-refresh, launch at login, keychain storage,
                updates, widget snapshot, diagnostic report
  Preferences/  User preferences, provider selection, and option types
  Features/     MenuBar popover and Settings UI
  Components/   Shared views
  Utilities/    Formatters and app info
```

- **`ProviderCatalog`** is the single source of provider metadata — identifier, display name, artwork, and whether it’s available or on the roadmap.
- **Providers** turn tool-specific data into a normalized `ProviderSnapshot` with any number of usage windows and optional plan, model, balance, and activity — today's totals and a 30-day `ActivityHistory`. Views depend only on this normalized state and hide data a provider doesn’t have.
- **`UsageStore`** refreshes all providers concurrently. It keeps the last good data when a refresh fails and exposes loading, empty, and per-provider error states.
- **`WidgetSnapshotWriter`** is the only path from provider data to the widget. It drops disabled and not-installed providers, copies each display field explicitly and writes atomically. Routine updates skip redundant reloads. A manual repair can recreate a missing file even if the readings are unchanged.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). To report a security issue, see [SECURITY.md](SECURITY.md).

## Special Thanks

See all contributors in **Settings › About › Special Thanks** or on [usagenow.com](https://usagenow.com/special-thanks).

Thank you to [@ReBel-devv](https://github.com/ReBel-devv) for adding per-account Claude Code limits, making access opt-in and testing what happens when an account is removed during a refresh in [PR #3](https://github.com/usagenow/usagenow/pull/3).

Thank you to [@kanavnet](https://github.com/kanavnet) for tracking down the hidden animation, fixing it and adding a regression test in [PR #4](https://github.com/usagenow/usagenow/pull/4).

## License

UsageNow source code is licensed under the MIT License. The UsageNow name, logo, icon, and other brand assets are not covered by the MIT License.

See [LICENSE](LICENSE).

Release packaging uses the pinned tooling in `scripts/requirements-dmg.txt`. Install it in a Python virtual environment and set `DMGBUILD_BIN` to its `dmgbuild` executable before running `scripts/release.sh`. The compact image layout is written directly without automating Finder.
