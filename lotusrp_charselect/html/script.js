console.log('[lotusrp_charselect] script.js loaded');

// ─── DOM refs ──────────────────────────────────────────────
const app        = document.getElementById('app');
const slotsEl    = document.getElementById('slots');
const charSec    = document.getElementById('charSection');
const btnSelect  = document.getElementById('btnSelect');
const btnCreate  = document.getElementById('btnCreate');
const lblSelect  = document.getElementById('lblSelect');
const lblCreate  = document.getElementById('lblCreate');
const titleEl    = document.getElementById('titleEl');
const toast      = document.getElementById('toast');

// ─── State ─────────────────────────────────────────────────
let state = {
  characters:    [],
  activeSlot:    0,
  maxCharacters: 2,
  currency:      'zł',
  locale:        {},
};

// ─── SVG Icons ─────────────────────────────────────────────
const ICONS = {
  gender:      `<svg viewBox="0 0 24 24"><circle cx="12" cy="8" r="4"/><path d="M6 20v-2c0-2.2 2.7-4 6-4s6 1.8 6 4v2"/></svg>`,
  birthdate:   `<svg viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>`,
  cash:        `<svg viewBox="0 0 24 24"><rect x="2" y="6" width="20" height="12" rx="2"/><circle cx="12" cy="12" r="3"/></svg>`,
  bank:        `<svg viewBox="0 0 24 24"><path d="M3 10h18M3 10L12 3l9 7M5 10v10M19 10v10M9 10v10M15 10v10M3 20h18"/></svg>`,
  nationality: `<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10zM2 12h20"/></svg>`,
  arrow:       `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12h14M12 5l7 7-7 7"/></svg>`,
  plus:        `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M12 8v8M8 12h8"/></svg>`,
};

