const splash       = document.getElementById('splash');
const logoWrap     = document.getElementById('logoWrap');
const textWrap     = document.getElementById('textWrap');
const sep          = document.getElementById('sep');
const welcomeText  = document.getElementById('welcomeText');
const serverMain   = document.getElementById('serverMain');
const serverShadow = document.getElementById('serverShadow');

let activeTimers = [];
function clearTimers(){ activeTimers.forEach(t => clearTimeout(t)); activeTimers = []; }

function buildLetters(text){
  serverMain.innerHTML = '';
  serverShadow.textContent = text;
  [...text].forEach(ch => {
    const s = document.createElement('span');
    s.className = 'splash__letter';
    s.textContent = ch === ' ' ? ' ' : ch;
    serverMain.appendChild(s);
  });
}

function animateLetters(startDelay){
  const letters = [...serverMain.querySelectorAll('.splash__letter')];
  letters.forEach((l, i) => {
    activeTimers.push(setTimeout(() => l.classList.add('in'),
      startDelay + i * 65));
    activeTimers.push(setTimeout(() => {
      l.classList.add('floating');
      l.style.animationDelay = (i * 0.18).toFixed(2) + 's';
    }, startDelay + i * 65 + 480));
  });
}

function show(config){
  const cfg = config || window.LotusRPSplashDefaults || {
    WelcomeText:'WITAJ NA', ServerName:'LOTUSRP',
    Timing:{blackFadeIn:400,logoAppear:600,textAppear:1200,hold:2200,fadeOut:800}
  };
  const t = cfg.Timing;

  welcomeText.textContent = cfg.WelcomeText;
  buildLetters(cfg.ServerName);

  clearTimers();
  splash.classList.remove('is-hiding');
  logoWrap.classList.remove('is-showing');
  textWrap.classList.remove('is-showing');
  sep.classList.remove('is-showing');

  requestAnimationFrame(() => splash.classList.add('is-visible'));

  activeTimers.push(setTimeout(() =>
    logoWrap.classList.add('is-showing'),
    t.blackFadeIn + t.logoAppear * 0.15));

  const textStart = t.blackFadeIn + t.logoAppear + t.textAppear * 0.15;
  activeTimers.push(setTimeout(() =>
    sep.classList.add('is-showing'), textStart - 120));
  activeTimers.push(setTimeout(() => {
    textWrap.classList.add('is-showing');
    animateLetters(160);
  }, textStart));
}

function hide(){
  clearTimers();
  splash.classList.remove('is-visible');
  splash.classList.add('is-hiding');
  setTimeout(() => {
    splash.classList.remove('is-hiding');
    logoWrap.classList.remove('is-showing');
    textWrap.classList.remove('is-showing');
    sep.classList.remove('is-showing');
    serverMain.querySelectorAll('.splash__letter').forEach(l => {
      l.classList.remove('in','floating');
      l.style.animationDelay = '';
    });
  }, 900);
}

window.addEventListener('message', e => {
  const d = e.data;
  if (!d || !d.action) return;
  if (d.action === 'show') show(d.config);
  else if (d.action === 'hide') hide();
});

if (window.location.protocol === 'file:' || window.location.hostname === 'localhost'){
  setTimeout(() => show(), 400);
}