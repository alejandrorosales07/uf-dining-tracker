const TIME_ZONE = 'America/New_York';
const BROWARD = '62b9907ab63f1e08defdd0bb';
const OFFICIAL_MENU = 'https://dineoncampus.com/uf/whats-on-the-menu';
const RELEASED_DATA = 'https://raw.githubusercontent.com/alejandrorosales07/uf-dining-tracker/menu-data/data/';
const BUNDLED_DATA = new URL('./data/', import.meta.url);
const DATA_ROOTS = location.hostname === 'alejandrorosales07.github.io'
    ? [RELEASED_DATA, BUNDLED_DATA]
    : [BUNDLED_DATA, RELEASED_DATA];
const DEFAULT_GOALS = { calories: 2000, protein: 150, carbs: 250, fat: 70 };
const MACROS = Object.keys(DEFAULT_GOALS);
const ADDITIONAL = { fiber: 'g', sugar: 'g', sodium: 'mg', cholesterol: 'mg' };
const NUTRIENTS = [...MACROS, ...Object.keys(ADDITIONAL)];
const calendar = new Intl.DateTimeFormat('en-CA', {
    timeZone: TIME_ZONE, year: 'numeric', month: '2-digit', day: '2-digit',
});
const calendarDay = new Intl.DateTimeFormat('en-US', {
    timeZone: 'UTC', weekday: 'short', month: 'short', day: 'numeric',
});
const campusClock = new Intl.DateTimeFormat('en-US', {
    timeZone: TIME_ZONE, month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit',
});
const campusHour = new Intl.DateTimeFormat('en-US', {
    timeZone: TIME_ZONE, hour: '2-digit', hourCycle: 'h23',
});
const servingClock = new Intl.DateTimeFormat('en-US', {
    timeZone: 'UTC', hour: 'numeric', minute: '2-digit',
});
const numberFormat = new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 });
const byId = id => document.getElementById(id);
const venueSelect = byId('venue-select');
const dateSelect = byId('date-select');
const menuSearch = byId('menu-search');

let locations = [];
let selectedVenueId = readStorage('ufDiningVenue', BROWARD);
let selectedPeriodId;
let menuSnapshot;
let menuLoading = true;
let refreshFailed = false;
let menuRequest = 0;
let lastRefresh = 0;
let today = diningDate();
let trackedItems = readEntries();
let goals = readGoals();
let manualItem;
let installEvent;

function diningDate() {
    const parts = Object.fromEntries(calendar.formatToParts(new Date()).map(({ type, value }) => [type, value]));
    return [parts.year, parts.month, parts.day].join('-');
}

function shiftDate(date, offset) {
    const day = new Date(date + 'T12:00:00Z');
    day.setUTCDate(day.getUTCDate() + offset);
    return day.toISOString().slice(0, 10);
}

function friendlyDate(date) {
    const parsed = new Date(date + 'T12:00:00Z');
    return Number.isNaN(parsed.valueOf()) ? date : calendarDay.format(parsed);
}

function readStorage(key, fallback) {
    try {
        const raw = localStorage.getItem(key);
        return raw === null ? fallback : JSON.parse(raw) ?? fallback;
    } catch {
        return fallback;
    }
}

function saveStorage(key, value) {
    try {
        localStorage.setItem(key, JSON.stringify(value));
    } catch {
        // Keep the current session usable when browser storage is unavailable.
    }
}

function element(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
}

function button(className, label, onClick) {
    const node = element('button', className, label);
    node.type = 'button';
    node.addEventListener('click', onClick);
    return node;
}

async function readMenuFile(path, valid) {
    for (const root of DATA_ROOTS) {
        const controller = new AbortController();
        const timeout = setTimeout(() => controller.abort(), 8000);
        try {
            const response = await fetch(new URL(path, root), {
                cache: 'no-cache', credentials: 'omit', signal: controller.signal,
            });
            if (!response.ok) continue;
            const data = await response.json();
            if (valid(data)) return { data, saved: response.headers.get('X-UF-Dining-Saved') === '1' };
        } catch {
            // Try the other copy when the connection or response is unavailable.
        } finally {
            clearTimeout(timeout);
        }
    }
    return null;
}

