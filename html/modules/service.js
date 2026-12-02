// OBD scanner: the car's fault codes and the condition of each service part (oil, plugs, battery, air
// filter, coolant, tyres). Mechanics get a Replace button per part; the server checks everything again.
(() => {
    const { esc, post, head } = window.Mech;
    window.Mech.css('service');

    const pct = (v) => Math.max(0, Math.min(100, Math.round(Number(v) || 0)));
    const STATES = new Set(['good', 'worn', 'bad']);

    function render(d, el) {
        const t = d.text || {};
        const parts = Array.isArray(d.parts) ? d.parts : [];
        const faults = Array.isArray(d.faults) ? d.faults : [];
        const check = faults.length > 0;
        el.innerHTML = `
            <div class="v-panel mech-card svc-card">
                ${head(d.title)}
                <div class="svc-top">
                    <span class="svc-plate">${esc(d.plate)}</span>
                    <span class="svc-odo">${esc(t.odometer)} <b>${esc(d.km)}</b></span>
                </div>
                <div class="svc-mil ${check ? 'is-on' : ''}">
                    <i aria-hidden="true"></i><span>${esc(check ? t.check : t.ok)}</span>
                </div>
                <h4 class="svc-h">${esc(t.parts)}</h4>
                <div class="svc-parts">
                    ${parts.map((p) => {
                        const state = STATES.has(p.state) ? p.state : 'good';
                        const value = pct(p.value);
                        return `
                        <div class="svc-part is-${state}">
                            <div class="svc-part__row">
                                <strong>${esc(p.label)}</strong>
                                <span>${value}% · ${esc(t[state])}</span>
                            </div>
                            <div class="svc-bar"><i style="width:${value}%"></i></div>
                            ${d.canService && p.replaceable ? `<button type="button" class="v-btn svc-replace" data-part="${esc(p.id)}">${esc(t.replace || 'Replace')}</button>` : ''}
                        </div>`;
                    }).join('')}
                </div>
                <h4 class="svc-h">${esc(t.faults)}</h4>
                <ul class="svc-codes">
                    ${faults.map((f) => `<li><code>${esc(f.code)}</code><span>${esc(f.text)}</span></li>`).join('') || `<li class="svc-none">${esc(t.none)}</li>`}
                </ul>
            </div>`;
    }

    window.Mech.register('service', {
        open(data, el) {
            render(data, el);
            el.onclick = (e) => {
                if (e.target.closest('[data-close]')) return window.Mech.close('service');
                const btn = e.target.closest('[data-part]');
                if (btn) post('service:replace', { part: btn.dataset.part });
            };
        },
        close(el) { el.innerHTML = ''; el.onclick = null; },
        preview: () => ({
            title: 'OBD-II scanner',
            plate: 'OWNED1',
            km: '1,284.6 km',
            canService: true,
            parts: [
                { id: 'oil', label: 'Engine oil', value: 8, state: 'bad', replaceable: true },
                { id: 'plugs', label: 'Spark plugs', value: 41, state: 'worn', replaceable: true },
                { id: 'battery', label: 'Battery', value: 12, state: 'bad', replaceable: true },
                { id: 'air', label: 'Air filter', value: 77, state: 'good', replaceable: true },
                { id: 'coolant', label: 'Coolant', value: 96, state: 'good', replaceable: false },
                { id: 'tyres', label: '<b>Tyres</b>', value: 55, state: 'good', replaceable: true },
            ],
            faults: [
                { code: 'B1318', text: 'Battery voltage low: battery dead' },
                { code: 'P0521', text: 'Engine oil pressure range/performance' },
                { code: 'P0524', text: 'Engine oil pressure too low: limp mode' },
                { code: 'P0562', text: 'System voltage low' },
            ],
            text: {
                odometer: 'Odometer', parts: 'Condition', faults: 'Fault codes', none: 'No fault codes stored',
                check: 'Check engine', ok: 'All systems OK', replace: 'Replace', good: 'Good', worn: 'Worn', bad: 'Replace now',
            },
        }),
    });
})();
