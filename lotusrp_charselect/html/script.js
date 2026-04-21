const app = document.getElementById('app');
const slotsEl = document.getElementById('slots');
const charCard = document.getElementById('charCard');
const charName = document.getElementById('charName');
const charDetails = document.getElementById('charDetails');
const title = document.getElementById('title');
const btnSelect = document.getElementById('btnSelect');
const btnCreate = document.getElementById('btnCreate');
const toast = document.getElementById('toast');

let state = {
    characters: [],
    activeSlot: 0,
    maxCharacters: 2,
    currency: 'zł',
    locale: {},
};

const ICONS = {
    gender: '<svg viewBox="0 0 24 24"><circle cx="12" cy="8" r="4"/><path d="M6 20v-2c0-2.2 2.7-4 6-4s6 1.8 6 4v2"/></svg>',
    birthdate: '<svg viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>',
    cash: '<svg viewBox="0 0 24 24"><rect x="2" y="6" width="20" height="12" rx="2"/><circle cx="12" cy="12" r="3"/></svg>',
    bank: '<svg viewBox="0 0 24 24"><path d="M3 10h18M3 10L12 3l9 7M5 10v10M19 10v10M9 10v10M15 10v10M3 20h18"/></svg>',
};

function fetchNUI(name, data) {
    if (window.location.protocol === 'file:') return Promise.resolve({});
    const resourceName = window.GetParentResourceName ? window.GetParentResourceName() : 'lotusrp_charselect';
    return fetch(`https://${resourceName}/${name}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(data || {}),
    }).then(r => r.json()).catch(() => ({}));
}

function formatMoney(amount, currency) {
    if (typeof amount !== 'number') amount = 0;
    const formatted = amount.toLocaleString('pl-PL').replace(/,/g, ' ');
    return `${formatted} ${currency}`;
}

function formatGender(g, locale) {
    if (g === 1 || g === '1' || g === true) return locale.genderFemale || 'Kobieta';
    return locale.genderMale || 'Mężczyzna';
}

function setActiveSlot(slotIndex) {
    state.activeSlot = slotIndex;
    renderSlots();
    renderCard();
    fetchNUI('changeSlot', { slot: slotIndex });
}

function renderSlots() {
    slotsEl.innerHTML = '';

    for (let i = 0; i < state.maxCharacters; i++) {
        const char = state.characters[i];
        const slot = document.createElement('div');
        slot.className = 'slot';
        if (!char) slot.classList.add('is-empty');
        if (i === state.activeSlot) slot.classList.add('is-active');
        slot.textContent = (i + 1).toString();
        slot.setAttribute('data-slot', i);

        slot.addEventListener('click', () => {
            setActiveSlot(i);
        });

        slotsEl.appendChild(slot);
    }
}

function renderCard() {
    const char = state.characters[state.activeSlot];
    const locale = state.locale;

    if (!char) {
        charCard.classList.add('char-card--empty');
        charCard.classList.remove('char-card--filled');
        charName.textContent = locale.emptySlot || 'PUSTY SLOT';
        charDetails.innerHTML = '';
        btnSelect.disabled = true;
    } else {
        charCard.classList.remove('char-card--empty');
        charCard.classList.add('char-card--filled');

        const fullName = `${char.firstname || ''} ${char.lastname || ''}`.trim() || '—';
        charName.textContent = fullName;

        const labels = locale.labels || {};

        charDetails.innerHTML = [
            buildDetail(ICONS.gender, labels.gender || 'Płeć', formatGender(char.gender, locale)),
            buildDetail(ICONS.birthdate, labels.birthdate || 'Data urodzenia', char.birthdate || '—'),
            buildDetail(ICONS.cash, labels.cash || 'Gotówka', formatMoney(char.cash, state.currency)),
            buildDetail(ICONS.bank, labels.bank || 'Bank', formatMoney(char.bank, state.currency)),
        ].join('');

        btnSelect.disabled = false;
    }

    requestAnimationFrame(() => charCard.classList.add('is-visible'));
}

function buildDetail(iconSvg, label, value) {
    return `
        <div class="detail">
            <div class="detail__icon">${iconSvg}</div>
            <div class="detail__text">
                <div class="detail__label">${label}</div>
                <div class="detail__value">${value}</div>
            </div>
        </div>
    `;
}

function applyLocale() {
    const locale = state.locale;
    if (locale.title) title.textContent = locale.title;
    if (locale.buttons) {
        if (locale.buttons.select) btnSelect.querySelector('span').textContent = locale.buttons.select;
        if (locale.buttons.create) btnCreate.querySelector('span').textContent = locale.buttons.create;
    }
}

function show(data) {
    state.characters = data.characters || [];
    state.activeSlot = 0;
    state.maxCharacters = data.config.maxCharacters || 2;
    state.currency = data.config.currency || 'zł';
    state.locale = data.config.locale || {};

    applyLocale();
    renderSlots();
    renderCard();

    requestAnimationFrame(() => {
        app.classList.add('is-visible');
    });

    fetchNUI('uiReady');
}

function hide() {
    app.classList.remove('is-visible');
    setTimeout(() => {
        charCard.classList.remove('is-visible');
    }, 800);
}

function showToast(message) {
    toast.textContent = message;
    toast.classList.add('is-showing');
    clearTimeout(showToast._timer);
    showToast._timer = setTimeout(() => {
        toast.classList.remove('is-showing');
    }, 3000);
}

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
        btnSelect.disabled = false;
        btnCreate.disabled = false;
    }, 2000);
});

window.addEventListener('message', (e) => {
    const data = e.data;
    if (!data || !data.action) return;

    if (data.action === 'show') {
        show(data);
    } else if (data.action === 'hide') {
        hide();
    } else if (data.action === 'showError') {
        showToast(data.message || 'Wystąpił błąd');
        btnSelect.disabled = state.characters[state.activeSlot] ? false : true;
        btnCreate.disabled = false;
    }
});

if (window.location.protocol === 'file:' || window.location.hostname === 'localhost') {
    setTimeout(() => {
        show({
            characters: [
                {
                    citizenid: 'ABC123',
                    firstname: 'Will',
                    lastname: 'Phantom',
                    gender: 0,
                    birthdate: '1989-04-11',
                    cash: 1600,
                    bank: 19500,
                }
            ],
            config: {
                maxCharacters: 2,
                currency: 'zł',
                fadeInMs: 800,
                locale: {
                    title: 'WYBÓR POSTACI',
                    emptySlot: 'PUSTY SLOT',
                    labels: {
                        gender: 'Płeć',
                        birthdate: 'Data urodzenia',
                        cash: 'Gotówka',
                        bank: 'Bank',
                    },
                    genderMale: 'Mężczyzna',
                    genderFemale: 'Kobieta',
                    buttons: {
                        select: 'WYBIERZ POSTAĆ',
                        create: 'STWÓRZ NOWĄ',
                    },
                }
            }
        });
    }, 300);
}
