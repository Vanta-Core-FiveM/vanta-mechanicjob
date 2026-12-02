// Workshop: the mechanic tablet (calls, work orders, new quote, parts) and the customer's quote card.
// The client sends every text already translated. Totals shown here are only a preview: the server
// prices every quote and parts order itself.
(() => {
    const { esc, post, head } = window.Mech;
    window.Mech.css('workshop');

    const money = (n) => '$' + (Number(n) || 0).toLocaleString('en-US');
    const ago = (s) => (s < 60 ? `${s}s` : `${Math.floor(s / 60)}m`);
    let state = { view: 'tablet', tab: 'calls', tablet: {}, text: {}, quote: null, draft: { customer: '', lines: {} }, parts: {} };

    function callsTab(t, tablet) {
        const calls = Array.isArray(tablet.calls) ? tablet.calls : [];
        if (!calls.length) return `<p class="mech-empty">${esc(t.no_calls)}</p>`;
        return `<div class="ws-list">${calls.map((c) => `
            <div class="ws-row ${c.mine ? 'is-mine' : ''}">
                <div class="ws-main">
                    <strong>#${esc(c.id)} · ${esc(c.name)}</strong>
                    <small>${esc(c.message)}</small>
                    <small>${esc(c.distance)} m · ${esc(ago(Number(c.age) || 0))}</small>
                </div>
                <div class="ws-btns">
                    ${c.status === 'open' ? `<button type="button" class="v-btn v-btn--primary" data-act="acceptCall" data-id="${esc(c.id)}">${esc(t.accept)}</button>` : ''}
                    ${c.mine ? `<button type="button" class="v-btn" data-act="route" data-id="${esc(c.id)}">${esc(t.route)}</button>
                                <button type="button" class="v-btn" data-act="closeCall" data-id="${esc(c.id)}">${esc(t.close)}</button>` : ''}
                </div>
            </div>`).join('')}</div>`;
    }

    function ordersTab(t, tablet) {
        const orders = Array.isArray(tablet.orders) ? tablet.orders : [];
        if (!orders.length) return `<p class="mech-empty">${esc(t.no_orders)}</p>`;
        return `<div class="ws-list">${orders.map((o) => {
            const lines = (Array.isArray(o.lines) ? o.lines : []).map((l) => `${esc(l.label)} ×${esc(l.qty)}`).join(', ');
            const open = ['quoted', 'accepted', 'working'].includes(o.status);
            return `
            <div class="ws-row ${o.mine ? 'is-mine' : ''}">
                <div class="ws-main">
                    <strong>#${esc(o.id)} · ${esc(o.customer)} <span class="ws-chip ws-chip--${esc(o.status)}">${esc(o.status)}</span></strong>
                    <small>${lines}</small>
                    <small>${esc(o.mechanic)} · ${esc(money(o.total))}</small>
                </div>
                <div class="ws-btns">${o.mine ? `
                    ${o.status === 'accepted' ? `<button type="button" class="v-btn v-btn--primary" data-act="startOrder" data-id="${esc(o.id)}">${esc(t.start)}</button>` : ''}
                    ${o.status === 'working' ? `<button type="button" class="v-btn v-btn--primary" data-act="completeOrder" data-id="${esc(o.id)}">${esc(t.complete)}</button>` : ''}
                    ${open ? `<button type="button" class="v-btn" data-act="cancelOrder" data-id="${esc(o.id)}">${esc(t.cancel)}</button>` : ''}` : ''}
                </div>
            </div>`;
        }).join('')}</div>`;
    }

    function quoteTab(t, tablet) {
        const customers = Array.isArray(tablet.customers) ? tablet.customers : [];
        const services = Array.isArray(tablet.services) ? tablet.services : [];
        const max = (tablet.limits && tablet.limits.qty) || 10;
        if (!customers.length) return `<p class="mech-empty">${esc(t.no_customers)}</p>`;
        const total = services.reduce((sum, s) => sum + (Number(state.draft.lines[s.key]) || 0) * (Number(s.price) || 0), 0);
        return `
            <div class="v-field"><label>${esc(t.customer)}</label>
                <select class="v-input" data-customer>${customers.map((c) => `<option value="${esc(c.id)}" ${String(c.id) === String(state.draft.customer) ? 'selected' : ''}>${esc(c.name)} (${esc(c.id)})</option>`).join('')}</select>
            </div>
            <div class="ws-list ws-grid">${services.map((s) => `
                <label class="ws-line"><span>${esc(s.label)}<small>${esc(money(s.price))}</small></span>
                    <input class="v-input" type="number" min="0" max="${esc(max)}" step="1" data-line="${esc(s.key)}" value="${esc(state.draft.lines[s.key] || 0)}">
                </label>`).join('')}</div>
            <div class="ws-foot"><span>${esc(t.total)}: <b>${esc(money(total))}</b></span>
                <button type="button" class="v-btn v-btn--primary" data-send-quote ${total > 0 ? '' : 'disabled'}>${esc(t.send_quote)}</button></div>`;
    }

    function partsTab(t, tablet) {
        const s = tablet.supplier;
        if (!s) return '';
        const items = Array.isArray(s.items) ? s.items : [];
        const total = items.reduce((sum, i) => sum + (Number(state.parts[i.name]) || 0) * (Number(i.price) || 0), 0);
        const pending = Array.isArray(s.deliveries) ? s.deliveries : [];
        return `
            <p class="ws-balance">${esc(t.balance)}: <b>${esc(money(s.balance))}</b></p>
            ${pending.length ? `<p class="ws-sub">${esc(t.deliveries)}: ${pending.map((d) => `${esc(money(d.cost))} (${esc(ago(Number(d.eta) || 0))})`).join(' · ')}</p>` : ''}
            <div class="ws-list ws-grid">${items.map((i) => `
                <label class="ws-line"><span>${esc(i.label)}<small>${esc(money(i.price))}</small></span>
                    <input class="v-input" type="number" min="0" max="${esc(s.max || 50)}" step="1" data-part="${esc(i.name)}" value="${esc(state.parts[i.name] || 0)}">
                </label>`).join('')}</div>
            <div class="ws-foot"><span>${esc(t.total)}: <b>${esc(money(total))}</b></span>
                <button type="button" class="v-btn v-btn--primary" data-order ${total > 0 ? '' : 'disabled'}>${esc(t.order)}</button></div>`;
    }

    function renderTablet(el) {
        const t = state.text;
        const tablet = state.tablet || {};
        const me = tablet.me || {};
        const tabs = [['calls', t.tab_calls], ['orders', t.tab_orders], ['quote', t.tab_quote]];
        if (tablet.supplier) tabs.push(['parts', t.tab_parts]);
        if (!tabs.some(([k]) => k === state.tab)) state.tab = 'calls';
        if (!state.draft.customer && Array.isArray(tablet.customers) && tablet.customers[0]) state.draft.customer = tablet.customers[0].id;
        const body = { calls: callsTab, orders: ordersTab, quote: quoteTab, parts: partsTab }[state.tab](t, tablet);
        el.innerHTML = `
            <div class="v-panel ws-tablet">
                ${head(t.tablet)}
                <p class="ws-sub">${esc(me.shop)} · ${esc(me.name)} · ${esc(t.commission)}</p>
                <nav class="mech-tabs">${tabs.map(([k, label]) => `<button type="button" data-tab="${k}" aria-pressed="${k === state.tab}">${esc(label)}</button>`).join('')}</nav>
                <div class="ws-body">${body}</div>
            </div>`;
    }

    function renderQuote(el) {
        const t = state.text;
        const q = state.quote || {};
        const lines = Array.isArray(q.lines) ? q.lines : [];
        el.innerHTML = `
            <div class="v-panel mech-card ws-quote">
                ${head(t.title)}
                <p class="ws-sub">${esc(t.by)}</p>
                <div class="ws-list">${lines.map((l) => `
                    <div class="ws-qline"><span>${esc(l.label)} ×${esc(l.qty)}</span><b>${esc(money((Number(l.price) || 0) * (Number(l.qty) || 0)))}</b></div>`).join('')}</div>
                <div class="ws-qline ws-qtotal"><span>${esc(t.total)}</span><b>${esc(money(q.total))}</b></div>
                <div class="ws-foot ws-foot--end">
                    <button type="button" class="v-btn" data-respond="0">${esc(t.decline)}</button>
                    <button type="button" class="v-btn v-btn--primary" data-respond="1">${esc(t.accept)}</button>
                </div>
            </div>`;
    }

    function render(el) {
        el.classList.toggle('ws-is-quote', state.view === 'quote');
        if (state.view === 'quote') renderQuote(el); else renderTablet(el);
    }

    function wholeLines(source) {
        const out = {};
        Object.entries(source).forEach(([k, v]) => { const n = Math.floor(Number(v)); if (n > 0) out[k] = n; });
        return out;
    }

    function onClick(e, el) {
        if (e.target.closest('[data-close]')) return window.Mech.close('workshop');
        const tab = e.target.closest('[data-tab]');
        if (tab) { state.tab = tab.dataset.tab; return render(el); }
        const act = e.target.closest('[data-act]');
        if (act) return post(`workshop:${act.dataset.act}`, { id: Number(act.dataset.id) });
        if (e.target.closest('[data-send-quote]')) {
            post('workshop:quote', { customer: Number(state.draft.customer), lines: wholeLines(state.draft.lines) });
            state.draft.lines = {};
            state.tab = 'orders';
            return render(el);
        }
        if (e.target.closest('[data-order]')) {
            post('workshop:orderParts', { items: wholeLines(state.parts) });
            state.parts = {};
            return render(el);
        }
        const respond = e.target.closest('[data-respond]');
        if (respond) post('workshop:respond', { id: Number((state.quote || {}).id), accept: respond.dataset.respond === '1' });
    }

    function onChange(e, el) {
        const i = e.target;
        if (i.matches('[data-customer]')) state.draft.customer = i.value;
        else if (i.matches('[data-line]')) state.draft.lines[i.dataset.line] = i.value;
        else if (i.matches('[data-part]')) state.parts[i.dataset.part] = i.value;
        else return;
        const pos = i.dataset.line || i.dataset.part;
        render(el);
        if (pos) {
            const again = el.querySelector(`[data-line="${CSS.escape(pos)}"], [data-part="${CSS.escape(pos)}"]`);
            if (again) again.focus();
        }
    }

    window.Mech.register('workshop', {
        open(data, el) {
            state.view = data.view === 'quote' ? 'quote' : 'tablet';
            state.text = data.text || {};
            if (state.view === 'quote') state.quote = data.quote || {};
            else { state.tablet = data.tablet || {}; state.tab = 'calls'; }
            render(el);
            el.onclick = (e) => onClick(e, el);
            el.onchange = (e) => onChange(e, el);
        },
        close(el) { el.innerHTML = ''; el.onclick = null; el.onchange = null; },
        onMessage({ kind, data }, el) {
            if (kind === 'update' && state.view === 'tablet' && data.tablet) { state.tablet = data.tablet; render(el); }
        },
        preview: () => (new URLSearchParams(location.search).get('view') === 'quote' ? {
            view: 'quote',
            quote: { id: 7, total: 1150, lines: [{ label: 'Diagnostic check', qty: 1, price: 150 }, { label: '<b>Labour</b> (30 min)', qty: 4, price: 250 }] },
            text: { title: 'Quote from LS Customs', by: 'Mechanic: Jane Doe', total: 'Total', accept: 'Accept', decline: 'Decline' },
        } : {
            view: 'tablet',
            text: {
                tablet: 'Mechanic Tablet', tab_calls: 'Calls', tab_orders: 'Work orders', tab_quote: 'New quote', tab_parts: 'Parts',
                accept: 'Accept', route: 'Route', close: 'Close', start: 'Start job', complete: 'Invoice', cancel: 'Cancel',
                send_quote: 'Send quote', order: 'Order', customer: 'Customer', total: 'Total', balance: 'Shop account',
                deliveries: 'On the way', no_calls: 'No open calls', no_orders: 'No work orders', no_customers: 'Nobody close enough to quote',
                commission: 'Your commission: 10%',
            },
            tablet: {
                me: { name: 'Jane Doe', shop: 'LS Customs', commission: 10 },
                calls: [
                    { id: 12, name: 'John Smith', message: 'Flat tyre on the highway <script>', distance: 840, age: 75, status: 'open' },
                    { id: 11, name: 'Ann Lee', message: 'Engine smoking', distance: 120, age: 400, status: 'accepted', mine: true },
                ],
                orders: [
                    { id: 4, customer: 'John Smith', mechanic: 'Jane Doe', status: 'working', total: 1150, mine: true, lines: [{ label: 'Labour (30 min)', qty: 4 }] },
                    { id: 3, customer: 'Ann Lee', mechanic: 'Bob', status: 'invoiced', total: 600, lines: [{ label: 'Full service', qty: 1 }] },
                ],
                customers: [{ id: 3, name: 'John Smith' }],
                services: [{ key: 'diagnostic', label: 'Diagnostic check', price: 150 }, { key: 'labour', label: 'Labour (30 min)', price: 250 }],
                supplier: { balance: 25400, max: 50, deliveries: [{ cost: 800, eta: 240 }], items: [{ name: 'engine_oil', label: 'Engine Oil', price: 40 }, { name: 'tyre_set', label: 'Tyre Set', price: 300 }] },
                limits: { qty: 10 },
            },
        }),
    });
})();
