// node assets/play/render.mjs  (uses the Playwright in scripts/)
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { join } from 'node:path';
const here = fileURLToPath(new URL('.', import.meta.url));
const { chromium } = createRequire(join(here, '../../scripts/package.json'))('playwright');
const b = await chromium.launch({ channel: 'chrome' });
const p = await b.newPage({ viewport: { width: 1080, height: 1920 } });
await p.goto(pathToFileURL(join(here, 'shots.html')).href);
await p.waitForSelector('body[data-ready]');
for (const s of await p.$$('.s')) await s.screenshot({ path: join(here, `phone-${(await s.getAttribute('id')).slice(1)}.png`) });
await (await p.$('#g')).screenshot({ path: join(here, 'feature.png') });
await b.close();
