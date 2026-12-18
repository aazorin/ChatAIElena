#!/bin/zsh
set -euo pipefail
cd -- "${0:A:h}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
command -v xcodegen >/dev/null || { echo 'Установите XcodeGen (brew install xcodegen).'; exit 1; }
xcrun --find xcodebuild >/dev/null || { echo 'Установите и выберите Xcode.'; exit 1; }
[[ -s App/Access.bin ]] || echo 'Нет тестового ключа Groq. Отправка сообщений будет недоступна.'
xcodegen generate || { echo 'Ошибка генерации проекта. Проверьте project.yml и версию XcodeGen.'; exit 1; }
xcodebuild -project ChatAIElena.xcodeproj -scheme ChatAIElena \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$PWD/.build" CODE_SIGNING_ALLOWED=NO -quiet build || {
  echo 'Ошибка сборки. Проверьте диагностику Xcode выше и наличие SDK iOS Simulator.'
  exit 1
}
echo "Готово: $PWD/.build/Build/Products/Debug-iphonesimulator/ChatAIElena.app"