async function loadLocations() {
    const result = await readMenuFile('locations.json', payload =>
        Array.isArray(payload?.locations) && payload.locations.length > 0);
    if (!result) return;
    locations = result.data.locations;
    if (!locations.some(venue => venue.id === selectedVenueId)) {
        selectedVenueId = locations.find(venue => venue.id === BROWARD)?.id ?? locations[0].id;
    }
    const groups = new Map();
    for (const venue of locations) {
        const name = venue.building || 'Other campus locations';
        if (!groups.has(name)) {
            const group = element('optgroup');
            group.label = name;
            groups.set(name, group);
        }
        const option = element('option', '', venue.name);
        option.value = venue.id;
        groups.get(name).append(option);
    }
    venueSelect.replaceChildren(...groups.values());
    venueSelect.value = selectedVenueId;
    renderMenu();
}

async function refreshMenu() {
    const request = ++menuRequest;
    const offset = Number(dateSelect.value);
    const requestedDate = shiftDate(today, offset);
    const readDate = date => readMenuFile('menus/' + date + '.json', payload =>
        payload?.date === date && payload.venues && typeof payload.venues === 'object');
    menuLoading = true;
    lastRefresh = Date.now();
    renderMenu();
    const latest = await readDate(requestedDate);
    const saved = menuSnapshot?.date === requestedDate ? menuSnapshot : null;
    const previousDay = !latest && !saved && !offset ? await readDate(shiftDate(requestedDate, -1)) : null;
    if (request !== menuRequest) return;
    menuSnapshot = latest?.data ?? saved ?? previousDay?.data;
    refreshFailed = !latest || latest.saved;
    menuLoading = false;
    renderMenu();
}

function chooseVenue(id) {
    selectedVenueId = id;
    selectedPeriodId = undefined;
    venueSelect.value = id;
    menuSearch.value = '';
    saveStorage('ufDiningVenue', id);
    renderMenu();
}

function dateChanged() {
    const current = diningDate();
    if (today === current) return false;
    today = current;
    selectedPeriodId = undefined;
    trackedItems = readEntries();
    updateTracker();
    return true;
}

function menuPeriod(periods) {
    const chosen = periods.find(period => period.id === selectedPeriodId);
    if (chosen) return chosen;
    const hour = Number(campusHour.format(new Date()));
    const meal = hour < 11 ? 'breakfast' : hour < 16 ? 'lunch' : 'dinner';
    return periods.find(period => period.name.toLowerCase() === meal && period.items.length)
        ?? periods.find(period => period.items.length)
        ?? periods[0];
}

function servingHours(ranges) {
    return (ranges ?? []).map(range => range.replace(/\d{2}:\d{2}/g, time => {
        const [hour, minute] = time.split(':').map(Number);
        return servingClock.format(new Date(Date.UTC(2020, 0, 1, hour, minute)));
    })).join(', ');
}

function renderMenu() {
    const venue = locations.find(candidate => candidate.id === selectedVenueId);
    const requestedDate = shiftDate(today, Number(dateSelect.value));
    const snapshot = menuSnapshot?.date <= requestedDate ? menuSnapshot : null;
    const menu = snapshot?.venues[selectedVenueId];
    const periods = menu?.periods ?? [];
    const period = menuPeriod(periods);
    const canAdd = snapshot?.date === today && !Number(dateSelect.value);
    const status = byId('menu-status');

    byId('hall-name').textContent = venue?.name ?? 'Campus menus';
    byId('source-link').href = venue?.sourceUrl?.startsWith('https://dineoncampus.com/uf/locations/')
        ? venue.sourceUrl : OFFICIAL_MENU;
    byId('refresh-menu').disabled = menuLoading;
    byId('suggestions-button').disabled = !canAdd || !period?.items.some(completeMacros);
    for (const shortcut of document.querySelectorAll('[data-venue]')) {
        const active = shortcut.dataset.venue === selectedVenueId;
        shortcut.classList.toggle('active', active);
        shortcut.setAttribute('aria-pressed', String(active));
    }

    const messages = [];
    if (menuLoading) {
        messages.push('Checking published menus…');
    } else if (menu?.status === 'closed' && snapshot.date === requestedDate) {
        messages.push('Closed on ' + friendlyDate(requestedDate) + '.');
    } else if (!snapshot || !periods.length) {
        messages.push('No verified menu for ' + friendlyDate(requestedDate) + '.');
    } else if (snapshot.date !== requestedDate) {
        messages.push('Showing the saved menu for ' + friendlyDate(snapshot.date) + '.');
    } else {
        messages.push('Menu for ' + friendlyDate(snapshot.date) + '.');
    }
    if (menu?.status === 'stale' || period?.stale) messages.push('Showing the last verified items.');
    if (menu?.status === 'partial' || period?.unavailable) messages.push('Some items could not be refreshed.');
    if (!menuLoading && (refreshFailed || !navigator.onLine) && snapshot?.date === requestedDate && periods.length) {
        messages.push('Showing the saved copy.');
    }
    if (menu?.hours?.length) messages.push('Published hours ' + servingHours(menu.hours) + ' ET.');
    if (menu?.checkedAt && Number.isFinite(Date.parse(menu.checkedAt)) && menu.status !== 'closed') {
        messages.push('Last checked ' + campusClock.format(new Date(menu.checkedAt)) + ' ET.');
    }
    status.textContent = messages.join(' ');
    status.toggleAttribute('data-attention', !menuLoading &&
        (!snapshot || snapshot.date !== requestedDate || ['stale', 'partial', 'unavailable'].includes(menu?.status)));
    menuSearch.disabled = !period?.items.length;

    byId('meal-tabs').replaceChildren(...periods.map(candidate => {
        const active = candidate.id === period?.id;
        const tab = button('tab' + (active ? ' active' : ''), candidate.name, () => {
            selectedPeriodId = candidate.id;
            renderMenu();
        });
        tab.setAttribute('aria-pressed', String(active));
        return tab;
    }));

    const search = menuSearch.value.trim().toLocaleLowerCase();
    const items = (period?.items ?? []).filter(item =>
        (item.name + ' ' + (item.station ?? '')).toLocaleLowerCase().includes(search));
    const list = byId('menu-items');
    if (!items.length) {
        const message = menuLoading ? 'Loading menu…'
            : menu?.status === 'closed' ? 'This location is closed on the selected date.'
            : search && period?.items.length ? 'No foods match your search.'
            : 'You can log food manually.';
        list.replaceChildren(element('p', 'empty-state', message));
        return;
    }
    list.replaceChildren(...items.map(item => renderMenuItem(item, canAdd)));
}

