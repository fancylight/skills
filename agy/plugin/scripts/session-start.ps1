$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

try {
    $context = ConvertFrom-Json -InputObject ([Console]::In.ReadToEnd())
    $id = [guid]::Empty
    if ([guid]::TryParseExact([string]$context.conversationId, 'D', [ref]$id) -and $id -ne [guid]::Empty) {
        $response = @{
            injectSteps = @(@{
                systemMessage = @{
                    systemMessage = "Antigravity SessionStart conversationId: $($id.ToString('D')). Use this only as the current conversation ID for an authorized Flow Board association."
                }
            })
        }
        $response | ConvertTo-Json -Depth 5 -Compress
        exit 0
    }
} catch {
    # Missing or malformed context leaves optional conversation linking unavailable.
}

'{}'
