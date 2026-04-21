console.log('[lotusrp_splash] script.js loaded');

const splash = document.getElementById('splash');
const logoWrap = document.getElementById('logoWrap');
const textWrap = document.getElementById('textWrap');
const welcomeText = document.getElementById('welcomeText');
const serverMain = document.getElementById('serverMain');
const serverShadow = document.getElementById('serverShadow');
const debugMarker = document.getElementById('debugMarker');

let activeTimers = [];

function updateDebug(msg) {
    if (debugMarker) {
        debugMarker.textContent = 'NUI: ' + msg;
    }
    console.log('[lotusrp_splash] ' + msg);
}

updateDebug('script loaded');

function clearTimers() {
    activeTimers.forEach(t => clearTimeout(t));
    activeTimers = [];
}

function show(config) {
    updateDebug('show() called');

    const cfg = config || window.LotusRPSplashDefaults;
    const t = cfg.Timing;

    welcomeText.textContent = cfg.WelcomeText;
    serverMain.textContent = cfg.ServerName;
    serverShadow.textContent = cfg.ServerName;

    clearTimers();
    splash.classList.remove('is-hiding');
    logoWrap.classList.remove('is-showing');
    textWrap.classList.remove('is-showing');

    requestAnimationFrame(() => {
        splash.classList.add('is-visible');
        updateDebug('splash is-visible');
    });

    activeTimers.push(setTimeout(() => {
        logoWrap.classList.add('is-showing');
        updateDebug('logo showing');
    }, t.blackFadeIn + t.logoAppear * 0.2));

    activeTimers.push(setTimeout(() => {
        textWrap.classList.add('is-showing');
        updateDebug('text showing');
    }, t.blackFadeIn + t.logoAppear + t.textAppear * 0.2));
}

function hide() {
    updateDebug('hide() called');
    clearTimers();
    splash.classList.remove('is-visible');
    splash.classList.add('is-hiding');

    setTimeout(() => {
        splash.classList.remove('is-hiding');
        logoWrap.classList.remove('is-showing');
        textWrap.classList.remove('is-showing');
        updateDebug('hidden');
    }, 800);
}

window.addEventListener('message', (e) => {
    const data = e.data;
    if (!data || !data.action) return;

    updateDebug('message: ' + data.action);

    if (data.action === 'show') {
        show(data.config);
    } else if (data.action === 'hide') {
        hide();
    }
});

if (window.location.protocol === 'file:' || window.location.hostname === 'localhost') {
    setTimeout(() => show(), 500);
}
