// Runs the pure Luau specs on the REAL Luau VM (luau-web, a WASM build of Luau). It is not Lune and does not
// type-check (--!strict is only a comment to the VM). Only modules that need no Roblox `game` can run.
// SuperWeapons, VehicleSpawn, ZoneGates and Safehouses and Hud get a stub Color3 because real Luau runners may have a read-only _G (WeaponTiers must not see one).
// Usage: node luau_run.mjs <dir containing node_modules/luau-web> <repo> Spec1 Spec2 ...
// Each spec and its transitive requires are bundled into one chunk, with a Luau-side require/cache.
import fs from 'node:fs'; import path from 'node:path'; import { pathToFileURL } from 'node:url';
let [lw, repo, ...specs] = process.argv.slice(2);
// No args: luau-web in /tmp/lw (or $LUAU_WEB), repo = cwd, every spec under tests/.
if (!lw) { lw = process.env.LUAU_WEB || '/tmp/lw'; repo = process.cwd(); }
if (specs.length === 0) specs = fs.readdirSync(path.join(repo, 'tests')).filter((f) => f.endsWith('.spec.luau')).map((f) => f.replace('.spec.luau', '')).sort();
const { LuauState } = await import(pathToFileURL(path.join(lw, 'node_modules/luau-web/src/index.js')).href);
function norm(base, rel) { // repo-relative path without extension; keeps a trailing slash
  const p = path.posix.normalize(path.posix.join(path.posix.dirname(base), rel));
  return rel.endsWith('/') && !p.endsWith('/') ? p + '/' : p;
}
function listLuau(dir) {
  return fs.readdirSync(path.join(repo, dir), { withFileTypes: true }).flatMap((e) =>
    e.isDirectory() ? listLuau(path.posix.join(dir, e.name)) : e.name.endsWith('.luau') ? [path.posix.join(dir, e.name)] : []);
}
// Every file under src/ is defined (as an uncalled function, so it is still compiled by real Luau, which
// catches syntax errors even in the Roblox-only services) and only required ones are executed.
function rewrite(src, file) {
  src = src.replace(/require\("([^"]+)"/g, (_, r) => `__req("${norm(file, r)}"`);
  return src.replace(/require\(script((?:\.Parent)+)((?:\.\w+)+)\)/g, (_, parents, rest) =>
    `__req("${norm(file, '../'.repeat(parents.split('.Parent').length - 2) + rest.slice(1).replace(/\./g, '/'))}")`);
}
function bundle(entry) {
  let out = 'local __defs, __cache = {}, {}\nlocal function __req(f) local c = __cache[f] if c == nil then local d = __defs[f] or __defs[f .. "/init"] c = d() __cache[f] = c end return c end\n';
  for (const f of [...listLuau('src'), entry]) {
    out += `__defs["${f.replace(/\.luau$/, '')}"] = function()\n${rewrite(fs.readFileSync(path.join(repo, f), 'utf8'), f)}\nend\n`;
  }
  return out + `return __req("${entry.replace(/\.luau$/, '')}")\n`;
}
if (process.env.DUMP) { fs.writeFileSync(process.env.DUMP, bundle('tests/' + specs[0] + '.spec.luau')); process.exit(0); }
let rc = 0;
const srcFiles = listLuau('src');
console.log(`Compiling ${srcFiles.length} src files as part of every spec bundle (a syntax error in any fails the spec)`);
for (const spec of specs) {
  console.log('=== ' + spec + ' (real Luau) ===');
  const state = await LuauState.createAsync({ print: (...a) => console.log(a.join('\t')), ...(['MapArt','MapDetail','BuildingLayout','LootSpots','LootSupply','Performance','Interiors'].includes(spec) ? { Enum: { Material: new Proxy({}, { get: (_, k) => String(k) }) } } : {}), ...((spec === 'SuperWeapons' || spec === 'VehicleSpawn' || spec === 'ZoneGates' || spec === 'Safehouses' || spec === 'Hud' || spec === 'Coop' || spec === 'VerticalSlice' || spec === 'MapDetail' || spec === 'MapArt' || spec === 'Balance' || spec === 'LootTables' || spec === 'SaveData' || spec === 'Tutorial' || spec === 'Warden' || ['BuildingLayout','Interiors','LootSpots','LootSupply','MapDistances','MapLayout','MonsterSpawner','MonsterRoster','MonsterRosterWiring','DeadZoneElites','DeadZoneRoster','Performance','WastesRoster','Scrap','Purchases','Purchase','Cosmetics','NavRules','NavSnapshot','NavView','StartKitHints'].includes(spec)) ? { Color3: { fromRGB: () => ({}) } } : {}) });
  try { await state.loadstring(bundle(`tests/${spec}.spec.luau`), '=' + spec, true)(); }
  catch (e) { console.log('ERROR ' + e.message); rc = 1; }
}
console.log(rc === 0 ? `All ${srcFiles.length} src files compiled on the real Luau VM` : 'FAILED: see ERROR above');
process.exit(rc);
