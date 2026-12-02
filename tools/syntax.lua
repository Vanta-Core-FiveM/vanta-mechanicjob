-- Compiles (doesn't run) each Lua file given on the command line, the way FiveM reads them
-- (backtick hashes, compound assignment). Used by tools/run_tests.sh.
local bad = 0
for _, path in ipairs(arg) do
    local f = assert(io.open(path, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    f:close()
    local ok, err = load(src, '@' .. path, 't')
    if not ok then bad = bad + 1 print('SYNTAX ' .. err) end
end
print(('%d Lua files compile, %d failed'):format(#arg - bad, bad))
os.exit(bad == 0 and 0 or 1)
