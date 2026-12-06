/* IOT Hub - tampilan live */
(function () {
  'use strict';

  const state = { firstLoad: true, timer: null, pendingDevices: new Set() };

  const $ = (sel) => document.querySelector(sel);
  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[c]));

  let toastTimer = null;
  function toast(message, isError) {
    const el = $('#toast');
    el.textContent = message;
    el.classList.toggle('error', !!isError);
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2400);
  }

  async function api(url, method, body) {
    const res = await fetch(url, {
      method: method || 'GET',
      headers: body ? { 'Content-Type': 'application/json' } : undefined,
      body: body ? JSON.stringify(body) : undefined,
      cache: 'no-store',
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.message || 'HTTP ' + res.status);
    return data;
  }

  // ---------------- waktu relatif ----------------
  function relativeTime(hms) {
    if (!hms) return '';
    const parts = String(hms).split(':').map(Number);
    if (parts.length < 2 || parts.some((n) => Number.isNaN(n))) return hms;
    const then = new Date();
    then.setHours(parts[0], parts[1], parts[2] || 0, 0);
    let diff = Math.round((Date.now() - then.getTime()) / 1000);
    if (diff < 0) diff += 86400; // data dari kemarin
    if (diff < 5) return 'baru saja';
    if (diff < 60) return diff + ' dtk lalu';
    if (diff < 3600) return Math.floor(diff / 60) + ' mnt lalu';
    return Math.floor(diff / 3600) + ' jam lalu';
  }

  // ---------------- metrik utama ----------------
  function primaryKey(values) {
    const keys = Object.keys(values || {});
    if (!keys.length) return null;
    const preferred = ['temp', 'suhu', 'temperature', 'value', 'nilai', 'hum', 'humidity', 'kelembapan'];
    for (const p of preferred) { if (keys.includes(p)) return p; }
    return keys[0];
  }

  function trendFor(history, key) {
    const nums = (history || [])
      .map((h) => Number(h.values && h.values[key]))
      .filter((n) => !Number.isNaN(n));
    if (nums.length < 2) return { cls: 'flat', symbol: '' };
    const delta = nums[nums.length - 1] - nums[nums.length - 2];
    if (delta > 0.05) return { cls: 'up', symbol: '▲' };
    if (delta < -0.05) return { cls: 'down', symbol: '▼' };
    return { cls: 'flat', symbol: '=' };
  }

  function sparkline(history, key) {
    const points = (history || [])
      .map((h) => Number(h.values && h.values[key]))
      .filter((n) => !Number.isNaN(n));
    if (points.length < 2) return '';
    const w = 200, h = 34, pad = 3;
    const min = Math.min(...points), max = Math.max(...points);
    const range = (max - min) || 1;
    const step = (w - pad * 2) / (points.length - 1);
    const coords = points.map((v, i) => {
      const x = pad + i * step;
      const y = h - pad - ((v - min) / range) * (h - pad * 2);
      return x.toFixed(1) + ',' + y.toFixed(1);
    }).join(' ');
    return `<svg class="spark" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none" role="img" aria-label="riwayat ${esc(key)}">
      <polyline points="${coords}" fill="none" stroke="#131313" stroke-width="2" vector-effect="non-scaling-stroke"/>
    </svg>`;
  }

  // ---------------- render ----------------
  function skeletonCards(target, count) {
    target.innerHTML = Array.from({ length: count }, () => '<div class="skeleton" aria-hidden="true"></div>').join('');
  }

  function renderSensors(sensors) {
    const target = $('#sensorCards');
    if (!sensors.length) {
      target.innerHTML = '<p class="empty">Belum ada data sensor.<br>Kirim data uji di bawah atau dari ESP32.</p>';
      return;
    }
    target.innerHTML = sensors.map((s) => {
      const key = primaryKey(s.values);
      const value = key == null ? '-' : s.values[key];
      const trend = key == null ? { cls: 'flat', symbol: '' } : trendFor(s.history, key);
      const others = Object.entries(s.values || {})
        .filter(([k]) => k !== key)
        .map(([k, v]) => `<span>${esc(k)}: ${esc(v)}</span>`).join('');
      return `<article class="sensor-card" aria-label="${esc(s.name)}">
        <div class="card-top">
          <span class="name">${esc(s.name)}</span>
          <span class="time">${esc(relativeTime(s.time))}</span>
        </div>
        <div class="value-row">
          <span class="big">${esc(value)}<small> ${esc(s.unit || '')}</small></span>
          <span class="trend ${trend.cls}" aria-hidden="true">${trend.symbol}</span>
        </div>
        <div class="others">${others}</div>
        ${sparkline(s.history, key)}
      </article>`;
    }).join('');
  }

  function renderDevices(devices) {
    const target = $('#deviceCards');
    if (!devices.length) {
      target.innerHTML = '<p class="empty">Belum ada perangkat.<br>Tambahkan di <code>config/hub.json</code>.</p>';
      return;
    }
    target.innerHTML = devices.map((d) => {
      const pending = state.pendingDevices.has(d.id);
      return `<div class="device-card">
        <div>
          <div class="name">${esc(d.name)}</div>
          <div class="state ${d.state === 'on' ? 'on' : ''}">${esc(d.state.toUpperCase())} · ${esc(relativeTime(d.time) || '-')}${d.hasUrl ? '' : ' · tanpa URL'}</div>
        </div>
        <button class="switch ${d.state === 'on' ? 'on' : ''} ${pending ? 'pending' : ''}"
          data-device="${esc(d.id)}" aria-label="Nyalakan/matikan ${esc(d.name)}"
          aria-pressed="${d.state === 'on'}" ${pending ? 'disabled' : ''}>
          <span class="knob"></span>
        </button>
      </div>`;
    }).join('');

    target.querySelectorAll('[data-device]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        const id = btn.dataset.device;
        state.pendingDevices.add(id);
        btn.disabled = true;
        btn.classList.add('pending');
        try {
          const res = await api('/api/devices/' + encodeURIComponent(id), 'POST', { state: 'toggle' });
          if (res.device && !res.device.ok) toast('URL perangkat gagal: ' + res.device.message, true);
        } catch (err) {
          toast('Gagal: ' + err.message, true);
        } finally {
          state.pendingDevices.delete(id);
          load();
        }
      });
    });
  }

  function setConnection(ok) {
    const led = $('#connLed');
    const text = $('#connText');
    led.className = 'led' + (ok ? ' on' : '');
    led.style.background = ok ? '' : 'var(--red)';
    text.textContent = ok ? 'terhubung' : 'terputus';
    text.className = 'conn-text ' + (ok ? 'ok' : 'err');
  }

  async function load() {
    if (state.firstLoad) {
      skeletonCards($('#sensorCards'), 3);
      skeletonCards($('#deviceCards'), 2);
    }
    try {
      const data = await api('/api/data');
      setConnection(true);
      renderSensors(data.sensors || []);
      renderDevices(data.devices || []);
      state.firstLoad = false;
    } catch (err) {
      setConnection(false);
      if (state.firstLoad) {
        $('#sensorCards').innerHTML = '<p class="empty">Tidak bisa menghubungi server.</p>';
        $('#deviceCards').innerHTML = '<p class="empty">Tidak bisa menghubungi server.</p>';
        state.firstLoad = false;
      }
    }
  }

  // ---------------- form uji ----------------
  $('#sendTestBtn').addEventListener('click', async () => {
    const id = $('#testSensorId').value.trim() || 'sensor-uji';
    let payload;
    try {
      payload = JSON.parse($('#testJson').value || '{}');
    } catch (err) {
      toast('JSON tidak valid', true);
      return;
    }
    try {
      await api('/api/sensors/' + encodeURIComponent(id), 'POST', payload);
      toast('Data terkirim');
      load();
    } catch (err) {
      toast('Gagal: ' + err.message, true);
    }
  });

  // ---------------- jam ----------------
  function tickClock() {
    const now = new Date();
    $('#clock').textContent = String(now.getHours()).padStart(2, '0') + ':' + String(now.getMinutes()).padStart(2, '0');
  }

  tickClock();
  setInterval(tickClock, 15000);
  load();
  state.timer = setInterval(load, 2000);
})();