function completeMacros(item) {
    return MACROS.every(field => Number.isFinite(item[field]));
}

function nutrientLabel(item, field, unit) {
    if (!Number.isFinite(item[field])) return '—';
    return (item.qualifiers?.[field] ?? numberFormat.format(item[field])) + ' ' + unit;
}

function macroLine(item) {
    if (MACROS.every(field => item[field] == null)) return 'Nutrition unavailable';
    return [
        nutrientLabel(item, 'calories', 'kcal'),
        nutrientLabel(item, 'protein', 'g') + ' protein',
        nutrientLabel(item, 'carbs', 'g') + ' carbs',
        nutrientLabel(item, 'fat', 'g') + ' fat',
    ].join(' · ');
}

function renderMenuItem(item, canAdd) {
    const row = element('article', 'menu-item');
    const details = element('div', 'item-info');
    const portion = [item.station, item.portion].filter(Boolean).join(' · ');
    details.append(element('h3', 'item-name', item.name));
    if (portion) details.append(element('p', 'item-stats', portion));
    details.append(element('p', 'item-stats', macroLine(item)));
    row.append(details);
    if (canAdd) {
        const label = completeMacros(item) ? 'Add' : 'Log manually';
        const add = button('add-btn', label, () => {
            if (completeMacros(item)) addItem(item);
            else openManual(item);
        });
        add.setAttribute('aria-label', label + ' ' + item.name);
        row.append(add);
    }
    return row;
}

function entryKey() {
    return 'ufDiningEntries:' + today;
}

function readEntries(fallback = []) {
    const entries = readStorage(entryKey(), fallback);
    return Array.isArray(entries) ? entries : fallback;
}

function readGoals() {
    const saved = readStorage('dailyGoals', {});
    return Object.fromEntries(MACROS.map(field => {
        const value = Number(saved[field]);
        return [field, Number.isFinite(value) && value >= (field === 'calories' ? 1 : 0)
            ? value : DEFAULT_GOALS[field]];
    }));
}

function readHistory() {
    const saved = readStorage('nutritionHistory', []);
    return Array.isArray(saved) ? saved.filter(day => typeof day?.date === 'string') : [];
}

function totalsFor(entries) {
    const totals = Object.fromEntries(NUTRIENTS.map(field => [field, 0]));
    for (const item of entries) {
        for (const field of NUTRIENTS) {
            if (Number.isFinite(item[field])) totals[field] += item[field] * item.servings;
        }
    }
    return totals;
}

function changeEntries(change) {
    if (dateChanged()) void refreshMenu();
    trackedItems = change(readEntries(trackedItems));
    saveStorage(entryKey(), trackedItems);
    const history = readHistory();
    const current = { date: today, ...totalsFor(trackedItems), items: trackedItems.length };
    saveStorage('nutritionHistory', [current, ...history.filter(day => day.date !== today)].slice(0, 30));
    updateTracker();
}

