#!/usr/bin/env bash
# Install the Clawd pet plugin globally for opencode.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"
target="$config_dir/plugins/clawd"
config="$config_dir/opencode.json"

mkdir -p "$target"
cp "$here/pet/pet.js" "$target/pet.js"
cat > "$target/index.js" <<'EOF'
export { default } from "./pet.js"
EOF

if [ ! -f "$config" ]; then
  cat > "$config" <<'EOF'
{
  "$schema": "https://opencode.ai/config.json",
  "plugins": ["./plugins/clawd"]
}
EOF
  echo "Created $config"
elif grep -q 'plugins/clawd' "$config"; then
  echo "Plugin already registered in $config"
else
  echo "Add \"./plugins/clawd\" to the plugins array in $config"
fi

echo "Installed Clawd plugin into $target"