// ─── Helpers ───────────────────────────────────────────────
function fetchNUI(name, data) {
  if (window.location.protocol === 'file:') return Promise.resolve({});
  const res = window.GetParentResourceName ? window.GetParentResourceName() : 'lotusrp_charselect';
  return fetch(`https://${res}/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(data || {}),
  }).then(r => r.json()).catch(() => ({}));
}

function formatMoney(amount, currency) {
  if (typeof amount !== 'number') amount = 0;
  return amount.toLocaleString('pl-PL') + '\u00A0' + (currency || 'zł');
}

function formatGender(g, locale) {
  if (g === 1 || g === '1') return locale.genderFemale || 'Kobieta';
  return locale.genderMale || 'Mężczyzna';
}

// ─── Slot selection ────────────────────────────────────────
function setActiveSlot(idx) {
  state.activeSlot = idx;
  renderSlots();
  renderChar();
  fetchNUI('changeSlot', { slot: idx });
}

// ─── Render slots ──────────────────────────────────────────
function renderSlots() {
  slotsEl.innerHTML = '';
  for (let i = 0; i < state.maxCharacters; i++) {
    const hasChar = !!state.characters[i];
    const el = document.createElement('div');
    el.className = 'slot' +
      (!hasChar ? ' is-empty' : '') +
      (i === state.activeSlot ? ' is-active' : '');
    el.textContent = (i + 1).toString();
    el.addEventListener('click', () => setActiveSlot(i));
    slotsEl.appendChild(el);
  }
}

// ─── Render character card ─────────────────────────────────
function renderChar() {
  const char   = state.characters[state.activeSlot];
  const locale = state.locale;
  const labels = locale.labels || {};

  charSec.innerHTML = '';

  if (!char) {
    charSec.innerHTML = `
      <div class="empty-state">
        <div class="empty-state__title">${locale.emptySlot || 'PUSTY SLOT'}</div>
        <div class="empty-state__hint">${locale.emptyHint || 'Kliknij <strong>Stwórz nową</strong> aby zacząć'}</div>
      </div>`;
    btnSelect.disabled = true;
    return;
  }

  btnSelect.disabled = false;

  const fullName = [char.firstname, char.lastname].filter(Boolean).join(' ') || '—';

  // Name
  const nameEl = document.createElement('div');
  nameEl.className = 'char-name';
  nameEl.textContent = fullName;
  charSec.appendChild(nameEl);

  // Grid
  const grid = document.createElement('div');
  grid.className = 'details-grid';

  const rows = [
    { icon: 'gender',    label: labels.gender    || 'Płeć',           value: formatGender(char.gender, locale) },
    { icon: 'birthdate', label: labels.birthdate || 'Data urodzenia',  value: char.birthdate    || '—' },
    { icon: 'cash',      label: labels.cash      || 'Gotówka',         value: formatMoney(char.cash,  state.currency), money: true },
    { icon: 'bank',      label: labels.bank      || 'Bank',            value: formatMoney(char.bank,  state.currency), money: true },
  ];

  if (char.nationality) {
    rows.push({ icon: 'nationality', label: 'Narodowość', value: char.nationality });
  }

  rows.forEach(r => {
    const card = document.createElement('div');
    card.className = 'detail-card' + (r.money ? ' detail-card--money' : '');
    card.innerHTML = `
      <div class="detail-card__ico">${ICONS[r.icon]}</div>
      <div class="detail-card__label">${r.label}</div>
      <div class="detail-card__value">${r.value}</div>`;
    grid.appendChild(card);
  });

  charSec.appendChild(grid);
}

// ─── Locale ────────────────────────────────────────────────
function applyLocale() {
  const l = state.locale;
  if (l.title && titleEl) titleEl.textContent = l.title;
  if (l.buttons) {
    if (l.buttons.select && lblSelect) lblSelect.textContent = l.buttons.select;
    if (l.buttons.create && lblCreate) lblCreate.textContent = l.buttons.create;
  }
}

// ─── Show / Hide ───────────────────────────────────────────
function show(data) {
  state.characters    = data.characters    || [];
  state.activeSlot    = 0;
  state.maxCharacters = data.config.maxCharacters || 2;
  state.currency      = data.config.currency      || 'zł';
  state.locale        = data.config.locale        || {};

  applyLocale();
  renderSlots();
  renderChar();

  requestAnimationFrame(() => app.classList.add('is-visible'));
  fetchNUI('uiReady');
}

function hide() {
  app.classList.remove('is-visible');
}

// ─── Toast ─────────────────────────────────────────────────
function showToast(msg) {
  toast.textContent = msg;
  toast.classList.add('is-showing');
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => toast.classList.remove('is-showing'), 3000);
}

// ─── Button handlers ───────────────────────────────────────
btnSelect.addEventListener('click', () => {
  const char = state.characters[state.activeSlot];
  if (!char) return;
  btnSelect.disabled = true;
  btnCreate.disabled = true;
  fetchNUI('selectCharacter', { citizenid: char.citizenid });
});

btnCreate.addEventListener('click', () => {
  btnSelect.disabled = true;
  btnCreate.disabled = true;
  fetchNUI('createCharacter');
  setTimeout(() => {
    btnSelect.disabled = !state.characters[state.activeSlot];
    btnCreate.disabled = false;
  }, 2000);
});

// ─── NUI message listener ──────────────────────────────────
window.addEventListener('message', e => {
  const d = e.data;
  if (!d || !d.action) return;
  if      (d.action === 'show')      show(d);
  else if (d.action === 'hide')      hide();
  else if (d.action === 'showError') {
    showToast(d.message || 'Wystąpił błąd');
    btnSelect.disabled = !state.characters[state.activeSlot];
    btnCreate.disabled = false;
  }
  else if (d.action === 'previewSwapMask') {
    const mask = document.getElementById('preview-swap-mask');
    if (!mask) return;
    const dur = d.durationMs || 150;
    // Fade in over half duration, then fade out
    mask.style.transitionDuration = (dur / 2) + 'ms';
    mask.classList.add('fade-in');
    setTimeout(() => {
      mask.classList.remove('fade-in');
    }, dur / 2);
  }
});

// ─── Dev preview ───────────────────────────────────────────
if (window.location.protocol === 'file:' || window.location.hostname === 'localhost') {
  setTimeout(() => show({
    characters: [{
      citizenid:   'ABC123',
      firstname:   'Will',
      lastname:    'Phantom',
      gender:      0,
      birthdate:   '1989-04-11',
      cash:        2000,
      bank:        20000,
      nationality: 'PL',
    }],
    config: {
      maxCharacters: 2,
      currency: 'zł',
      fadeInMs: 800,
      locale: {
        title:       'WYBÓR POSTACI',
        emptySlot:   'PUSTY SLOT',
        emptyHint:   'Kliknij <strong>Stwórz nową</strong> aby zacząć',
        labels:      { gender: 'Płeć', birthdate: 'Data urodzenia', cash: 'Gotówka', bank: 'Bank' },
        genderMale:   'Mężczyzna',
        genderFemale: 'Kobieta',
        buttons:     { select: 'PRZEJDŹ DALEJ', create: 'STWÓRZ NOWĄ' },
      },
    },
  }), 400);
}