function addItem(item) {
    const id = globalThis.crypto?.randomUUID?.() ?? (Date.now() + '-' + Math.random());
    changeEntries(entries => [...entries, { ...item, servings: 1, id }]);
}

function updateTracker() {
    const totals = totalsFor(trackedItems);
    for (const field of MACROS) {
        const id = field === 'calories' ? 'cal' : field;
        const total = totals[field];
        const goal = goals[field];
        const progress = goal ? Math.min(total / goal * 100, 100) : (total > 0 ? 100 : 0);
        const unit = field === 'calories' ? ' kcal' : ' g';
        byId(id + '-progress').textContent = numberFormat.format(total) + unit + ' / ' + numberFormat.format(goal) + unit;
        const bar = byId(id + '-bar');
        bar.style.width = progress + '%';
        bar.textContent = progress > 0 ? Math.round(progress) + '%' : '';
        bar.classList.toggle('over', total > goal);
    }
    for (const [field, unit] of Object.entries(ADDITIONAL)) {
        const known = trackedItems.some(item => Number.isFinite(item[field]));
        byId(field + '-val').textContent = known || !trackedItems.length
            ? numberFormat.format(totals[field]) + ' ' + unit : '—';
    }
    const notice = byId('tracker-notice');
    const uncertain = trackedItems.some(item =>
        NUTRIENTS.some(field => !Number.isFinite(item[field])) || Object.keys(item.qualifiers ?? {}).length);
    notice.hidden = !uncertain;
    notice.textContent = uncertain ? 'Totals use the available values and may include estimates.' : '';
    byId('clear-button').disabled = !trackedItems.length;
    byId('tracked-list').replaceChildren(...(trackedItems.length
        ? trackedItems.map(renderEntry) : [element('p', 'empty-state', 'No foods logged today.')]));
}

function renderEntry(item) {
    const row = element('div', 'tracked-item');
    const details = element('div');
    details.append(element('div', 'tracked-item-name', item.name),
        element('div', 'tracked-item-stats', [
            item.portion,
            Number.isFinite(item.calories) ? numberFormat.format(item.calories * item.servings) + ' kcal' : 'Calories unavailable',
        ].filter(Boolean).join(' · ')));
    const actions = element('div', 'tracked-actions');
    const label = element('label', '', 'Servings');
    const input = element('input', 'servings-input');
    input.type = 'number';
    input.min = '0.01';
    input.step = 'any';
    input.required = true;
    input.value = item.servings;
    input.setAttribute('aria-label', 'Servings for ' + item.name);
    input.addEventListener('change', () => {
        if (!input.reportValidity()) return;
        const servings = input.valueAsNumber;
        changeEntries(entries => entries.map(entry => entry.id === item.id ? { ...entry, servings } : entry));
    });
    label.append(input);
    const remove = button('remove-btn', 'Remove', () =>
        changeEntries(entries => entries.filter(entry => entry.id !== item.id)));
    remove.setAttribute('aria-label', 'Remove ' + item.name);
    actions.append(label, remove);
    row.append(details, actions);
    return row;
}

function openManual(item) {
    manualItem = item;
    const form = byId('manual-form');
    form.reset();
    byId('manual-error').hidden = true;
    byId('manual-hint').textContent = item?.portion
        ? 'Fill in any known values for ' + item.portion + '. You can leave unknown values blank.'
        : 'Enter the nutrition for the amount you ate. You can leave unknown values blank.';
    if (item) {
        form.elements.namedItem('food').value = item.name;
        for (const field of MACROS) form.elements.namedItem(field).value = item[field] ?? '';
    }
    byId('manual-dialog').showModal();
}

function saveManual(event) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    const item = { ...manualItem, name: String(data.get('food')).trim() };
    delete item.qualifiers;
    for (const field of MACROS) {
        const value = data.get(field);
        item[field] = value === '' ? null : Number(value);
    }
    if (!item.name || MACROS.every(field => item[field] === null)) {
        const error = byId('manual-error');
        error.textContent = 'Enter a food name and at least one nutrition value.';
        error.hidden = false;
        return;
    }
    addItem(item);
    byId('manual-dialog').close();
}

