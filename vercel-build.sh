#!/usr/bin/env bash
set -euo pipefail

# Install Flutter stable (shallow clone) in Vercel build environment if not cached
if [ ! -d "$HOME/flutter" ]; then
  echo "Installing Flutter SDK (stable)..."
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 "$HOME/flutter"
fi

export PATH="$HOME/flutter/bin:$PATH"

flutter --version
flutter config --enable-web --no-analytics
flutter pub get

# Build Flutter Web release bundle injecting secret env vars from Vercel Dashboard
flutter build web --release --no-wasm-dry-run \
  --dart-define=GROQ_API_KEY="${GROQ_API_KEY:-}" \
  --dart-define=GOOGLE_SHEETS_WEBAPP_URL="${GOOGLE_SHEETS_WEBAPP_URL:-}" \
  --dart-define=GEMINI_API_KEY="${GEMINI_API_KEY:-}"
