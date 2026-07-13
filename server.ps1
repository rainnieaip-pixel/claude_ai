<#
  Minimal static file server for Super Underwriter Offline AI.
  Uses only the built-in .NET HttpListener - no Python, Node, or third-party
  runtime is required. Binds to 127.0.0.1 only, so it is never reachable
  from outside the local machine.
#>
param(
  [string]$Root = $PSScriptRoot,
  [int]$Port = 43127
)

$listener = New-Object System.Net.HttpListener
$prefix = "http://127.0.0.1:$Port/"
$listener.Prefixes.Add($prefix)

try {
  $listener.Start()
} catch {
  Write-Host "Failed to start server on $prefix : $_"
  Write-Host "Another process may already be using port $Port."
  exit 1
}

Write-Host "Super Underwriter Offline AI - static server running at $prefix"
Write-Host "Serving files from: $Root"
Write-Host "Press CTRL+C in this window to stop the server."

$mime = @{
  ".html" = "text/html"; ".htm" = "text/html"; ".css" = "text/css"; ".js" = "application/javascript"
  ".json" = "application/json"; ".png" = "image/png"; ".jpg" = "image/jpeg"; ".jpeg" = "image/jpeg"
  ".gif" = "image/gif"; ".svg" = "image/svg+xml"; ".ico" = "image/x-icon"; ".wasm" = "application/wasm"
  ".woff" = "font/woff"; ".woff2" = "font/woff2"; ".txt" = "text/plain"; ".pdf" = "application/pdf"
  ".map" = "application/json"
}

while ($listener.IsListening) {
  try {
    $context = $listener.GetContext()
    $request = $context.Request
    $response = $context.Response

    $localPath = [Uri]::UnescapeDataString($request.Url.LocalPath)
    if ($localPath -eq "/") { $localPath = "/index.html" }

    $relative = $localPath.TrimStart("/").Replace("/", [IO.Path]::DirectorySeparatorChar)
    $filePath = Join-Path $Root $relative
    $fullRoot = (Resolve-Path $Root).Path

    if ((Test-Path $filePath -PathType Leaf) -and ((Resolve-Path $filePath).Path.StartsWith($fullRoot))) {
      $ext = [IO.Path]::GetExtension($filePath).ToLower()
      $contentType = $mime[$ext]
      if (-not $contentType) { $contentType = "application/octet-stream" }
      $bytes = [IO.File]::ReadAllBytes($filePath)
      $response.ContentType = $contentType
      $response.ContentLength64 = $bytes.Length
      $response.OutputStream.Write($bytes, 0, $bytes.Length)
    } else {
      $response.StatusCode = 404
      $notFound = [Text.Encoding]::UTF8.GetBytes("404 Not Found: $localPath")
      $response.OutputStream.Write($notFound, 0, $notFound.Length)
    }
    $response.OutputStream.Close()
  } catch {
    Write-Host "Request error: $_"
  }
}
