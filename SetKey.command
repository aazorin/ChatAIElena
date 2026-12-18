#!/bin/zsh
set -eu
cd -- "${0:A:h}"
umask 077
python3 - <<'PY'
import getpass, os, pathlib, re, sys, tempfile, warnings
warnings.simplefilter('error', getpass.GetPassWarning)
try:
    key = getpass.getpass('Тестовый ключ Grok (xAI) или Groq (ввод скрыт): ').strip()
except (getpass.GetPassWarning, EOFError, KeyboardInterrupt):
    sys.exit('Нужен интерактивный терминал. Ключ не сохранён.')
if re.fullmatch(r'xai-[A-Za-z0-9_-]{20,}', key):
    # Keep xAI credentials out of the Groq client and the app bundle.
    target = pathlib.Path('Private/Grok.bin')
    target.parent.mkdir(mode=0o700, exist_ok=True)
    message = 'Ключ Grok сохранён локально. Приложение пока подключено только к Groq.'
elif re.fullmatch(r'gsk_[A-Za-z0-9_-]{20,}', key):
    target = pathlib.Path('App/Access.bin')
    message = 'Ключ Groq сохранён локально. Для включения в приложение повторите сборку.'
else:
    sys.exit('Проверьте формат ключа Grok (xAI) или Groq.')
pad = os.urandom(len(key))
with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as file:
    file.write(pad + bytes(a ^ b for a,b in zip(pad, key.encode('ascii'))))
os.replace(file.name, target)
print(message)
PY
