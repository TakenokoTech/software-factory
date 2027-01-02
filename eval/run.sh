#!/bin/bash
# modelや指示を変えたときに、同じ問題で測って eval/results.tsv に残す
cd "$(dirname "$0")/.." || exit 1
mkdir -p eval/.runs
case ${1:-} in
  review) [ -n "${2:-}" ] || { echo "modelを指定してください" >&2; exit 2; }; exec python3 -I eval/review.py "$2" ${3:+"$3"} ;;
  rules) exec python3 -I eval/rules.py ;;
  issue) [ -n "${2:-}" ] || { echo "種類を指定してください" >&2; exit 2; }; exec bash eval/issue.sh "$2" "${3:-1}" ;;
  *) echo "使い方: eval/run.sh review <model> [問題] | eval/run.sh rules | eval/run.sh issue <add|edit|code|fix-qty|fix-slug|fix-leap|fix-avg> [回数]" >&2; exit 2 ;;
esac
