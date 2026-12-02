// Parts bench: recipes by tab (tiered parts, service parts, tools, materials), what each needs, how long it
// takes at your skill level, and how many to make. The server sends the list and checks it all again.
(() => {
    const { esc, post, head } = window.Mech;
    window.Mech.css('crafting');

    const GROUPS = ['tier', 'service', 'tools', 'materials'];
    let state = null; // { data, group, id, amount }

    const fill = (tpl, key, value) => String(tpl || '').replace(key, value);
    const seconds = (ms) => {
        const s = Math.round((Number(ms) || 0) / 1000);
        return s >= 60 ? `${Math.floor(s / 60)}m ${s % 60}s` : `${s}s`;
    };

    function render(el) {
        const d = state.data;
        const t = d.text || {};
        const recipes = Array.isArray(d.recipes) ? d.recipes : [];
        const shown = recipes.filter((r) => state.group === 'all' || r.group === state.group);
        const pick = recipes.find((r) => r.id === state.id);
        const max = Math.max(1, Number(d.maxAmount) || 1);
        const amount = Math.min(max, Math.max(1, state.amount));
        const materials = pick && Array.isArray(pick.materials) ? pick.materials : [];
        const canCraft = pick && !pick.locked && d.toolkit !== false;
        const skill = d.skill || {};
        const progress = skill.next ? Math.min(100, Math.round((Number(skill.xp) || 0) / skill.next * 100)) : 100;

        el.innerHTML = `
            <div class="v-panel mech-card craft-card">
                ${head(d.title)}
                <div class="craft-skill">
                    <span>${esc(t.yours)}</span>
                    <div class="craft-bar"><i style="width:${progress}%"></i></div>
                </div>
                ${t.noToolkit ? `<p class="craft-warn">${esc(t.noToolkit)}</p>` : ''}
                <nav class="mech-tabs craft-tabs">
                    ${['all', ...GROUPS].map((g) => `<button type="button" data-group="${g}" aria-pressed="${state.group === g}">${esc(t[g] || g)}</button>`).join('')}
                </nav>
                <div class="craft-body">
                    <div class="craft-list">
                        ${shown.map((r) => `
                            <button type="button" class="craft-row ${r.id === state.id ? 'is-on' : ''} ${r.locked ? 'is-locked' : ''}" data-id="${esc(r.id)}">
                                <strong>${esc(r.label)}${Number(r.amount) > 1 ? ` <em>x${esc(r.amount)}</em>` : ''}</strong>
                                <small>${esc(fill(t.level, '%LEVEL%', r.level))} · ${esc(seconds(r.time))}</small>
                            </button>`).join('') || `<p class="mech-empty">-</p>`}
                    </div>
                    <div class="craft-detail">
                        ${pick ? `
                            <h4>${esc(pick.label)}</h4>
                            <p class="craft-sub ${pick.locked ? 'is-bad' : ''}">${esc(pick.locked ? fill(t.locked, '%LEVEL%', pick.level) : fill(t.xp, '%XP%', (Number(pick.xp) || 0) * amount))}</p>
                            <p class="craft-label">${esc(t.needs)}</p>
                            <ul class="craft-mats">
                                ${materials.map((m) => `
                                    <li class="${m.have ? '' : 'is-missing'}"><span>${esc(m.label)}</span><b>${esc((Number(m.amount) || 0) * amount)}</b></li>`).join('')}
                            </ul>
                            <div class="craft-row2">
                                <div><p class="craft-label">${esc(t.amount)}</p>
                                    <div class="craft-amount">
                                        <button type="button" class="mech-x" data-step="-1">−</button>
                                        <span>${amount}</span>
                                        <button type="button" class="mech-x" data-step="1">+</button>
                                    </div>
                                </div>
                                <div><p class="craft-label">${esc(t.time)}</p><p class="craft-time">${esc(seconds((Number(pick.time) || 0) * amount))}</p></div>
                            </div>
                            <button type="button" class="v-btn v-btn--primary v-btn--block" data-craft ${canCraft ? '' : 'disabled'}>${esc(t.craft || 'Craft')}</button>
                        ` : `<p class="mech-empty">${esc(t.empty)}</p>`}
                    </div>
                </div>
            </div>`;
    }

    window.Mech.register('crafting', {
        open(data, el) {
            const first = (Array.isArray(data.recipes) ? data.recipes : []).find((r) => !r.locked);
            state = { data, group: 'all', id: first ? first.id : null, amount: 1 };
            render(el);
            el.onclick = (e) => {
                if (e.target.closest('[data-close]')) return window.Mech.close('crafting');
                const g = e.target.closest('[data-group]');
                if (g) { state.group = g.dataset.group; return render(el); }
                const row = e.target.closest('[data-id]');
                if (row) { state.id = row.dataset.id; state.amount = 1; return render(el); }
                const step = e.target.closest('[data-step]');
                if (step) {
                    const max = Math.max(1, Number(state.data.maxAmount) || 1);
                    state.amount = Math.min(max, Math.max(1, state.amount + Number(step.dataset.step)));
                    return render(el);
                }
                const btn = e.target.closest('[data-craft]');
                if (btn && !btn.disabled && state.id) post('crafting:craft', { id: state.id, amount: state.amount });
            };
        },
        close(el) { el.innerHTML = ''; el.onclick = null; state = null; },
        preview: () => ({
            title: 'Parts Bench',
            maxAmount: 5,
            toolkit: true,
            skill: { level: 2, xp: 400, next: 750 },
            recipes: [
                { id: 'veh_engine_c', label: 'Engine (C)', amount: 1, level: 1, group: 'tier', time: 10200, xp: 8, materials: [
                    { label: 'Copper Wire', amount: 1, have: true }, { label: 'Fasteners', amount: 2, have: true }, { label: 'Steel Plate', amount: 2, have: false }] },
                { id: 'veh_engine_b', label: 'Engine (B)', amount: 1, level: 2, group: 'tier', time: 18000, xp: 15, materials: [
                    { label: 'Copper Wire', amount: 3, have: true }, { label: 'Fasteners', amount: 4, have: true }, { label: 'Steel Plate', amount: 4, have: false }] },
                { id: 'veh_engine_a', label: 'Engine (A)', amount: 1, level: 3, group: 'tier', time: 24000, xp: 25, locked: true, materials: [
                    { label: '<b>Carbon</b>', amount: 1, have: false }] },
                { id: 'engine_oil', label: 'Engine Oil', amount: 1, level: 1, group: 'service', time: 5100, xp: 3, materials: [
                    { label: 'Plastic', amount: 1, have: true }, { label: 'Metal Scrap', amount: 1, have: true }] },
                { id: 'fasteners', label: 'Fasteners', amount: 4, level: 1, group: 'materials', time: 2550, xp: 1, materials: [
                    { label: 'Metal Scrap', amount: 2, have: true }] },
                { id: 'car_jack', label: 'Car Jack', amount: 1, level: 2, group: 'tools', time: 12000, xp: 6, materials: [
                    { label: 'Steel Plate', amount: 2, have: false }, { label: 'Coil Spring', amount: 1, have: true }] },
            ],
            text: {
                all: 'All', tier: 'Tiered parts', service: 'Service parts', tools: 'Tools', materials: 'Materials',
                needs: 'Materials', time: 'Time', amount: 'Amount', craft: 'Craft', empty: 'Pick a recipe',
                level: 'Lv %LEVEL%', locked: 'Needs skill level %LEVEL%', xp: '+%XP% XP', yours: 'Your skill: level 2',
            },
        }),
    });
})();
