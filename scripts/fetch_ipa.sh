#!/usr/bin/env bash
# Manual IPA job only. The URL can come from the owner input or a masked secret.
set -euo pipefail
out=${1:?Missing IPA destination}
url=${IPA_URL:-}
sha=${IPA_SHA256:-}
if [[ -z "$url" ]]; then
    echo "Provide ipa_url or set the SPOTIFY_IPA_URL Actions secret." >&2
    exit 1
fi
if [[ "$url" != https://?* || "$url" =~ [[:space:][:cntrl:]] ]]; then
    echo "Expected a direct HTTPS link, without spaces or line breaks." >&2
    exit 1
fi
if [[ -n "$sha" && ! "$sha" =~ ^[0-9a-fA-F]{64}$ ]]; then
    echo "Expected 64 hexadecimal characters for ipa_sha256." >&2
    exit 1
fi
# Do not include a URL, query string or a redirected destination in logs.
if ! curl --disable --fail --silent --location --globoff \
    --proto '=https' --proto-redir '=https' --max-redirs 5 \
    --retry 2 --connect-timeout 20 --max-time 240 --max-filesize 1073741824 \
    --output "$out" --url "$url"; then
    echo "IPA download failed. Check the direct HTTPS link and its expiration." >&2
    exit 1
fi
if [[ -n "$sha" ]]; then
    actual=$(shasum -a 256 "$out" | cut -d ' ' -f 1)
    [[ "$actual" == "$(printf '%s' "$sha" | tr 'A-F' 'a-f')" ]] || {
        echo "Input IPA SHA-256 mismatch." >&2
        exit 1
    }
fi
python3 "$(dirname "$0")/verify_ipa.py" "$out" clean --expected-version "${SPOTIFY_VERSION:-9.2.10}"
