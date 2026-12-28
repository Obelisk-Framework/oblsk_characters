--- Health table migrations run fresh with timestamp columns and registry entries.
--- Run from the module root: lua5.4 tests/health_migrations_spec.lua
local scriptDir = arg[0]:match('(.*/)') or './'
local frameworkRoot = os.getenv('OBELISK_FRAMEWORK_ROOT') or scriptDir .. '../../..'

dofile(frameworkRoot .. '/tests/support/fivem_stubs.lua')
dofile(frameworkRoot .. '/core/server/ORM/Dialects/Init.lua')
dofile(frameworkRoot .. '/core/server/ORM/Dialects/MySQL.lua')
dofile(frameworkRoot .. '/core/server/ORM/Database.lua')
dofile(frameworkRoot .. '/core/server/ORM/Schema.lua')

local migrationNames = {
    '2026_08_17_010000_create_player_injuries_table',
    '2026_08_17_010001_create_player_illnesses_table',
    '2026_08_17_010002_create_player_states_table',
}
local registryFile = assert(io.open(scriptDir .. '../server/migrations.json', 'r'))
local registry = json.decode(registryFile:read('*a'))
registryFile:close()
local registered = {}
for _, name in ipairs(registry.migrations) do registered[name] = true end
for _, name in ipairs(migrationNames) do
    assert(registered[name], 'Characters migration registry is missing ' .. name)
end

Database.config.driver = 'mysql'
Database.dialect = Dialects.resolve('mysql')
local statements = {}
local assertions = {}
local originalQuery = Database.query
local originalAssert = Schema.assertColumnDefinition
Database.query = function(sql)
    statements[#statements + 1] = sql
    return {}
end
Schema.assertColumnDefinition = function(tableName, columnName, kind, options, nullable)
    assertions[tableName .. '.' .. columnName] = {kind = kind, nullable = nullable}
    return true
end

local ok, err = pcall(function()
    for _, name in ipairs(migrationNames) do
        local migration = dofile(scriptDir .. '../server/migrations/' .. name .. '.lua')
        assert(type(migration) == 'table' and type(migration.up) == 'function', name .. ' has no up()')
        migration.up()
    end
end)

Database.query = originalQuery
Schema.assertColumnDefinition = originalAssert
assert(ok, tostring(err))

local createSql = table.concat(statements, '\n')
for _, expected in ipairs({
    '`player_injuries`', '`created_at` TIMESTAMP NOT NULL', '`treated_at` TIMESTAMP',
    '`player_illnesses`', '`onset_at` TIMESTAMP NOT NULL',
    '`player_states`', '`state_since` TIMESTAMP NOT NULL', '`updated_at` TIMESTAMP NOT NULL',
}) do
    assert(createSql:find(expected, 1, true), 'fresh health migration SQL is missing ' .. expected)
end
assert(assertions['player_injuries.created_at'].kind == 'timestamp' and
    assertions['player_injuries.created_at'].nullable == false, 'injury created_at must be a required timestamp')
assert(assertions['player_injuries.treated_at'].kind == 'timestamp' and
    assertions['player_injuries.treated_at'].nullable == true, 'injury treated_at must be a nullable timestamp')
assert(assertions['player_illnesses.onset_at'].kind == 'timestamp' and
    assertions['player_illnesses.onset_at'].nullable == false, 'illness onset_at must be a required timestamp')
assert(assertions['player_illnesses.treated_at'].kind == 'timestamp' and
    assertions['player_illnesses.treated_at'].nullable == true, 'illness treated_at must be a nullable timestamp')
assert(assertions['player_states.state_since'].kind == 'timestamp' and
    assertions['player_states.state_since'].nullable == false, 'state_since must be a required timestamp')
assert(assertions['player_states.updated_at'].kind == 'timestamp' and
    assertions['player_states.updated_at'].nullable == false, 'updated_at must be a required timestamp')

print('Characters health migration checks passed')
