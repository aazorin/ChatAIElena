#!/bin/zsh
set -eu
cd -- "${0:A:h}"
umask 077
python3 - <<'PY'
import getpass, os, pathlib, re, sys, tempfile, warnings
warnings.simplefilter('error', getpass.GetPassWarning)
try:
    key = getpass.getpass('Отдельный тестовый ключ Groq (ввод скрыт): ').strip()
except (getpass.GetPassWarning, EOFError, KeyboardInterrupt):
    sys.exit('Нужен интерактивный терминал. Ключ не сохранён.')
if not re.fullmatch(r'gsk_[A-Za-z0-9_-]{20,}', key):
    sys.exit('Проверьте формат ключа Groq.')
pad = os.urandom(len(key))
with tempfile.NamedTemporaryFile(dir='App', delete=False) as file:
    file.write(pad + bytes(a ^ b for a,b in zip(pad, key.encode('ascii'))))
os.replace(file.name, 'App/Access.bin')
print('Ключ сохранён локально. Для включения в приложение повторите сборку.')
PY
