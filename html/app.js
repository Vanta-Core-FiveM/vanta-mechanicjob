// vanta-mechanicjob page: list menus, forms, the tuner chip, and the loader for feature module pages
// (html/modules/<name>.js, which register themselves with window.Mech.register; see API.md).
(() => {
    const $ = (s) => document.querySelector(s);
    const esc = (t) => String(t ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const IN_GAME = typeof window.GetParentResourceName === 'function';
    const post = (event, data) =>
        IN_GAME
            ? fetch(`https://${GetParentResourceName()}/${event}`, { method: 'POST', body: JSON.stringify(data || {}) }).catch(() => {})
            : console.log('[preview]', event, data);

    const head = (title) => `<header class="mech-head"><h3>${esc(title)}</h3><button type="button" class="mech-x" data-close title="Close">×</button></header>`;

    // ── list menu ──
    function menu(d) {
        const el = $('#menu');
        el.classList.toggle('is-hidden', !d.show);
        if (!d.show) return;
        const items = Array.isArray(d.items) ? d.items : [];
        el.innerHTML = `
            <div class="v-panel mech-card">
                ${head(d.title)}
                <div class="mech-list">
                    ${items.map((item, i) => `
                        <button type="button" class="mech-item" data-index="${i + 1}" ${item.disabled ? 'disabled' : ''}>
                            <strong>${esc(item.label)}</strong>${item.sub ? `<small>${esc(item.sub)}</small>` : ''}
                        </button>`).join('') || '<p class="mech-empty">Nothing here</p>'}
                </div>
            </div>`;
    }

    $('#menu').addEventListener('click', (e) => {
        if (e.target.closest('[data-close]')) return post('menuClose');
        const item = e.target.closest('[data-index]');
        if (item && !item.disabled) post('menuSelect', { index: Number(item.dataset.index) });
    });

    // ── form ──
    const hexOk = (v) => /^#?[0-9a-f]{6}$/i.test(v);
    function field(f) {
        const name = esc(f.name);
        const options = Array.isArray(f.options) ? f.options : [];
        if (f.type === 'select') {
            return `<div class="v-field"><label>${esc(f.label)}</label><select class="v-input" name="${name}">
                ${options.map((o) => `<option value="${esc(o.value)}" ${String(o.value) === String(f.value) ? 'selected' : ''}>${esc(o.text)}</option>`).join('')}
            </select></div>`;
        }
        if (f.type === 'radio') {
            return `<div class="v-field"><label>${esc(f.label)}</label><div class="v-segmented" data-radio="${name}">
                ${options.map((o) => `<button type="button" data-value="${esc(o.value)}" aria-pressed="${String(o.value) === String(f.value)}">${esc(o.text)}</button>`).join('')}
            </div></div>`;
        }
        if (f.type === 'color') {
            const v = hexOk(f.value || '') ? (f.value.startsWith('#') ? f.value : '#' + f.value) : '#ffffff';
            return `<div class="v-field"><label>${esc(f.label)}</label><div class="mech-color">
                <input type="color" data-pick="${name}" value="${esc(v)}"><input class="v-input" name="${name}" value="${esc(v)}" maxlength="7" spellcheck="false">
            </div></div>`;
        }
        return `<div class="v-field"><label>${esc(f.label)}</label><input class="v-input" name="${name}" value="${esc(f.value ?? '')}" maxlength="60"></div>`;
    }

    function form(d) {
        const el = $('#form');
        el.classList.toggle('is-hidden', !d.show);
        if (!d.show) return;
        const fields = Array.isArray(d.fields) ? d.fields : [];
        el.innerHTML = `
            <div class="v-panel mech-card">
                ${head(d.title)}
                <form class="mech-form" autocomplete="off">
                    ${fields.map(field).join('')}
                    <button type="submit" class="v-btn v-btn--primary v-btn--block mech-actions">${esc(d.submit || 'Submit')}</button>
                </form>
            </div>`;
    }

    $('#form').addEventListener('click', (e) => {
        if (e.target.closest('[data-close]')) return post('menuClose');
        const opt = e.target.closest('[data-radio] button');
        if (opt) opt.parentElement.querySelectorAll('button').forEach((b) => b.setAttribute('aria-pressed', String(b === opt)));
    });
    $('#form').addEventListener('input', (e) => {
        const pick = e.target.closest('[data-pick]');
        if (pick) $(`#form input[name="${pick.dataset.pick}"]`).value = pick.value;
        else if (e.target.name && hexOk(e.target.value)) {
            const sw = $(`#form [data-pick="${e.target.name}"]`);
            if (sw) sw.value = e.target.value.startsWith('#') ? e.target.value : '#' + e.target.value;
        }
    });
    $('#form').addEventListener('submit', (e) => {
        e.preventDefault();
        const values = {};
        $('#form').querySelectorAll('select[name], input.v-input[name]').forEach((i) => { values[i.name] = i.value; });
        $('#form').querySelectorAll('[data-radio]').forEach((g) => {
            const on = g.querySelector('[aria-pressed="true"]');
            values[g.dataset.radio] = on ? on.dataset.value : '';
        });
        post('formSubmit', { values });
    });

    // ── tuner chip ──
    // https://forums.gta5-mods.com/topic/3842/tutorial-handling-meta
    const TUNER = {
        power: [
            ['fMass', 'Mass', 'The weight of the vehicle in kg', 0, 10000],
            ['fInitialDragCoeff', 'Initial Drag Coefficient', 'Increase to simulate aerodynamic drag', 0, 100],
            ['fDownforceModifier', 'Downforce Modifier', 'Amount of downforce applied to the vehicle', 0, 100],
            ['nInitialDriveGears', 'Drive Gears', 'Amount of vehicle gears', 1, 10],
            ['fInitialDriveForce', 'Drive Force', 'Transmission force output', 0, 100],
            ['fDriveInertia', 'Drive Inertia', 'How fast the vehicle redlines', 0, 2],
            ['fDriveBiasFront', 'Drive Bias Front', 'RWD: 0.0 | AWD: 0.5 | FWD: 1.0', 0, 1],
            ['fInitialDriveMaxFlatVel', 'Max Drive Velocity', 'Speed at redline in top gear', 0, 1000],
            ['fClutchChangeRateScaleUpShift', 'Clutch Speed Upshift', 'Higher value = faster shifts', 0, 100],
            ['fClutchChangeRateScaleDownShift', 'Clutch Speed Downshift', 'Higher value = faster shifts', 0, 100],
        ],
        braking: [
            ['fSteeringLock', 'Steering Lock', 'Maximum steering angle of the wheels', 0, 1],
            ['fBrakeForce', 'Brake Force', 'Overall braking power', 0, 100],
            ['fBrakeBiasFront', 'Brake Bias Front', 'Rear: 0.0 | Equal: 0.5 | Front: 1.0', 0, 1],
            ['fHandBrakeForce', 'Hand Brake Force', 'Strength of the handbrake', 0, 100],
        ],
        traction: [
            ['fTractionCurveMax', 'Max Traction Curve', 'Cornering grip of the vehicle', 0, 100],
            ['fTractionCurveMin', 'Min Traction Curve', 'Accelerating/braking grip of the vehicle', 0, 100],
            ['fTractionCurveLateral', 'Lateral Traction Curve', 'Shape of the lateral traction curve', 0, 100],
            ['fTractionSpringDeltaMax', 'Max Traction Spring Delta', 'Distance above the ground the car will lose traction', 0, 100],
            ['fLowSpeedTractionLossMult', 'Low Speed Traction Loss', 'Lower: less burnout | Higher: more burnout', 0, 100],
            ['fTractionBiasFront', 'Traction Bias Front', 'Rear: 0.1 | Equal: 0.5 | Front: 0.99', 0, 1],
            ['fCamberStiffnesss', 'Camber Stiffness', 'Drifting grip', 0, 100],
            ['fTractionLossMult', 'Traction Loss Multiplier', 'Grip on asphalt and mud', 0, 100],
        ],
        suspension: [
            ['fSuspensionForce', 'Suspension Force', 'Suspension strength', 0, 100],
            ['fSuspensionCompDamp', 'Compression Damping', 'Bigger values = stiffer', 0, 100],
            ['fSuspensionReboundDamp', 'Rebound Damping', 'Bigger values = stiffer', 0, 100],
            ['fSuspensionUpperLimit', 'Suspension Upper Limit', 'How far the wheels can move up', 0, 100],
            ['fSuspensionLowerLimit', 'Suspension Lower Limit', 'How far the wheels can move down', 0, 100],
            ['fSuspensionRaise', 'Suspension Raise', 'Body height off the wheels', 0, 100],
            ['fSuspensionBiasFront', 'Suspension Bias Front', 'Front/back suspension strength', 0, 1],
            ['fAntiRollBarForce', 'Anti Roll Bar Force', 'Larger numbers = less body roll', 0, 100],
            ['fAntiRollBarBiasFront', 'Anti Roll Bar Bias Front', 'Front: 0 | Rear: 1', 0, 1],
            ['fRollCentreHeightFront', 'Roll Centre Height Front', 'Larger numbers = fewer rollovers', -0.15, 0.15],
            ['fRollCentreHeightRear', 'Roll Centre Height Rear', 'Larger numbers = fewer rollovers', -0.15, 0.15],
        ],
        miscellaneous: [
            ['fPercentSubmerged', 'Percent Submerged', 'Percent submerged before considered drowned', 0, 100],
            ['fCollisionDamageMult', 'Collision Damage Multiplier', 'Multiply collision damage', 0, 10],
            ['fDeformationDamageMult', 'Deformation Damage Multiplier', 'Multiply body damage', 0, 10],
            ['fWeaponDamageMult', 'Weapon Damage Multiplier', 'Multiply weapon damage', 0, 10],
            ['fEngineDamageMult', 'Engine Damage Multiplier', 'Multiply engine damage', 0, 10],
            ['fPetrolTankVolume', 'Petrol Tank Volume', 'Petrol that leaks after damaging the tank', 0, 100],
            ['fOilVolume', 'Oil Volume', 'Amount of oil', 0, 100],
            ['nMonetaryValue', 'Monetary Value', 'How NPCs react to the vehicle', 0, 1000000],
        ],
    };
    let stats = {};
    let tab = 'power';

    function tuner(d) {
        const el = $('#tuner');
        el.classList.toggle('is-hidden', !d.show);
        if (!d.show) return;
        stats = d.stats || {};
        el.innerHTML = `
            <div class="v-panel mech-tuner__card">
                ${head('Tuner chip')}
                <nav class="mech-tabs">${Object.keys(TUNER).map((k) => `<button type="button" data-tab="${k}" aria-pressed="${k === tab}">${k[0].toUpperCase() + k.slice(1)}</button>`).join('')}</nav>
                <div class="mech-fields">
                    ${TUNER[tab].map(([id, label, desc, min, max]) => `
                        <div class="v-field" data-desc="${esc(desc)}"><label for="t_${id}">${esc(label)}</label>
                            <input class="v-input" id="t_${id}" data-id="${id}" type="number" step="any" min="${min}" max="${max}" value="${esc(stats[id] !== undefined ? Number(stats[id]).toFixed(id[0] === 'n' ? 0 : 3) : '')}">
                        </div>`).join('')}
                </div>
                <p class="mech-desc" id="tunerDesc"></p>
                <div class="mech-tuner__foot">
                    <button type="button" class="v-btn" data-reset>Reset</button>
                    <button type="button" class="v-btn v-btn--primary" data-save>Save</button>
                </div>
            </div>`;
    }

    $('#tuner').addEventListener('click', (e) => {
        if (e.target.closest('[data-close]')) return post('closeTuner');
        const t = e.target.closest('[data-tab]');
        if (t) { tab = t.dataset.tab; return tuner({ show: true, stats }); }
        if (e.target.closest('[data-reset]')) return post('resetTune');
        if (e.target.closest('[data-save]')) {
            const data = {};
            let ok = true;
            $('#tuner').querySelectorAll('input[data-id]').forEach((i) => {
                const v = parseFloat(i.value);
                const bad = Number.isNaN(v) || v < parseFloat(i.min) || v > parseFloat(i.max);
                i.classList.toggle('is-bad', bad);
                if (bad) ok = false; else { data[i.dataset.id] = v; stats[i.dataset.id] = v; }
            });
            if (ok) post('saveTune', data);
        }
    });
    $('#tuner').addEventListener('mouseover', (e) => {
        const f = e.target.closest('[data-desc]');
        $('#tunerDesc') && ($('#tunerDesc').textContent = f ? f.dataset.desc : '');
    });

    // ── feature modules ──
    // The client tells us which modules exist (Config.UiModules); each one's script is loaded once and
    // calls Mech.register(name, { open(data, el), close(el), onMessage(msg, el), preview() }).
    const NAME = /^[a-z0-9_-]{1,32}$/;
    const mods = {};            // name -> { api, el }
    const queued = {};          // name -> messages that arrived before its script registered
    const requested = new Set();
    const openMods = new Set();
    const previewMod = IN_GAME ? null : new URLSearchParams(location.search).get('mod');

    function mount(name) {
        let el = document.getElementById(`mod-${name}`);
        if (!el) {
            el = document.createElement('div');
            el.id = `mod-${name}`;
            el.className = 'mech-mod is-hidden';
            document.body.appendChild(el);
        }
        return el;
    }

    function deliver(name, msg) {
        const m = mods[name];
        if (!m) { (queued[name] = queued[name] || []).push(msg); return; }
        const { api, el } = m;
        try {
            if (msg.kind === 'open') {
                el.classList.remove('is-hidden');
                openMods.add(name);
                if (api.open) api.open(msg.data || {}, el);
            } else if (msg.kind === 'close') {
                el.classList.add('is-hidden');
                openMods.delete(name);
                if (api.close) api.close(el);
            } else if (api.onMessage) {
                api.onMessage({ kind: msg.kind, data: msg.data || {} }, el);
            }
        } catch (err) {
            console.error(`[mech:${name}]`, err);
        }
    }

    function loadModules(list) {
        (Array.isArray(list) ? list : []).forEach((name) => {
            if (typeof name !== 'string' || !NAME.test(name) || requested.has(name)) return;
            requested.add(name);
            const s = document.createElement('script');
            s.src = `modules/${name}.js`;
            s.onerror = () => console.error(`[mech] modules/${name}.js could not be loaded`);
            document.body.appendChild(s);
        });
    }

    window.Mech = {
        IN_GAME, $, esc, post, head,
        /** A module's script registers itself (once). */
        register(name, api) {
            if (typeof name !== 'string' || !NAME.test(name) || mods[name]) return;
            mods[name] = { api: api || {}, el: mount(name) };
            (queued[name] || []).forEach((msg) => deliver(name, msg));
            delete queued[name];
            if (name === previewMod && api && typeof api.preview === 'function') deliver(name, { kind: 'open', data: api.preview() });
        },
        /** Adds html/modules/<name>.css (once). */
        css(name) {
            if (!NAME.test(name) || document.getElementById(`mod-css-${name}`)) return;
            const l = document.createElement('link');
            l.id = `mod-css-${name}`;
            l.rel = 'stylesheet';
            l.href = `modules/${name}.css`;
            document.head.appendChild(l);
        },
        /** Asks the client to close the module (it drops the mouse and sends 'close' back). */
        close(name) {
            if (IN_GAME) post('moduleClose', { name });
            else deliver(name, { kind: 'close' });
        },
        isOpen: (name) => openMods.has(name),
    };

    window.addEventListener('keydown', (e) => {
        if (e.key !== 'Escape') return;
        if (openMods.size) return openMods.forEach((name) => window.Mech.close(name));
        if (!$('#tuner').classList.contains('is-hidden')) return post('closeTuner');
        if (!$('#menu').classList.contains('is-hidden') || !$('#form').classList.contains('is-hidden')) post('menuClose');
    });

    const handlers = { menu, form, tuner, modules: loadModules };
    window.addEventListener('message', (e) => {
        const d = e.data || {};
        if (d.action === 'module') return typeof d.module === 'string' && deliver(d.module, d);
        if (handlers[d.action]) handlers[d.action](d.data || {});
    });

    // Outside the game: sample screens to check the layout (?menu, ?form, ?tuner)
    if (!IN_GAME) {
        document.body.style.background = 'linear-gradient(180deg, #4b5563, #1f2937)';
        const q = location.search.slice(1) || 'menu';
        if (q === 'menu') menu({ show: true, title: 'Vehicle Stats · ABC123', items: [
            { label: 'Engine Health', sub: '82%', disabled: true },
            { label: 'Body Health', sub: '64%', disabled: true },
            { label: 'Brakes', sub: '21% · Needs repair · 2x Copper' },
            { label: 'Radiator', sub: '100% · Good · 2x Steel', disabled: true },
            { label: 'Bill customer', sub: 'Invoice the person next to you: $1,550' },
        ] });
        if (q === 'form') form({ show: true, title: 'Custom Color', submit: 'Submit', fields: [
            { name: 'color', label: 'Color', type: 'color', value: '#8b5cf6' },
            { name: 'section', label: 'Section', type: 'radio', value: 'primary', options: [{ value: 'primary', text: 'Primary' }, { value: 'secondary', text: 'Secondary' }] },
            { name: 'finish', label: 'Type', type: 'radio', value: 'metallic', options: [{ value: 'metallic', text: 'Metallic' }, { value: 'matte', text: 'Matte' }, { value: 'chrome', text: 'Chrome' }] },
            { name: 'preset', label: 'Standard', type: 'select', value: '1', options: [{ value: '1', text: 'White Smoke' }, { value: '2', text: '<b>Black</b> Smoke' }] },
        ] });
        if (q === 'tuner') tuner({ show: true, stats: { fMass: 1400, fInitialDragCoeff: 7.8, nInitialDriveGears: 6, fInitialDriveForce: 0.32, fDriveInertia: 1, fDriveBiasFront: 0, fInitialDriveMaxFlatVel: 160 } });
    }

    // Outside the game: ?mod=<name> loads that module and shows its preview() sample
    if (previewMod) loadModules([previewMod]);

    // Accent colour from vanta-core and the module list (retried: the client may not be ready yet)
    if (IN_GAME) {
        const init = (tries) => fetch(`https://${GetParentResourceName()}/init`, { method: 'POST', body: '{}' })
            .then((r) => r.json())
            .then((d) => {
                if (d && typeof d.accent === 'string' && /^#[0-9a-f]{3,8}$/i.test(d.accent)) {
                    document.documentElement.style.setProperty('--v-accent', d.accent);
                }
                loadModules(d && d.modules);
            })
            .catch(() => { if (tries > 0) setTimeout(() => init(tries - 1), 1000); });
        init(5);
    }
})();
