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
const click = async l => { await l.click({ timeout: 60000 }); clicks++; };
const go = hash => app.evaluate(h => { location.hash = h; }, hash);

const mods = JSON.parse(fs.readFileSync(path.join(config, 'windhawk', 'mods.json'), 'utf8')).mods;
const titles = { 'windows-11-taskbar-styler': 'Windows 11 Taskbar Styler', 'taskbar-dock-animation': 'Taskbar Dock Animation', 'windows-11-start-menu-styler': 'Windows 11 Start Menu Styler',
    'windows-11-notification-center-styler': 'Windows 11 Notification Center Styler', 'windows-11-file-explorer-styler': 'Windows 11 File Explorer Styler' };
for (const { id } of mods) {
    await go('#/');
    await click(app.getByText('Explore', { exact: true }).first());
    const search = app.locator('input[type=text]:visible').first();
    await search.fill(titles[id], { timeout: 60000 });
    await wait(1500);
    if (id === mods[0].id) await shot('search');
    await click(app.getByRole('button', { name: 'Details' }).first());
    await app.getByText(id, { exact: true }).first().waitFor({ timeout: 30000 });   // the right mod is open
    await click(app.getByRole('button', { name: 'Install', exact: true }).first());
    await click(app.getByRole('button', { name: 'Accept Risk and Install' }));
    await app.getByRole('button', { name: /^(Disable|Remove)$/ }).first().waitFor({ timeout: 120000 });
    if (id === mods[0].id) await shot('installed');
    console.log(`installed ${id}, ${clicks} clicks so far`);
}

const { id } = mods[0];
await go('#/mods/local/' + id);
await wait(1500);
await click(app.getByText('Advanced', { exact: true }).last());
const box = app.locator('textarea:visible').first();
await box.fill(fs.readFileSync(path.join(config, 'windhawk', 'settings', id + '.json'), 'utf8'), { timeout: 30000 });
await shot('advanced');
await click(app.getByRole('button', { name: 'Save', exact: true }).first());
await wait(2000);
console.log(`pasted the settings of ${id}`);
process.exit(0);
