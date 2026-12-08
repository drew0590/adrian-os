#!/usr/bin/env bash
# Publish out/repo to the gh-pages branch (https://drew0590.github.io/adrian-os).
#   bash tools/publish-repo.sh
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$ROOT/out/repo"
[ -f "$REPO/dists/resolute/InRelease" ] || { echo "Run tools/build-repo.sh first."; exit 1; }
if find "$REPO" \( -path '*gnupg*' -o -name '*.kbx' -o -name '*.key' -o -name 'private-keys*' \) | grep -q .; then
  echo "Refusing to publish: something that looks like private key material is in out/repo"; exit 1
fi
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
cp -r "$REPO/." "$W/"
touch "$W/.nojekyll"
VERSION="$(cat "$ROOT/VERSION")"
cat > "$W/index.html" <<HTML
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>AdrianOS updates</title>
<style>body{background:#12172e;color:#dfe2f2;font:16px/1.5 system-ui,sans-serif;max-width:760px;margin:48px auto;padding:0 20px}
h1{color:#f06aa8}code,pre{background:#1b2240;border-radius:6px}pre{padding:14px;overflow-x:auto}a{color:#ff9d7a}</style></head>
<body><h1>AdrianOS</h1>
<p>This is the AdrianOS package repository (version $VERSION, built on Xubuntu 26.04). To add it to an Xubuntu 26.04 computer:</p>
<pre><code>curl -fsSL https://drew0590.github.io/adrian-os/adrianos-archive-keyring.gpg | sudo tee /usr/share/keyrings/adrianos-archive-keyring.gpg &gt;/dev/null
curl -fsSL https://drew0590.github.io/adrian-os/adrianos.sources | sudo tee /etc/apt/sources.list.d/adrianos.sources &gt;/dev/null
sudo apt update &amp;&amp; sudo apt install adrianos</code></pre>
<p>Source code: <a href="https://github.com/drew0590/adrian-os">github.com/drew0590/adrian-os</a></p>
</body></html>
HTML
cd "$W"
git init -q -b gh-pages
git config user.name "$(git -C "$ROOT" config user.name)"
git config user.email "$(git -C "$ROOT" config user.email)"
git add -A
git commit -q -m "AdrianOS package repository $VERSION"
git -c credential.https://github.com.helper='!gh auth git-credential' push -f https://github.com/drew0590/adrian-os.git gh-pages
echo "Published. Live at https://drew0590.github.io/adrian-os within a minute or two."
