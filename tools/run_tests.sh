#!/usr/bin/env sh
# Runs every test: tools/test_*.lua (each feature module adds its own), a compile of every Lua file and
# `node --check` of every page script. Usage (from the repo root): sh tools/run_tests.sh
# (The tests themselves run with plain Lua, so tools/ is not in the compile list.)
# LUA=/path/to/lua sh tools/run_tests.sh to pick the interpreter (default: lua).
LUA=${LUA:-lua}
status=0
for t in tools/test_*.lua; do
    printf '%s: ' "$t"
    "$LUA" "$t" || status=1
done
"$LUA" tools/syntax.lua fxmanifest.lua config/*.lua config/modules/*.lua locales/*.lua lib/*.lua client/*.lua client/modules/*.lua \
    server/*.lua server/modules/*.lua items/items.lua || status=1
for js in html/*.js html/modules/*.js; do
    node --check "$js" || { echo "node --check failed: $js"; status=1; }
done
echo "JS files checked: $(ls html/*.js html/modules/*.js | wc -l)"
exit $status
