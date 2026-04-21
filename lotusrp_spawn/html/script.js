const barTop = document.getElementById('barTop');
const barBottom = document.getElementById('barBottom');

function showBars(barHeightPercent, fadeInMs) {
    const height = (barHeightPercent || 8) + 'vh';
    const duration = (fadeInMs || 800) + 'ms';

    document.documentElement.style.setProperty('--bar-height', height);
    document.documentElement.style.setProperty('--fade-duration', duration);

    requestAnimationFrame(() => {
        barTop.classList.add('is-showing');
        barBottom.classList.add('is-showing');
    });
}

function hideBars(fadeOutMs) {
    const duration = (fadeOutMs || 500) + 'ms';
    document.documentElement.style.setProperty('--fade-duration', duration);

    barTop.classList.remove('is-showing');
    barBottom.classList.remove('is-showing');
}

window.addEventListener('message', (e) => {
    const data = e.data;
    if (!data || !data.action) return;

    if (data.action === 'showBars') {
        showBars(data.barHeightPercent, data.fadeInMs);
    } else if (data.action === 'hideBars') {
        hideBars(data.fadeOutMs);
    }
});

if (window.location.protocol === 'file:' || window.location.hostname === 'localhost') {
    setTimeout(() => showBars(8, 800), 500);
}
