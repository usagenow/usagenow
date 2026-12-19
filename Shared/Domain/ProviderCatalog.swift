import Foundation

/// Identifies a tool UsageNow can track, including ones still on the roadmap.
///
/// These raw values are persisted, so they must stay stable. Display names
/// live in `ProviderCatalog` and are never used as identifiers.
/// Case order is display order.
enum ProviderID: String, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case codex
    case claudeCode
    case gemini
    case antigravity
    case kiro
    case warp
    case opencode
    case qoder
    case qwen
    case cline
    case grok
    case mistral
    case windsurf
    case jetbrains
    case deepseek
    case kimi
    case openrouter
    case ollama
    case cursor
    case copilot
    case perplexity
    case elevenlabs
    case zai
    case minimax
    case v0
    case openAIAPI
    case anthropicAPI

    var isOrganizationCostReport: Bool { self == .openAIAPI || self == .anthropicAPI }

    var id: String { rawValue }

    /// Product name. Never localized.
    var displayName: String { ProviderCatalog.definition(for: self).displayName }

    var isAvailable: Bool { ProviderCatalog.definition(for: self).availability == .available }

    static func < (lhs: ProviderID, rhs: ProviderID) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

enum ProviderAvailability: Sendable, Equatable {
    /// Implemented and can be turned on.
    case available
    /// A roadmap entry. No integration, no credentials, no network or file access.
    case comingSoon
}

/// Everything the UI needs to know about a provider, in one place.
struct ProviderDefinition: Sendable, Identifiable, Equatable {
    let id: ProviderID
    /// Never localized.
    let displayName: String
    /// Shown under the name for available providers.
    let summary: LocalizedStringResource?
    let availability: ProviderAvailability
    /// Official artwork, when UsageNow already ships it.
    let logoAssetName: String?
    /// Neutral placeholder used when there's no official artwork.
    let symbolName: String
    /// Set for providers read with the person's own API key: the only host
    /// that key is ever sent to, and where to create one.
    var apiKey: APIKeyConnection? = nil
    /// Read from a source the service doesn't document, so it may stop
    /// working without notice. Labeled as such wherever it's offered.
    var isExperimental = false
}

/// How a provider connected with an API key talks to its service.
struct APIKeyConnection: Sendable, Equatable {
    /// The one host the key is sent to. Requests anywhere else are refused.
    let host: String
    /// The provider's page for creating a key.
    let keysPage: URL
    /// The credential is always supplied explicitly in Settings. Existing
    /// app/browser sign-ins are never searched or imported automatically.
    var authentication: Authentication = .bearer

    enum Authentication: Sendable, Equatable {
        case bearer
        case elevenLabs
        case anthropicAdmin
        case githubToken
        case cursorSession
        case perplexitySession

        var isSession: Bool { self == .cursorSession || self == .perplexitySession }

        var cookieNames: [String] {
            switch self {
            case .cursorSession: ["WorkosCursorSessionToken", "__Secure-next-auth.session-token", "next-auth.session-token"]
            case .perplexitySession: ["__Secure-authjs.session-token", "authjs.session-token", "__Secure-next-auth.session-token", "next-auth.session-token"]
            default: []
            }
        }
    }
}

