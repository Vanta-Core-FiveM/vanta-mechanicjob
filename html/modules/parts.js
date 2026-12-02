// Tiered parts: the install page (vehicle tiers C/B/A/S, the skill a tier needs, Install / Cancel).
// The client sends every text already translated; the server checks everything again on Install.
(() => {
    const { esc, post, head } = window.Mech;
    window.Mech.css('parts');

    function render(d, el) {
        const tiers = Array.isArray(d.tiers) ? d.tiers : [];
        const t = d.text || {};
        const skill = d.skill || {};
        const progress = skill.next ? Math.min(100, Math.round((Number(skill.xp) || 0) / skill.next * 100)) : 100;
        el.innerHTML = `
            <div class="v-panel mech-card parts-card">
                ${head(d.title)}
                ${d.plate ? `<p class="parts-plate">${esc(d.plate)}</p>` : ''}
                <div class="parts-tiers">
                    ${tiers.map((x) => `
                        <div class="parts-tier ${x.tier === d.tier ? 'is-target' : ''} ${x.installed ? 'is-installed' : ''} ${(Number(skill.level) || 0) < x.level ? 'is-locked' : ''}">
                            <strong>${esc(x.tier)}</strong>
                            <small>${x.installed ? esc(t.current) : `Lv ${esc(x.level)}`}</small>
                        </div>`).join('')}
                </div>
                <div class="parts-skill">
                    <div class="parts-skill__row"><span>${esc(t.yours)}</span><span>${esc(t.xp)}</span></div>
                    <div class="parts-bar"><i style="width:${progress}%"></i></div>
                    <p class="parts-need ${d.canInstall ? '' : 'is-bad'}">${esc(t.already || t.requires)}</p>
                </div>
                <div class="parts-foot">
                    <button type="button" class="v-btn" data-cancel>${esc(t.cancel || 'Cancel')}</button>
                    <button type="button" class="v-btn v-btn--primary" data-install ${d.canInstall ? '' : 'disabled'}>${esc(t.install || 'Install')}</button>
                </div>
            </div>`;
    }

    window.Mech.register('parts', {
        open(data, el) {
            render(data, el);
            el.onclick = (e) => {
                if (e.target.closest('[data-close], [data-cancel]')) return window.Mech.close('parts');
                const btn = e.target.closest('[data-install]');
                if (btn && !btn.disabled) post('parts:install');
            };
        },
        close(el) { el.innerHTML = ''; },
        preview: () => ({
            title: 'Install Engine (A)',
            plate: 'OWNED1',
            tier: 'A',
            canInstall: true,
            skill: { level: 3, xp: 900, next: 1750 },
            tiers: [
                { tier: 'C', level: 1, installed: true },
                { tier: 'B', level: 2 },
                { tier: 'A', level: 3 },
                { tier: 'S', level: 4 },
            ],
            text: { current: 'Installed', requires: 'Needs skill level 3', yours: 'Your skill: level 3', xp: '+35 XP', install: 'Install', cancel: 'Cancel' },
        }),
    });
})();
