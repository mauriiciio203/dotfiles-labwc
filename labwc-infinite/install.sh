#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
case "${1:-}" in
    '') exec sh "$root/install.sh" --with-infinite;;
    --uninstall) exec sh "$root/install.sh" --without-infinite;;
    *) exit 2;;
esac