/// The single source of truth for provider metadata.
///
/// Roadmap entries exist here so the UI can list them; they have no
/// integration behind them.
enum ProviderCatalog {
    static let all: [ProviderDefinition] = [
        ProviderDefinition(
            id: .codex,
            displayName: "Codex",
            summary: "Track Codex usage and limits.",
            availability: .available,
            logoAssetName: "OpenAILogo",
            symbolName: "terminal"
        ),
        ProviderDefinition(
            id: .claudeCode,
            displayName: "Claude Code",
            summary: "Track Claude Code usage and limits.",
            availability: .available,
            logoAssetName: "ClaudeLogo",
            symbolName: "asterisk"
        ),
        ProviderDefinition(
            id: .gemini,
            displayName: "Gemini CLI",
            summary: "Track Gemini CLI activity by model.",
            availability: .available,
            logoAssetName: "GeminiLogo",
            symbolName: "sparkle"
        ),
        ProviderDefinition(
            id: .antigravity,
            displayName: "Antigravity",
            summary: "Track Antigravity limits while the Antigravity app runs.",
            availability: .available,
            logoAssetName: "AntigravityLogo",
            symbolName: "circle.hexagonpath"
        ),
        ProviderDefinition(
            id: .kiro,
            displayName: "Kiro",
            summary: "Track Kiro credits and monthly limits.",
            availability: .available,
            logoAssetName: "KiroLogo",
            symbolName: "sparkles"
        ),
        ProviderDefinition(
            id: .warp,
            displayName: "Warp",
            summary: "Track Warp agent requests and credits.",
            availability: .available,
            logoAssetName: "WarpLogo",
            symbolName: "terminal"
        ),
        ProviderDefinition(
            id: .opencode,
            displayName: "OpenCode",
            summary: "Track OpenCode tokens and models.",
            availability: .available,
            logoAssetName: "OpenCodeLogo",
            symbolName: "chevron.left.forwardslash.chevron.right"
        ),
        ProviderDefinition(
            id: .qoder,
            displayName: "Qoder",
            summary: "Track Qoder credits.",
            availability: .available,
            logoAssetName: "QoderLogo",
            symbolName: "circle.dashed"
        ),
        ProviderDefinition(
            id: .qwen,
            displayName: "Qwen Code",
            summary: "Track Qwen Code tokens and models.",
            availability: .available,
            logoAssetName: "QwenLogo",
            symbolName: "circle.dashed"
        ),
        ProviderDefinition(
            id: .cline,
            displayName: "Cline",
            summary: "Track Cline tokens, requests, and cost.",
            availability: .available,
            logoAssetName: "ClineLogo",
            symbolName: "chevron.left.forwardslash.chevron.right"
        ),
        ProviderDefinition(
            id: .grok,
            displayName: "Grok Build",
            summary: "Track Grok Build tokens, models, and cost.",
            availability: .available,
            logoAssetName: "GrokLogo",
            symbolName: "terminal"
        ),
        ProviderDefinition(
            id: .mistral,
            displayName: "Mistral Vibe",
            summary: "Track Vibe Code tokens, models, and estimated cost.",
            availability: .available,
            logoAssetName: "MistralLogo",
            symbolName: "terminal"
        ),
        ProviderDefinition(
            id: .windsurf,
            displayName: "Windsurf",
            summary: "Track Windsurf daily and weekly limits.",
            availability: .available,
            logoAssetName: "WindsurfLogo",
            symbolName: "wind"
        ),
        ProviderDefinition(
            id: .jetbrains,
            displayName: "JetBrains AI",
            summary: "Track AI Assistant limits from your JetBrains IDE.",
            availability: .available,
            logoAssetName: "JetBrainsLogo",
            symbolName: "square.stack.3d.up",
            isExperimental: true
        ),
        ProviderDefinition(
            id: .deepseek,
            displayName: "DeepSeek",
            summary: "Track your DeepSeek API balance.",
            availability: .available,
            logoAssetName: "DeepSeekLogo",
            symbolName: "circle.dashed",
            apiKey: APIKeyConnection(host: "api.deepseek.com", keysPage: URL(string: "https://platform.deepseek.com/api_keys")!)
        ),
        ProviderDefinition(
            id: .kimi,
            displayName: "Kimi",
            summary: "Track your Kimi API balance.",
            availability: .available,
            logoAssetName: "KimiLogo",
            symbolName: "moon",
            apiKey: APIKeyConnection(host: "api.moonshot.ai", keysPage: URL(string: "https://platform.moonshot.ai/console/api-keys")!)
        ),
        ProviderDefinition(
            id: .openrouter,
            displayName: "OpenRouter",
            summary: "Track OpenRouter spending and key limits.",
            availability: .available,
            logoAssetName: "OpenRouterLogo",
            symbolName: "arrow.triangle.branch",
            apiKey: APIKeyConnection(host: "openrouter.ai", keysPage: URL(string: "https://openrouter.ai/settings/keys")!)
        ),
        ProviderDefinition(
            id: .ollama,
            displayName: "Ollama Cloud",
            summary: "Track Ollama Cloud session and weekly limits.",
            availability: .available,
            logoAssetName: "OllamaLogo",
            symbolName: "cloud",
            apiKey: APIKeyConnection(host: "ollama.com", keysPage: URL(string: "https://ollama.com/settings/keys")!),
            isExperimental: true
        ),
        ProviderDefinition(
            id: .cursor,
            displayName: "Cursor",
            summary: "Track Cursor plan usage.",
            availability: .available,
            logoAssetName: "CursorLogo",
            symbolName: "cursorarrow",
            apiKey: APIKeyConnection(host: "cursor.com", keysPage: URL(string: "https://cursor.com/dashboard")!, authentication: .cursorSession),
            isExperimental: true
        ),
        ProviderDefinition(
            id: .copilot,
            displayName: "GitHub Copilot",
            summary: "Track Copilot allowances and credits.",
            availability: .available,
            logoAssetName: "CopilotLogo",
            symbolName: "chevron.left.forwardslash.chevron.right",
            apiKey: APIKeyConnection(host: "api.github.com", keysPage: URL(string: "https://github.com/settings/tokens")!, authentication: .githubToken),
            isExperimental: true
        ),
        ProviderDefinition(
            id: .perplexity, displayName: "Perplexity",
            summary: "Track Perplexity web credits.", availability: .available,
            logoAssetName: "PerplexityLogo", symbolName: "magnifyingglass",
            apiKey: APIKeyConnection(host: "www.perplexity.ai", keysPage: URL(string: "https://www.perplexity.ai/account/usage")!, authentication: .perplexitySession),
            isExperimental: true
        ),
        ProviderDefinition(
            id: .elevenlabs, displayName: "ElevenLabs",
            summary: "Track ElevenLabs character usage.", availability: .available,
            logoAssetName: "ElevenLabsLogo", symbolName: "waveform",
            apiKey: APIKeyConnection(host: "api.elevenlabs.io", keysPage: URL(string: "https://elevenlabs.io/app/settings/api-keys")!, authentication: .elevenLabs)
        ),
        ProviderDefinition(
            id: .zai, displayName: "Z.ai",
            summary: "Track Z.ai Coding Plan limits.", availability: .available,
            logoAssetName: nil, symbolName: "z.square",
            apiKey: APIKeyConnection(host: "api.z.ai", keysPage: URL(string: "https://z.ai/manage-apikey/apikey-list")!),
            isExperimental: true
        ),
        ProviderDefinition(
            id: .minimax, displayName: "MiniMax",
            summary: "Track MiniMax M Plan limits.", availability: .available,
            logoAssetName: "MiniMaxLogo", symbolName: "m.square",
            apiKey: APIKeyConnection(host: "www.minimax.io", keysPage: URL(string: "https://platform.minimax.io/console/plan")!)
        ),
        ProviderDefinition(
            id: .v0, displayName: "v0 by Vercel",
            summary: "Track your v0 plan allowance.", availability: .available,
            logoAssetName: "V0Logo", symbolName: "v.square",
            apiKey: APIKeyConnection(host: "api.v0.dev", keysPage: URL(string: "https://v0.app/settings/keys")!),
            isExperimental: true
        ),
        ProviderDefinition(
            id: .openAIAPI, displayName: "OpenAI API",
            summary: "Track organization API costs in USD.", availability: .available,
            logoAssetName: "OpenAILogo", symbolName: "chart.bar",
            apiKey: APIKeyConnection(host: "api.openai.com",
                keysPage: URL(string: "https://platform.openai.com/settings/organization/admin-keys")!)
        ),
        ProviderDefinition(
            id: .anthropicAPI, displayName: "Anthropic API",
            summary: "Track organization API costs in USD.", availability: .available,
            logoAssetName: "ClaudeLogo", symbolName: "chart.bar",
            apiKey: APIKeyConnection(host: "api.anthropic.com",
                keysPage: URL(string: "https://platform.claude.com/settings/admin-keys")!, authentication: .anthropicAdmin)
        ),
    ]

    static func definition(for id: ProviderID) -> ProviderDefinition {
        // Every case is listed above; the fallback keeps this total.
        all.first { $0.id == id }
            ?? ProviderDefinition(id: id, displayName: id.rawValue, summary: nil, availability: .comingSoon, logoAssetName: nil, symbolName: "circle.dashed")
    }

    static var available: [ProviderDefinition] {
        all.filter { $0.availability == .available }
    }

    static var comingSoon: [ProviderDefinition] {
        all.filter { $0.availability == .comingSoon }
    }

    static var availableIDs: Set<ProviderID> {
        Set(available.map(\.id))
    }
}
