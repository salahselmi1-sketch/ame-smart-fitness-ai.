#!/usr/bin/env bash
# Runs every check that does not need the Flutter SDK. Output → docs/test_run_log.txt
cd "$(dirname "$0")/.."
{
echo "== $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "== Dart structural check (imports, pubspec packages, brackets, cross-file symbols)"
python3 tools/dart_static_check.py . 2>&1
echo "== Reference implementation tests"
python3 -m pytest reference/tests -v 2>&1 | tail -n 40
echo "== Server tests"
python3 -m pytest server/tests -v -rs 2>&1 | tail -n 12
echo "== Vectors regenerate deterministically"
md5sum test_vectors/*.json > /tmp/v1; python3 reference/gen_vectors.py > /dev/null; md5sum test_vectors/*.json | diff -q - /tmp/v1 && echo "deterministic: yes"
echo "== JSON assets parse"
for f in assets/data/*.json test_vectors/*.json; do python3 -c "import json,sys; json.load(open('$f'))" && echo "ok $f"; done
echo "== Python syntax (server)"
python3 -m py_compile server/app/*.py && echo "ok"
} 2>&1 | tee docs/test_run_log.txt
