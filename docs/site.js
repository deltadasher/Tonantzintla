(() => {
    'use strict';

    const tabs = [...document.querySelectorAll('[data-instrument]')];
    const panelFor = tab => document.getElementById(tab.getAttribute('aria-controls'));

    function selectTab(tab, focus = false) {
        if (!tab || !panelFor(tab)) return;
        tabs.forEach(item => {
            const selected = item === tab;
            item.setAttribute('aria-selected', String(selected));
            item.tabIndex = selected ? 0 : -1;
            const panel = panelFor(item);
            if (panel) panel.hidden = !selected;
        });
        if (focus) tab.focus();
        if (typeof window.CustomEvent === 'function') {
            document.dispatchEvent(new window.CustomEvent('tonantzintla:instrument', { detail: { id: tab.dataset.instrument } }));
        }
    }

    tabs.forEach((tab, index) => {
        tab.addEventListener('click', () => selectTab(tab));
        tab.addEventListener('keydown', event => {
            let next;
            if (event.key === 'ArrowRight' || event.key === 'ArrowDown') next = (index + 1) % tabs.length;
            if (event.key === 'ArrowLeft' || event.key === 'ArrowUp') next = (index + tabs.length - 1) % tabs.length;
            if (event.key === 'Home') next = 0;
            if (event.key === 'End') next = tabs.length - 1;
            if (next === undefined) return;
            event.preventDefault();
            selectTab(tabs[next], true);
        });
    });

    function selectLinkedPanel() {
        const linked = tabs.find(tab => `#${tab.getAttribute('aria-controls')}` === window.location.hash);
        if (linked) selectTab(linked);
    }
    if (tabs.length) {
        selectTab(tabs.find(tab => tab.getAttribute('aria-selected') === 'true') || tabs[0]);
        selectLinkedPanel();
        window.addEventListener('hashchange', selectLinkedPanel);
    }

    const dialog = document.querySelector('#demo-dialog');
    const watchButtons = [...document.querySelectorAll('[data-watch]')];
    if (dialog) {
        const video = dialog.querySelector('video');
        const close = dialog.querySelector('[data-close-demo]');
        let opener;
        watchButtons.forEach(button => button.addEventListener('click', () => {
            if (dialog.open) return;
            if (typeof dialog.showModal !== 'function') {
                const recording = dialog.querySelector('source')?.getAttribute('src');
                if (recording) window.location.assign(recording);
                return;
            }
            opener = button;
            dialog.showModal();
            const playback = video?.play();
            playback?.catch(() => { /* Native playback controls remain available. */ });
        }));
        close?.addEventListener('click', () => dialog.close());
        dialog.addEventListener('close', () => {
            video?.pause();
            if (opener?.isConnected !== false) opener?.focus({preventScroll: true});
        });
        dialog.addEventListener('click', event => {
            if (event.target === dialog) dialog.close();
        });
    }

    const copy = document.querySelector('#copy-install');
    copy?.addEventListener('click', async () => {
        if (copy.disabled) return;
        const code = document.querySelector('#install-commands');
        const status = document.querySelector('#copy-status');
        if (!code || !status) return;
        copy.disabled = true;
        status.textContent = 'Copying commands…';
        try {
            await navigator.clipboard.writeText(code.textContent.trim());
            status.textContent = 'Copied to clipboard.';
        } catch {
            const selection = window.getSelection();
            if (selection) {
                const range = document.createRange();
                range.selectNodeContents(code);
                selection.removeAllRanges();
                selection.addRange(range);
                status.textContent = 'Automatic copy is unavailable. Commands selected; copy them manually.';
            } else {
                status.textContent = 'Automatic copy is unavailable. Select the commands and copy them manually.';
            }
        } finally {
            copy.disabled = false;
        }
    });

    // Quick-copy button in the hero inline install bar
    const heroCopy = document.querySelector('#hero-copy');
    const heroCmd = document.querySelector('#hero-cmd');
    heroCopy?.addEventListener('click', async () => {
        if (!heroCmd || !navigator.clipboard?.writeText) return;
        try {
            await navigator.clipboard.writeText(heroCmd.textContent.replace(/^\$\s*/, '').trim());
            heroCopy.setAttribute('data-copied', 'true');
            heroCopy.setAttribute('aria-label', 'Copied install command');
            window.setTimeout?.(() => {
                heroCopy.removeAttribute('data-copied');
                heroCopy.setAttribute('aria-label', 'Copy install command');
            }, 1800);
        } catch {
            // Fallback silently; full copy block remains below.
        }
    });

    // Live cross-site theme & hero showcase switcher
    const themes = [
        {
            id: 'sand',
            src: 'assets/desktop.webp',
            alt: 'Tonantzintla Sand theme with Parallax orbital wallpaper browser over a golden cosmic nebula',
            caption: 'Sand; Parallax orbital wallpapers',
        },
        {
            id: 'teal',
            src: 'assets/showcase-aurora.webp',
            alt: 'Tonantzintla Teal theme with the Ephemeris orbital lunar calendar and live Aurora shader',
            caption: 'Teal; live shader & Ephemeris orbital calendar',
        },
        {
            id: 'foxglove',
            src: 'assets/showcase-nebula.webp',
            alt: 'Tonantzintla Foxglove theme with the Resonance vinyl media console over a violet nebula',
            caption: 'Foxglove; Resonance vinyl & lyrics deck',
        },
        {
            id: 'rock',
            src: 'assets/showcase-monolith.webp',
            alt: 'Tonantzintla Rock theme with Aperture top bar over a dark 3D obsidian monolith wallpaper',
            caption: 'Rock; obsidian geometry & Aperture bar',
        },
    ];

    const themeButtons = [...document.querySelectorAll('[data-set-theme]')];
    const showcaseImg = document.querySelector('#showcase-img');
    const showcaseCaption = document.querySelector('#showcase-caption');
    const prevBtn = document.querySelector('#showcase-prev');
    const nextBtn = document.querySelector('#showcase-next');
    let currentThemeIdx = 0;

    function applyTheme(id) {
        const idx = themes.findIndex(t => t.id === id);
        if (idx < 0) return;
        currentThemeIdx = idx;
        const theme = themes[idx];
        document.documentElement?.setAttribute('data-theme', theme.id);
        themeButtons.forEach(btn => {
            btn.setAttribute('aria-pressed', String(btn.dataset.setTheme === theme.id));
        });
        if (showcaseImg) {
            showcaseImg.src = theme.src;
            showcaseImg.alt = theme.alt;
        }
        if (showcaseCaption) {
            showcaseCaption.textContent = theme.caption;
        }
        try {
            window.localStorage?.setItem('tonantzintla-site-theme', theme.id);
        } catch {
            // Ignore blocked storage.
        }
    }

    if (themeButtons.length) {
        themeButtons.forEach(btn => {
            btn.addEventListener('click', () => applyTheme(btn.dataset.setTheme));
        });
        prevBtn?.addEventListener('click', () => {
            applyTheme(themes[(currentThemeIdx + themes.length - 1) % themes.length].id);
        });
        nextBtn?.addEventListener('click', () => {
            applyTheme(themes[(currentThemeIdx + 1) % themes.length].id);
        });
        try {
            const saved = window.localStorage?.getItem('tonantzintla-site-theme');
            if (saved && themes.some(t => t.id === saved)) applyTheme(saved);
        } catch {
            // Ignore blocked storage.
        }
    }

    // Optional footer button to replay the click-to-enter opening
    const replayIntro = document.querySelector('#replay-intro');
    replayIntro?.addEventListener('click', () => {
        try {
            window.sessionStorage?.removeItem('tonantzintla-entered-v2');
        } catch {
            // Ignore blocked storage.
        }
        window.location?.assign?.('./');
    });

    // Subtle atmospheric observatory starfield canvas (respects reduced motion)
    const canvas = document.querySelector('#hero-stars');
    const motion = window.matchMedia?.('(prefers-reduced-motion: reduce)');
    if (canvas && typeof canvas.getContext === 'function' && !motion?.matches && typeof window.requestAnimationFrame === 'function') {
        const ctx = canvas.getContext('2d');
        if (ctx) {
            let width = 0;
            let height = 0;
            let rafId = 0;
            const stars = Array.from({length: 54}, () => ({
                x: Math.random(),
                y: Math.random() * 0.78,
                size: Math.random() > 0.65 ? 3 : 2,
                vy: 0.00004 + Math.random() * 0.00008,
                phase: Math.random() * Math.PI * 2,
                speed: 0.008 + Math.random() * 0.014,
            }));

            function resize() {
                const dpr = Math.min(window.devicePixelRatio || 1, 2);
                width = canvas.clientWidth || 1280;
                height = canvas.clientHeight || 720;
                canvas.width = Math.round(width * dpr);
                canvas.height = Math.round(height * dpr);
                ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
            }

            function draw() {
                ctx.clearRect(0, 0, width, height);
                const rgb = (window.getComputedStyle?.(document.documentElement)?.getPropertyValue('--star-rgb') || '233, 184, 114').trim();
                for (const s of stars) {
                    // Subtle gravitational pull toward center-top emblem
                    s.x += (0.5 - s.x) * 0.00008;
                    s.y += s.vy;
                    if (s.y > 0.82) {
                        s.y = -0.02;
                        s.x = Math.random();
                    }
                    s.phase += s.speed;
                    const alpha = 0.14 + 0.38 * (0.5 + 0.5 * Math.sin(s.phase));
                    ctx.fillStyle = `rgba(${rgb}, ${alpha.toFixed(3)})`;
                    ctx.fillRect(Math.round(s.x * width), Math.round(s.y * height), s.size, s.size);
                }
                rafId = window.requestAnimationFrame(draw);
            }

            resize();
            window.addEventListener('resize', resize);
            rafId = window.requestAnimationFrame(draw);
            motion?.addEventListener('change', event => {
                if (event.matches && rafId) {
                    window.cancelAnimationFrame?.(rafId);
                    ctx.clearRect(0, 0, width, height);
                }
            });
        }
    }

    // Content stays visible unless this optional enhancement is available.
    const reveals = [...document.querySelectorAll('[data-reveal]')];
    if (reveals.length && !motion?.matches && 'IntersectionObserver' in window) {
        const observer = new window.IntersectionObserver(entries => {
            entries.forEach(entry => {
                if (!entry.isIntersecting) return;
                entry.target.classList.add('is-visible');
                observer.unobserve(entry.target);
            });
        }, {threshold: 0.08});
        reveals.forEach(element => {
            element.classList.add('reveal-ready');
            observer.observe(element);
        });
        motion?.addEventListener('change', event => {
            if (!event.matches) return;
            observer.disconnect();
            reveals.forEach(element => element.classList.add('is-visible'));
        });
    }
})();
