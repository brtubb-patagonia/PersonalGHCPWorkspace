# Atlassian OAuth 2.0 setup — run once to get a refresh token for headless Confluence access.
# Prereqs: set ATLASSIAN_CLIENT_ID and ATLASSIAN_CLIENT_SECRET as Windows user env vars.
# Saves ATLASSIAN_REFRESH_TOKEN (and confirms CLIENT_ID/SECRET are already set).

$ClientId     = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_ID',     'User')
$ClientSecret = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_SECRET',  'User')

if (-not $ClientId)     { $ClientId     = Read-Host "ATLASSIAN_CLIENT_ID not set — enter Client ID" }
if (-not $ClientSecret) { $ClientSecret = Read-Host "ATLASSIAN_CLIENT_SECRET not set — enter Client Secret" }

$state       = [System.Guid]::NewGuid().ToString("N")
$redirectUri = "http://localhost:8080/callback"
$scopes      = "read:page:confluence write:page:confluence read:space:confluence search:confluence read:me offline_access"

$authUrl = "https://auth.atlassian.com/authorize" +
    "?audience=api.atlassian.com" +
    "&client_id=$ClientId" +
    "&scope=$([uri]::EscapeDataString($scopes))" +
    "&redirect_uri=$([uri]::EscapeDataString($redirectUri))" +
    "&state=$state" +
    "&response_type=code" +
    "&prompt=consent"

$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add("http://localhost:8080/")
$listener.Start()

Write-Host "Opening browser for Atlassian consent screen..."
Start-Process $authUrl
Write-Host "Waiting for callback (Ctrl+C to cancel)..."

$async = $listener.BeginGetContext($null, $null)
try {
    while (-not $async.AsyncWaitHandle.WaitOne(500)) { }
    $context = $listener.EndGetContext($async)
    $request = $context.Request

    $query  = $request.Url.Query.TrimStart("?")
    $params = @{}
    foreach ($pair in $query.Split("&")) {
        $kv = $pair.Split("=", 2)
        if ($kv.Length -eq 2) { $params[$kv[0]] = [uri]::UnescapeDataString($kv[1]) }
    }

    $html = "<html><body style='font-family:sans-serif;padding:2em'><h2>Done - you can close this tab.</h2></body></html>"
    $buf  = [System.Text.Encoding]::UTF8.GetBytes($html)
    $resp = $context.Response
    $resp.ContentLength64 = $buf.Length
    $resp.OutputStream.Write($buf, 0, $buf.Length)
    $resp.OutputStream.Close()
} finally {
    $listener.Stop()
}

if ($params["state"] -ne $state) { Write-Host "ERROR: state mismatch"; exit 1 }
$code = $params["code"]
if (-not $code) { Write-Host "ERROR: no auth code in callback"; exit 1 }

Write-Host "Exchanging code for tokens..."

$tokenBody = @{
    grant_type    = "authorization_code"
    client_id     = $ClientId
    client_secret = $ClientSecret
    code          = $code
    redirect_uri  = $redirectUri
} | ConvertTo-Json

$tokens = Invoke-RestMethod `
    -Uri         "https://auth.atlassian.com/oauth/token" `
    -Method      Post `
    -ContentType "application/json" `
    -Body        $tokenBody `
    -ErrorVariable tokenErr `
    -ErrorAction   SilentlyContinue

if ($tokenErr) {
    Write-Host "ERROR: token exchange failed"
    Write-Host $tokenErr
    exit 1
}

if (-not $tokens.refresh_token) {
    Write-Host "ERROR: no refresh_token in response (is offline_access scope enabled on the app?)"
    Write-Host "Response: $($tokens | ConvertTo-Json)"
    exit 1
}

[System.Environment]::SetEnvironmentVariable("ATLASSIAN_REFRESH_TOKEN", $tokens.refresh_token, "User")
Write-Host ""
Write-Host "Saved ATLASSIAN_REFRESH_TOKEN to Windows user environment variables."
Write-Host ""

$h = @{ Authorization = "Bearer $($tokens.access_token)" }
$me = Invoke-RestMethod -Uri "https://api.atlassian.com/me" -Headers $h -ErrorAction SilentlyContinue -ErrorVariable meErr
if ($meErr) {
    Write-Host "Warning: identity smoke test failed: $meErr"
} else {
    Write-Host "Verified - logged in as: $($me.displayName) ($($me.email))"
}
