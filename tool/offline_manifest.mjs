// Writes offline_manifest.json into a built website: a content hash for every
// file the offline worker may cache. A new deployment then copies unchanged
// files from the previous cache and downloads only what changed.
//
// Usage: node tool/offline_manifest.mjs build/web
import {createHash} from 'node:crypto';
import {readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join, relative, sep} from 'node:path';

const root = process.argv[2] || 'build/web';
const skip = (path) => path.startsWith('screenshots/') || path.startsWith('.') ||
  path.endsWith('.map') || path.endsWith('.symbols') ||
  path === 'offline_manifest.json' || path === 'flutter_service_worker.js';

function* walk(dir) {
  for (const entry of readdirSync(dir, {withFileTypes: true})) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) yield* walk(full);
    else yield full;
  }
}

const files = {};
for (const full of walk(root)) {
  const path = relative(root, full).split(sep).join('/');
  if (skip(path)) continue;
  files[path] = createHash('sha256').update(readFileSync(full)).digest('hex').slice(0, 16);
}
const sorted = Object.fromEntries(Object.entries(files).sort(([a], [b]) => a.localeCompare(b)));
writeFileSync(join(root, 'offline_manifest.json'), JSON.stringify({files: sorted}) + '\n');
console.log(`offline_manifest.json: ${Object.keys(sorted).length} files`);
