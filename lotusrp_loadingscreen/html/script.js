const SEGMENT_COUNT = 36;

function scaleStage() {
    const scaleX = window.innerWidth / 1920;
    const scaleY = window.innerHeight / 1080;
    const scale = Math.max(scaleX, scaleY);
    document.documentElement.style.setProperty('--stage-scale', scale);
}

window.addEventListener('resize', scaleStage);
scaleStage();

const teamMembers = document.getElementById('teamMembers');
const teamDots = document.getElementById('teamDots');
const perPage = LotusRPConfig.teamPerPage;
const teamPages = Math.max(1, Math.ceil(LotusRPConfig.team.length / perPage));
let currentTeamPage = 0;

function renderTeamPage(page) {
    const start = page * perPage;
    const members = LotusRPConfig.team.slice(start, start + perPage);

    teamMembers.innerHTML = members.map(m => `
        <div class="team-member">
            <div class="team-avatar-box">
                <img src="${m.avatar}" alt="${m.nick}" onerror="this.onerror=null;this.src='assets/team/${m.nick.toLowerCase()}.svg'">
            </div>
            <div class="team-role">${m.role}</div>
            <div class="team-nick">${m.nick}</div>
        </div>
    `).join('');

    teamDots.innerHTML = Array.from({ length: teamPages }, (_, i) =>
        `<div class="dot ${i === page ? 'active' : ''}"></div>`
    ).join('');
}

renderTeamPage(0);

if (teamPages > 1) {
    setInterval(() => {
        currentTeamPage = (currentTeamPage + 1) % teamPages;
        renderTeamPage(currentTeamPage);
    }, LotusRPConfig.teamRotationSeconds * 1000);
}

const tabButtons = document.querySelectorAll('.tab-btn');
const panels = document.querySelectorAll('.panel');
const glowLayer = document.querySelector('.tab-glow-layer');

tabButtons.forEach(tab => {
    tab.addEventListener('click', () => {
        const target = tab.dataset.tab;

        tabButtons.forEach(t => t.classList.remove('active'));
        panels.forEach(p => p.classList.remove('active'));

        tab.classList.add('active');
        document.querySelector(`.panel-${target}`).classList.add('active');

        glowLayer.setAttribute('data-for', target);
    });
});

function formatNumber(n) {
    return n.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
}

document.getElementById('statPlayers').textContent = formatNumber(LotusRPConfig.stats.playersOnline);
document.getElementById('statDiscord').textContent = formatNumber(LotusRPConfig.stats.discordMembers);

const tipEl = document.getElementById('funTipText');
let tipIndex = Math.floor(Math.random() * LotusRPConfig.funTips.length);

function rotateTip() {
    tipEl.style.opacity = '0';
    setTimeout(() => {
        tipEl.textContent = LotusRPConfig.funTips[tipIndex];
        tipEl.style.opacity = '1';
        tipIndex = (tipIndex + 1) % LotusRPConfig.funTips.length;
    }, 300);
}

rotateTip();
setInterval(rotateTip, LotusRPConfig.tipRotationSeconds * 1000);

const barsContainer = document.getElementById('loadingBars');
const barsGlow = document.getElementById('loadingBarsGlow');
const percentEl = document.getElementById('loadingPercent');
const percentGlow = document.getElementById('loadingPercentGlow');

for (let i = 0; i < SEGMENT_COUNT; i++) {
    const seg = document.createElement('div');
    seg.className = 'bar-segment';
    barsContainer.appendChild(seg);

    const segGlow = document.createElement('div');
    segGlow.className = 'bar-segment';
    barsGlow.appendChild(segGlow);
}

const segments = barsContainer.querySelectorAll('.bar-segment');
const segmentsGlow = barsGlow.querySelectorAll('.bar-segment');

function setProgress(percent) {
    const clamped = Math.max(0, Math.min(100, percent));
    const text = `${Math.round(clamped)}%`;
    percentEl.textContent = text;
    percentGlow.textContent = text;

    const filledCount = Math.round((clamped / 100) * SEGMENT_COUNT);
    segments.forEach((seg, i) => {
        seg.classList.toggle('filled', i < filledCount);
        segmentsGlow[i].classList.toggle('filled', i < filledCount);
    });
}

let totalToLoad = 0;
let loaded = 0;

window.addEventListener('message', (e) => {
    const data = e.data;
    if (!data || !data.eventName) return;

    switch (data.eventName) {
        case 'startInitFunctionOrder':
        case 'startDataFileEntries':
            totalToLoad = data.count || 0;
            loaded = 0;
            break;
        case 'initFunctionInvoking':
        case 'performMapLoadFunction':
        case 'performMapLoadFunctionOver':
            loaded++;
            if (totalToLoad > 0) {
                setProgress((loaded / totalToLoad) * 100);
            }
            break;
        case 'loadProgress':
            if (typeof data.loadFraction === 'number') {
                setProgress(data.loadFraction * 100);
            }
            break;
    }
});

setProgress(0);
