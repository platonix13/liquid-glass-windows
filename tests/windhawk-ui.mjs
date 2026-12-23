// Goes through the way without our program, as a person does it in the Windhawk window:
// installs the five mods from its catalogue, then pastes the settings of one of them.
// Usage: node windhawk-ui.mjs <folder with windhawk> <config folder> <screenshots folder>
import { _electron } from 'playwright-core';
import fs from 'node:fs';
import path from 'node:path';

const [dir, config, shots] = process.argv.slice(2);
const data = path.join(process.env.ProgramData, 'Windhawk');
const ui = path.join(dir, 'UI');
const wait = ms => new Promise(r => setTimeout(r, ms));
// The same environment and options as in RunUI() of windhawk.exe.
const windhawk = await _electron.launch({
    executablePath: path.join(ui, 'VSCodium.exe'), timeout: 60000,
    args: [path.join(data, 'EditorWorkspace'), '--locale=en', '--no-sandbox', '--disable-gpu-sandbox'],
    env: { ...process.env, VSCODE_PORTABLE: path.join(data, 'UIData'), WINDHAWK_UI_PATH: ui, WINDHAWK_COMPILER_PATH: path.join(dir, 'Compiler') }
});
let page, app;
for (let i = 0; !app; i++) {
    for (const p of windhawk.windows())
        for (const f of p.frames())
            if (await f.getByText('Explore', { exact: true }).count().catch(() => 0)) { page = p; app = f; }
    if (!app && i > 60) {
        for (const p of windhawk.windows()) { console.log(p.url(), p.frames().map(f => f.url())); await p.screenshot({ path: path.join(shots, `failed-${p.url().length}.png`), timeout: 9000 }).catch(() => {}); }
        throw new Error('the Windhawk page did not open');
    }
    await wait(1000);
}
const shot = name => page.screenshot({ path: path.join(shots, `windhawk-${name}.png`) });
let clicks = 0;
// Playwright's own click() fails inside this old webview, so the page finds and presses things itself.
// Waits for a visible element with exactly this text (or label) and runs "act" on it.
async function on(selector, text, act, value, last = false) {
    for (let i = 0; i < 240; i++) {
        const done = await app.evaluate(([selector, text, act, value, last]) => {
            const all = [...document.querySelectorAll(selector)].filter(e => e.getClientRects().length && !e.disabled && (text === null || e.textContent.trim() === text));
            const e = last ? all.at(-1) : all[0];
            if (!e) return false;
            if (act === 'click') e.click();
            if (act === 'fill') {
                Object.getOwnPropertyDescriptor(Object.getPrototypeOf(e), 'value').set.call(e, value);
                e.dispatchEvent(new Event('input', { bubbles: true }));
            }
            return true;
        }, [selector, text, act, value, last]);
        if (done) { if (act === 'click') clicks++; await wait(700); return; }
        await wait(500);
    }
    await shot('failed');
    throw new Error(`not found: ${selector} "${text}"; buttons: ` + await app.evaluate(() => [...document.querySelectorAll('button')].map(b => b.textContent.trim()).join(' | ')));
}
const click = (text, selector = 'button', last) => on(selector, text, 'click', null, last);
const go = hash => app.evaluate(h => { location.hash = h; }, hash);

const mods = JSON.parse(fs.readFileSync(path.join(config, 'windhawk', 'mods.json'), 'utf8')).mods;
const titles = { 'windows-11-taskbar-styler': 'Windows 11 Taskbar Styler', 'taskbar-dock-animation': 'Taskbar Dock Animation', 'windows-11-start-menu-styler': 'Windows 11 Start Menu Styler',
    'windows-11-notification-center-styler': 'Windows 11 Notification Center Styler', 'windows-11-file-explorer-styler': 'Windows 11 File Explorer Styler' };
for (const { id } of mods) {
    await go('#/');
    await click('Explore', 'button, a');
    await on('input[type=text]', null, 'fill', titles[id]);
    await wait(1500);
    if (id === mods[0].id) await shot('search');
    await click('Details');
    if (!(await app.evaluate(() => location.hash)).endsWith('/' + id)) throw new Error('another mod was opened: ' + await app.evaluate(() => location.hash));
    await click('Install');
    await click('Accept Risk and Install');
    await on('button', 'Remove', 'wait');
    if (id === mods[0].id) await shot('installed');
    console.log(`installed ${id}, ${clicks} clicks so far`);
}

const { id } = mods[0];
await go('#/mods/local/' + id);
await wait(1500);
await click('Advanced', '[role=tab], .ant-tabs-tab, .ant-card-head *', true);
await on('textarea', null, 'fill', fs.readFileSync(path.join(config, 'windhawk', 'settings', id + '.json'), 'utf8'));
await shot('advanced');
await click('Save');
await wait(2000);
console.log(`pasted the settings of ${id}`);
process.exit(0);