function showHistory() {
    dateChanged();
    const history = readHistory();
    const rows = history.map(day => {
        const row = element('div', 'history-item');
        const label = day.date === today ? 'Today' : friendlyDate(day.date);
        const macros = element('div', 'history-stats');
        for (const [field, unit] of Object.entries({
            calories: ' kcal', protein: ' g protein', carbs: ' g carbs', fat: ' g fat', items: ' items',
        })) {
            macros.append(element('div', '', numberFormat.format(Number(day[field]) || 0) + unit));
        }
        row.append(element('div', 'history-date', label), macros);
        return row;
    });
    byId('history-list').replaceChildren(...(rows.length
        ? rows : [element('p', 'empty-state', 'Log food to start your history.')]));
    byId('history-dialog').showModal();
}

function showSuggestions() {
    const totals = totalsFor(trackedItems);
    const remaining = Object.fromEntries(MACROS.map(field => [field, Math.max(0, goals[field] - totals[field])]));
    const period = menuPeriod(menuSnapshot?.venues[selectedVenueId]?.periods ?? []);
    const suggestions = (period?.items ?? [])
        .filter(item => completeMacros(item) && item.calories > 0 && item.calories <= remaining.calories)
        .map(item => ({
            item,
            score: MACROS.reduce((score, field) => score +
                (remaining[field] ? Math.min(item[field] / remaining[field], 1) : 0), 0)
                - (item.sodium ?? 0) / 4000,
        }))
        .sort((a, b) => b.score - a.score)
        .slice(0, 5);
    byId('suggestions-list').replaceChildren(...(suggestions.length
        ? suggestions.map(({ item }) => renderMenuItem(item, true))
        : [element('p', 'empty-state', 'No foods in this meal period fit your remaining calorie goal.')]));
    byId('suggestions-dialog').showModal();
    for (const add of byId('suggestions-list').querySelectorAll('.add-btn')) {
        add.addEventListener('click', () => byId('suggestions-dialog').close(), { once: true });
    }
}

function checkForUpdate() {
    if (dateChanged() || Date.now() - lastRefresh > 15 * 60_000) void refreshMenu();
}

venueSelect.addEventListener('change', () => chooseVenue(venueSelect.value));
for (const shortcut of document.querySelectorAll('[data-venue]')) {
    shortcut.addEventListener('click', () => chooseVenue(shortcut.dataset.venue));
}
dateSelect.addEventListener('change', () => {
    dateChanged();
    selectedPeriodId = undefined;
    void refreshMenu();
});
menuSearch.addEventListener('input', renderMenu);
byId('refresh-menu').addEventListener('click', () => {
    dateChanged();
    void loadLocations();
    void refreshMenu();
});
byId('manual-button').addEventListener('click', () => openManual());
byId('manual-form').addEventListener('submit', saveManual);
byId('history-button').addEventListener('click', showHistory);
byId('suggestions-button').addEventListener('click', showSuggestions);
byId('goals-button').addEventListener('click', () => {
    for (const field of MACROS) byId('goals-form').elements.namedItem(field).value = goals[field];
    byId('goals-dialog').showModal();
});
byId('goals-form').addEventListener('submit', event => {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    goals = Object.fromEntries(MACROS.map(field => [field, Number(data.get(field))]));
    saveStorage('dailyGoals', goals);
    updateTracker();
    byId('goals-dialog').close();
});
byId('clear-button').addEventListener('click', () => {
    if (dateChanged()) {
        void refreshMenu();
        return;
    }
    if (trackedItems.length && confirm('Clear the foods you logged today?')) changeEntries(() => []);
});
for (const close of document.querySelectorAll('[data-close]')) {
    close.addEventListener('click', () => close.closest('dialog').close());
}
window.addEventListener('storage', event => {
    if (event.key === 'dailyGoals' || event.key === entryKey()) {
        goals = readGoals();
        trackedItems = readEntries();
        updateTracker();
    }
});
document.addEventListener('visibilitychange', () => {
    if (!document.hidden) checkForUpdate();
});
window.addEventListener('online', () => {
    dateChanged();
    void refreshMenu();
});
setInterval(checkForUpdate, 60_000);

window.addEventListener('beforeinstallprompt', event => {
    event.preventDefault();
    installEvent = event;
    byId('install-prompt').classList.add('show');
});
byId('install-button').addEventListener('click', async () => {
    if (!installEvent) return;
    await installEvent.prompt();
    installEvent = undefined;
    byId('install-prompt').classList.remove('show');
});
if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./service-worker.js').catch(error => {
        console.warn('Offline support is unavailable:', error);
    });
    navigator.serviceWorker.addEventListener('controllerchange', () => {
        void loadLocations();
        void refreshMenu();
    }, { once: true });
}

updateTracker();
void loadLocations();
void refreshMenu();
