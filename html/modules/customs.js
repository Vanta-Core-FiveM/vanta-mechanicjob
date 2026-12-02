// Customs: the customs menu (categories -> parts -> options, a running total and the shop's quote), the
// mechanic's order view, dyno results and the stance sliders. The client sends every text translated.
// Picks are previewed on the car by the client; the server checks and prices everything again.
(() => {
    const { esc, post, head } = window.Mech;
    window.Mech.css('customs');

    const money = (n) => `$${(Number(n) || 0).toLocaleString('en-US')}`;
    const kmh = (ms) => Math.round((Number(ms) || 0) * 3.6);
    const secs = (s) => (s === undefined || s === null ? '-' : `${Number(s).toFixed(2)}s`);

    let d = {};          // what the client sent with 'open'
    let el = null;
    let path = [];       // [] categories, [cat] groups, [cat, group] options
    let cart = new Map(); // group key -> { label, price, change, group, option }
    let quote = null;    // the server's quote { id, lines, total } (or { error })
    let method = null;
    let stance = {};

    const t = (k, fallback) => (d.text && d.text[k]) ?? fallback ?? k;

    // ── dyno ──
    function dynoPanel(dyno) {
        if (!dyno || !dyno.last) return `<p class="cu-muted">${esc(t('dyno_none', 'No dyno runs yet'))}</p>`;
        const before = dyno.before;
        const row = (label, b, a, better) => `
            <div class="cu-dyno__row"><span>${esc(label)}</span>
                ${before ? `<span class="cu-muted">${esc(b)}</span>` : ''}
                <strong class="${better ? 'is-up' : ''}">${esc(a)}</strong></div>`;
        return `<div class="cu-dyno">
            <div class="cu-dyno__row cu-dyno__head"><span></span>${before ? `<span>${esc(t('dyno_before', 'Before'))}</span>` : ''}<span>${esc(before ? t('dyno_after', 'After') : t('dyno_latest', 'Latest'))}</span></div>
            ${row(t('accel', '0-100 km/h'), before && secs(before.accel), secs(dyno.last.accel), before && dyno.last.accel && (!before.accel || dyno.last.accel < before.accel))}
            ${row(t('top', 'Top speed'), before && `${kmh(before.top)} km/h`, `${kmh(dyno.last.top)} km/h`, before && dyno.last.top > before.top)}
        </div>`;
    }

    // ── the customs menu ──
    const cats = () => (Array.isArray(d.categories) ? d.categories : []);
    const total = () => [...cart.values()].reduce((s, e) => s + (Number(e.price) || 0), 0);

    function listHtml() {
        const [ci, gi] = path;
        const cat = cats()[ci];
        if (!cat) {
            return cats().map((c, i) => `<button type="button" class="mech-item" data-cat="${i}"><strong>${esc(c.label)}</strong><small>${(c.groups || []).length}</small></button>`).join('');
        }
        const groups = cat.groups || [];
        const group = groups[gi];
        if (!group) {
            return groups.map((g, i) => {
                const picked = cart.get(g.key);
                return `<button type="button" class="mech-item" data-group="${i}"><strong>${esc(g.label)}</strong>${picked && picked.group === g ? `<small class="cu-picked">${esc(picked.option)}</small>` : ''}</button>`;
            }).join('');
        }
        if (group.custom) {
            return `<div class="cu-custom">
                <input type="color" value="#8b5cf6" data-custom-color>
                <div class="v-segmented" data-finish>
                    ${['metallic', 'matte', 'chrome'].map((f, i) => `<button type="button" data-value="${f}" aria-pressed="${i === 0}">${f[0].toUpperCase() + f.slice(1)}</button>`).join('')}
                </div>
                <button type="button" class="v-btn v-btn--primary" data-use>${esc(t('use', 'Use'))} · ${money(group.price)}</button>
            </div>`;
        }
        const picked = cart.get(group.key);
        return (group.options || []).map((o, i) => `
            <button type="button" class="mech-item cu-opt ${picked && picked.group === group && picked.index === i ? 'is-picked' : ''}" data-opt="${i}">
                <span class="cu-opt__name">${o.hex ? `<i class="cu-swatch" style="background:#${esc(String(o.hex).replace(/[^0-9a-f]/gi, ''))}"></i>` : ''}${esc(o.label)}</span>
                <small>${o.installed ? esc(t('installed', 'Installed')) + ' · ' : ''}${money(o.price)}</small>
            </button>`).join('');
    }

    function crumbs() {
        const [ci, gi] = path;
        const cat = cats()[ci];
        const group = cat && (cat.groups || [])[gi];
        if (!cat) return '';
        return `<div class="cu-crumbs"><button type="button" class="v-btn cu-back" data-back>‹</button><span>${esc(cat.label)}${group ? ` · ${esc(group.label)}` : ''}</span></div>`;
    }

    function cartHtml() {
        const entries = [...cart.entries()];
        const methods = ['bank', 'invoice'].filter((m) => !d.payment || d.payment[m]);
        if (!method || !methods.includes(method)) method = methods[0];
        const quoted = quote && !quote.error;
        return `<div class="cu-cart">
            <div class="cu-cart__head"><span>${esc(t('cart', 'Your order'))} (${entries.length})</span>${entries.length ? `<button type="button" class="cu-link" data-reset>${esc(t('reset', 'Clear'))}</button>` : ''}</div>
            <div class="cu-lines">
                ${entries.map(([key, e]) => `<div class="cu-line"><span>${esc(e.label)}</span><span>${money(e.price)}</span><button type="button" class="cu-x" data-remove="${esc(key)}">×</button></div>`).join('') || `<p class="cu-muted">${esc(t('empty', 'Pick options on the left'))}</p>`}
            </div>
            <div class="cu-total"><span>${esc(t('total', 'Total'))}</span><strong>${money(quoted ? quote.total : total())}</strong></div>
            ${quoted ? `
                <p class="cu-muted">${esc(t('quote_note', ''))}</p>
                <div class="v-segmented cu-pay">${methods.map((m) => `<button type="button" data-method="${m}" aria-pressed="${m === method}">${esc(t(m === 'bank' ? 'pay_bank' : 'pay_invoice', m))}</button>`).join('')}</div>
                <button type="button" class="v-btn v-btn--primary v-btn--block" data-accept>${esc(t('accept', 'Accept and order'))}</button>`
            : `<button type="button" class="v-btn v-btn--primary v-btn--block" data-quote ${entries.length ? '' : 'disabled'}>${esc(t('quote', 'Get quote'))}</button>`}
        </div>`;
    }

    function renderMenu() {
        el.innerHTML = `
            <div class="v-panel mech-card cu-card">
                ${head(d.title)}
                ${d.plate ? `<p class="cu-plate">${esc(d.plate)}</p>` : ''}
                ${dynoPanel(d.dyno)}
                ${crumbs()}
                <div class="mech-list cu-list">${listHtml()}</div>
                ${cartHtml()}
            </div>`;
    }

    function changed() {
        quote = null;
        post('customs:preview', { changes: [...cart.values()].map((e) => e.change) });
        renderMenu();
    }

    function pick(group, index) {
        const o = (group.options || [])[index];
        if (!o) return;
        const cur = cart.get(group.key);
        if (cur && cur.group === group && cur.index === index) cart.delete(group.key);
        else cart.set(group.key, { label: `${group.label}: ${o.label}`, option: o.label, price: o.price, change: o.change, group, index });
        changed();
    }

    function useCustom(group) {
        const hex = (el.querySelector('[data-custom-color]') || {}).value || '#ffffff';
        const fin = el.querySelector('[data-finish] [aria-pressed="true"]');
        const n = parseInt(hex.slice(1), 16);
        const color = { r: (n >> 16) & 255, g: (n >> 8) & 255, b: n & 255 };
        const finish = fin ? fin.dataset.value : 'metallic';
        cart.set(group.key, {
            label: `${group.label}: ${hex.toUpperCase()}`, option: hex.toUpperCase(), price: group.price, group, index: -1,
            change: { cat: 'paint', data: { mode: 'custom', section: group.custom, color, finish } },
        });
        changed();
    }

    function menuClick(e) {
        const [ci, gi] = path;
        const cat = cats()[ci];
        const group = cat && (cat.groups || [])[gi];
        let b;
        if ((b = e.target.closest('[data-cat]'))) { path = [Number(b.dataset.cat)]; return renderMenu(); }
        if ((b = e.target.closest('[data-group]'))) { path = [ci, Number(b.dataset.group)]; return renderMenu(); }
        if (e.target.closest('[data-back]')) { path = path.slice(0, -1); return renderMenu(); }
        if ((b = e.target.closest('[data-opt]')) && group) return pick(group, Number(b.dataset.opt));
        if ((b = e.target.closest('[data-finish] button'))) {
            b.parentElement.querySelectorAll('button').forEach((x) => x.setAttribute('aria-pressed', String(x === b)));
            return;
        }
        if (e.target.closest('[data-use]') && group) return useCustom(group);
        if ((b = e.target.closest('[data-remove]'))) { cart.delete(b.dataset.remove); return changed(); }
        if (e.target.closest('[data-reset]')) { cart.clear(); return changed(); }
        if ((b = e.target.closest('[data-method]'))) { method = b.dataset.method; return renderMenu(); }
        if ((b = e.target.closest('[data-quote]')) && !b.disabled) {
            b.disabled = true;
            return post('customs:quote', { changes: [...cart.values()].map((x) => x.change) });
        }
        if ((b = e.target.closest('[data-accept]')) && quote && !quote.error) {
            b.disabled = true;
            return post('customs:accept', { id: quote.id, total: quote.total, method });
        }
    }

    // ── the mechanic's order view ──
    function renderOrder() {
        const lines = Array.isArray(d.lines) ? d.lines : [];
        el.innerHTML = `
            <div class="v-panel mech-card cu-card">
                ${head(d.title)}
                <div class="cu-lines">${lines.map((l) => `<div class="cu-line"><span>${esc(l.label)}</span><span>${money(l.price)}</span></div>`).join('')}</div>
                <div class="cu-total"><span>${esc(t('total', 'Total'))}</span><strong>${money(d.total)}</strong></div>
                <p class="cu-muted">${esc(t(d.method === 'bank' ? 'pay_bank' : 'pay_invoice', d.method))}</p>
                <div class="cu-foot">
                    <button type="button" class="v-btn" data-close>${esc(t('cancel', 'Cancel'))}</button>
                    <button type="button" class="v-btn v-btn--primary" data-install>${esc(t('install', 'Install'))}</button>
                </div>
            </div>`;
    }

    // ── dyno results ──
    function renderDyno() {
        el.innerHTML = `<div class="v-panel mech-card cu-card cu-card--small">${head(d.title)}${dynoPanel(d.dyno)}</div>`;
    }

    // ── stance ──
    const fields = () => (Array.isArray(d.fields) ? d.fields : []);
    const shown = (f, v) => (f.unit === '°' ? `${Number(v).toFixed(1)}°` : `${Math.round(Number(v) * 100)} cm`);

    function renderStance() {
        el.innerHTML = `
            <div class="v-panel mech-card cu-card">
                ${head(d.title)}
                ${d.plate ? `<p class="cu-plate">${esc(d.plate)}</p>` : ''}
                <div class="cu-sliders">
                    ${fields().map((f) => `
                        <label class="cu-slider"><span>${esc(f.label)}</span><output data-out="${esc(f.name)}">${esc(shown(f, stance[f.name]))}</output>
                            <input type="range" data-field="${esc(f.name)}" min="${Number(f.min)}" max="${Number(f.max)}" step="${f.unit === '°' ? 0.1 : 0.005}" value="${Number(stance[f.name]) || 0}">
                        </label>`).join('')}
                </div>
                <div class="cu-foot">
                    <button type="button" class="v-btn" data-zero>${esc(t('reset', 'Reset'))}</button>
                    <button type="button" class="v-btn v-btn--primary" data-apply>${esc(t('apply', 'Apply'))}</button>
                </div>
            </div>`;
    }

    let previewTimer = null;
    function stancePreview() {
        clearTimeout(previewTimer);
        previewTimer = setTimeout(() => post('customs:stancePreview', stance), 40);
    }

    // ── registration ──
    const RENDER = { menu: renderMenu, order: renderOrder, dyno: renderDyno, stance: renderStance };

    window.Mech.register('customs', {
        open(data, root) {
            d = data || {};
            el = root;
            path = [];
            cart = new Map();
            quote = null;
            stance = {};
            fields().forEach((f) => { stance[f.name] = Number(f.value) || 0; });
            (RENDER[d.view] || renderDyno)();
            root.dataset.view = d.view || 'dyno';
            root.onclick = (e) => {
                if (e.target.closest('[data-close]')) return window.Mech.close('customs');
                if (d.view === 'menu') return menuClick(e);
                if (d.view === 'order' && e.target.closest('[data-install]')) return post('customs:install', { id: d.id });
                if (d.view === 'stance') {
                    if (e.target.closest('[data-apply]')) return post('customs:stanceApply', stance);
                    if (e.target.closest('[data-zero]')) {
                        fields().forEach((f) => { stance[f.name] = 0; });
                        renderStance();
                        stancePreview();
                    }
                }
            };
            root.oninput = (e) => {
                const input = e.target.closest('[data-field]');
                if (!input || d.view !== 'stance') return;
                const f = fields().find((x) => x.name === input.dataset.field);
                stance[input.dataset.field] = Number(input.value);
                const out = root.querySelector(`[data-out="${input.dataset.field}"]`);
                if (out && f) out.textContent = shown(f, input.value);
                stancePreview();
            };
        },
        close(root) { root.innerHTML = ''; root.onclick = null; root.oninput = null; },
        onMessage({ kind, data }) {
            if (kind === 'quote' && d.view === 'menu') {
                quote = data && data.id ? data : { error: true };
                renderMenu();
            }
        },
        preview: () => ({
            view: new URLSearchParams(location.search).get('view') || 'menu',
            title: 'Customs', plate: 'OWNED1', total: 3250, method: 'bank', id: 1,
            lines: [{ label: 'Spoiler', price: 1200 }, { label: 'Paint', price: 1000 }, { label: 'Window Tint', price: 400 }],
            payment: { bank: true, invoice: true },
            dyno: { last: { top: 61.4, accel: 4.12 }, before: { top: 58.2, accel: 4.85 } },
            fields: [
                { name: 'height', label: 'Ride height', min: -0.05, max: 0.15, value: 0.04, unit: 'm' },
                { name: 'camberFront', label: 'Camber front', min: -12, max: 3, value: -4, unit: '°' },
                { name: 'camberRear', label: 'Camber rear', min: -12, max: 3, value: -6, unit: '°' },
                { name: 'offsetFront', label: 'Track width front', min: -0.05, max: 0.15, value: 0.03, unit: 'm' },
                { name: 'offsetRear', label: 'Track width rear', min: -0.05, max: 0.15, value: 0.05, unit: 'm' },
            ],
            categories: [
                { id: 'exterior', label: 'Exterior', groups: [
                    { key: 'mod:0', label: 'Spoiler', options: [
                        { label: 'Stock', price: 1200, installed: true, change: { cat: 'exterior', data: { modType: 0, index: -1 } } },
                        { label: 'Carbon <Wing>', price: 1200, change: { cat: 'exterior', data: { modType: 0, index: 0 } } },
                    ] },
                ] },
                { id: 'paint', label: 'Paint', groups: [
                    { key: 'paint:primary', label: 'Primary · Custom color', custom: 'primary', price: 1000 },
                    { key: 'paint:primary', label: 'Primary · Metallic', options: [
                        { label: 'Metallic Black', hex: '0d1116', price: 1000, change: { cat: 'paint', data: { mode: 'preset', category: 'Metallic', primary: 1 } } },
                    ] },
                ] },
            ],
            text: { cart: 'Your order', empty: 'Pick options on the left', total: 'Total', quote: 'Get quote', accept: 'Accept and order', pay_bank: 'Pay from bank on install', pay_invoice: 'Invoice', reset: 'Clear', use: 'Use', installed: 'Installed', install: 'Install', cancel: 'Cancel', apply: 'Apply' },
        }),
    });
})();
