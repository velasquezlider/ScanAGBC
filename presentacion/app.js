const slides = Array.from(document.querySelectorAll('.slide'));
const stage = document.querySelector('.stage');
const progressBar = document.getElementById('slideProgress');
const slideCounter = document.getElementById('slideCounter');
const navDots = document.getElementById('navDots');
const prevSlide = document.getElementById('prevSlide');
const nextSlide = document.getElementById('nextSlide');
const startCapture = document.getElementById('startCapture');
const stopCapture = document.getElementById('stopCapture');
const liveVideo = document.getElementById('liveVideo');
const liveMirror = document.getElementById('liveMirror');
const livePlaceholder = document.getElementById('livePlaceholder');
const joinQr = document.getElementById('joinQr');
const joinUrl = document.getElementById('joinUrl');
const syncStatus = document.getElementById('syncStatus');
const params = new URLSearchParams(window.location.search);
const syncEnabled = params.get('sync') !== '0';
const isViewer = params.get('viewer') === '1' && params.get('host') !== '1';
const isHost = params.get('host') === '1';
const roomName = params.get('room') || 'scanagbc';
const clientId = `${Date.now()}-${Math.random().toString(16).slice(2)}`;
const SYNC_POLL_MS = 1200;
const streamMode = (params.get('stream') || 'normal').toLowerCase();
const streamPresets = {
  normal: { pushMs: 280, pullMs: 320, maxWidth: 460, quality: 0.42 },
  lite: { pushMs: 220, pullMs: 240, maxWidth: 320, quality: 0.30 },
};
const selectedStream = streamPresets[streamMode] || streamPresets.normal;
const FRAME_PUSH_MS = selectedStream.pushMs;
const FRAME_PULL_MS = selectedStream.pullMs;
const FRAME_MAX_WIDTH = selectedStream.maxWidth;
const FRAME_QUALITY = selectedStream.quality;
const FRAME_REQUEST_TIMEOUT_MS = 1800;
const USE_MJPEG_STREAM = true;
const rtcEnabled = params.get('rtc') !== '0' && typeof RTCPeerConnection !== 'undefined';
const RTC_POLL_TIMEOUT_MS = 20000;
const RTC_CONFIG = { iceServers: [{ urls: 'stun:stun.l.google.com:19302' }] };
const hostPeerId = `host:${roomName}`;
const selfPeerId = isHost ? hostPeerId : `viewer:${clientId}`;
const mobileMedia = window.matchMedia('(max-width: 980px)');

let activeIndex = 0;
let mediaStream = null;
let syncVersion = 0;
let syncTimer = null;
let syncFailCount = 0;
let pushInFlight = false;
let pendingIndex = null;
let syncStream = null;
let frameVersion = 0;
let framePushTimer = null;
let framePullTimer = null;
let framePushInFlight = false;
let framePullInFlight = false;
let syncPullInFlight = false;
let frameFetchInFlight = false;
let framePendingVersion = 0;
let rtcPollActive = false;
let rtcPollAbort = false;
let viewerPc = null;
let viewerRemoteStream = null;
const hostPeerMap = new Map();
const hostPeerHasTrack = new Map();

const frameCanvas = document.createElement('canvas');
const frameContext = frameCanvas.getContext('2d');
const LOCAL_HOSTS = new Set(['localhost', '127.0.0.1', '::1']);

function buildViewerUrl(hostnameOverride = '') {
  const viewerUrl = new URL(window.location.href);
  if (hostnameOverride) {
    viewerUrl.hostname = hostnameOverride;
  }
  viewerUrl.searchParams.set('room', roomName);
  viewerUrl.searchParams.set('viewer', '1');
  viewerUrl.searchParams.set('stream', 'lite');
  viewerUrl.searchParams.delete('host');
  viewerUrl.searchParams.delete('rtc');
  viewerUrl.searchParams.delete('sync');
  return viewerUrl.toString();
}

function paintJoinQr(viewerUrl) {
  if (!joinQr) return;
  if (joinUrl) {
    joinUrl.href = viewerUrl;
    joinUrl.textContent = viewerUrl;
  }
  const qrApi = new URL('https://api.qrserver.com/v1/create-qr-code/');
  qrApi.searchParams.set('size', '300x300');
  qrApi.searchParams.set('margin', '8');
  qrApi.searchParams.set('format', 'png');
  qrApi.searchParams.set('data', viewerUrl);
  joinQr.src = qrApi.toString();
}

async function renderJoinQr() {
  if (!joinQr) return;
  const currentHost = window.location.hostname || '';
  paintJoinQr(buildViewerUrl());

  if (!LOCAL_HOSTS.has(currentHost)) return;
  try {
    const response = await fetch('/server/info', { cache: 'no-store' });
    if (!response.ok) return;
    const info = await response.json();
    const lanIp = String(info?.lanIp || '').trim();
    if (!lanIp || lanIp.startsWith('127.')) return;
    paintJoinQr(buildViewerUrl(lanIp));
  } catch (_) {
    // Keep localhost URL if server info is unavailable.
  }
}

function applyViewerLayoutMode() {
  const isMobileViewer = isViewer && mobileMedia.matches;
  document.body.classList.toggle('is-viewer', isViewer);
  document.body.classList.toggle('is-viewer-mobile', isMobileViewer);
}

function canvasToBlob(canvas, quality = FRAME_QUALITY) {
  return new Promise((resolve) => {
    canvas.toBlob((blob) => resolve(blob), 'image/jpeg', quality);
  });
}

async function fetchWithTimeout(url, options = {}, timeoutMs = FRAME_REQUEST_TIMEOUT_MS) {
  const controller = new AbortController();
  const timer = window.setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, {
      ...options,
      signal: controller.signal,
    });
  } finally {
    window.clearTimeout(timer);
  }
}

async function sendRtcSignal(to, message) {
  if (!rtcEnabled) return;
  try {
    await fetchWithTimeout('/rtc/send', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        to,
        from: selfPeerId,
        room: roomName,
        message,
      }),
    }, 5000);
  } catch (_) {
    // Ignore transient signaling errors.
  }
}

function attachRemoteStream(stream) {
  if (!liveVideo) return;
  setMirrorMode(false);
  liveVideo.srcObject = stream;
  liveVideo.play?.().catch(() => {});
  if (livePlaceholder) {
    livePlaceholder.style.display = 'none';
  }
}

function createHostPeer(viewerId) {
  let pc = hostPeerMap.get(viewerId);
  if (pc) return pc;
  pc = new RTCPeerConnection(RTC_CONFIG);
  hostPeerMap.set(viewerId, pc);
  hostPeerHasTrack.set(viewerId, false);
  pc.onicecandidate = (event) => {
    if (event.candidate) {
      void sendRtcSignal(viewerId, { type: 'candidate', candidate: event.candidate });
    }
  };
  pc.onconnectionstatechange = () => {
    const state = pc.connectionState;
    if (state === 'failed' || state === 'closed' || state === 'disconnected') {
      hostPeerMap.delete(viewerId);
      hostPeerHasTrack.delete(viewerId);
      try { pc.close(); } catch (_) {}
    }
  };
  return pc;
}

async function renegotiateHostPeer(viewerId, pc) {
  if (!pc || pc.signalingState !== 'stable') return;
  try {
    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await sendRtcSignal(viewerId, { type: 'offer', sdp: pc.localDescription });
  } catch (_) {
    // Ignore renegotiation errors.
  }
}

async function ensureHostTracksAndMaybeRenegotiate(viewerId, pc, forceRenegotiate = false) {
  if (!pc || !mediaStream) return;
  let hasTrack = hostPeerHasTrack.get(viewerId) || false;
  if (!hasTrack) {
    mediaStream.getTracks().forEach((track) => {
      pc.addTrack(track, mediaStream);
    });
    hostPeerHasTrack.set(viewerId, true);
    hasTrack = true;
    forceRenegotiate = true;
  }
  if (hasTrack && forceRenegotiate) {
    await renegotiateHostPeer(viewerId, pc);
  }
}

function createViewerPeer() {
  if (viewerPc) return viewerPc;
  const pc = new RTCPeerConnection(RTC_CONFIG);
  viewerPc = pc;
  viewerRemoteStream = new MediaStream();
  attachRemoteStream(viewerRemoteStream);
  pc.ontrack = (event) => {
    event.streams[0]?.getTracks().forEach((track) => {
      if (!viewerRemoteStream.getTracks().find((t) => t.id === track.id)) {
        viewerRemoteStream.addTrack(track);
      }
    });
    attachRemoteStream(viewerRemoteStream);
  };
  pc.onicecandidate = (event) => {
    if (event.candidate) {
      void sendRtcSignal(hostPeerId, { type: 'candidate', candidate: event.candidate });
    }
  };
  return pc;
}

async function startViewerOffer() {
  if (!rtcEnabled || isHost) return;
  const pc = createViewerPeer();
  if (pc.signalingState !== 'stable') return;
  try {
    const offer = await pc.createOffer({ offerToReceiveVideo: true, offerToReceiveAudio: false });
    await pc.setLocalDescription(offer);
    await sendRtcSignal(hostPeerId, { type: 'offer', sdp: pc.localDescription });
  } catch (_) {
    // Ignore offer errors; polling loop will retry.
  }
}

async function handleRtcMessage(from, message) {
  if (!message || typeof message !== 'object') return;
  const type = message.type;
  if (isHost) {
    if (type === 'offer') {
      const pc = createHostPeer(from);
      try {
        await pc.setRemoteDescription(new RTCSessionDescription(message.sdp));
        await ensureHostTracksAndMaybeRenegotiate(from, pc, false);
        const answer = await pc.createAnswer();
        await pc.setLocalDescription(answer);
        await sendRtcSignal(from, { type: 'answer', sdp: pc.localDescription });
      } catch (_) {}
      return;
    }
    if (type === 'answer') {
      const pc = hostPeerMap.get(from);
      if (!pc) return;
      try {
        await pc.setRemoteDescription(new RTCSessionDescription(message.sdp));
      } catch (_) {}
      return;
    }
    if (type === 'candidate') {
      const pc = hostPeerMap.get(from) || createHostPeer(from);
      try {
        await pc.addIceCandidate(new RTCIceCandidate(message.candidate));
      } catch (_) {}
    }
    return;
  }

  const pc = createViewerPeer();
  if (type === 'offer') {
    try {
      await pc.setRemoteDescription(new RTCSessionDescription(message.sdp));
      const answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      await sendRtcSignal(hostPeerId, { type: 'answer', sdp: pc.localDescription });
    } catch (_) {}
    return;
  }
  if (type === 'answer') {
    try {
      await pc.setRemoteDescription(new RTCSessionDescription(message.sdp));
    } catch (_) {}
    return;
  }
  if (type === 'candidate') {
    try {
      await pc.addIceCandidate(new RTCIceCandidate(message.candidate));
    } catch (_) {}
  }
}

async function pollRtcLoop() {
  if (!rtcEnabled || rtcPollActive) return;
  rtcPollActive = true;
  rtcPollAbort = false;
  while (!rtcPollAbort) {
    try {
      const response = await fetchWithTimeout(
        `/rtc/poll?peer=${encodeURIComponent(selfPeerId)}&timeout=${RTC_POLL_TIMEOUT_MS}`,
        { cache: 'no-store' },
        RTC_POLL_TIMEOUT_MS + 4000,
      );
      if (response.ok) {
        const data = await response.json();
        const messages = Array.isArray(data?.messages) ? data.messages : [];
        for (const envelope of messages) {
          if (envelope?.room && envelope.room !== roomName) continue;
          await handleRtcMessage(String(envelope?.from || ''), envelope?.message || {});
        }
      }
    } catch (_) {
      await new Promise((resolve) => setTimeout(resolve, 1200));
    }
  }
  rtcPollActive = false;
}

if (stage && slides[activeIndex]?.classList.contains('slide--no-watermark')) {
  stage.classList.add('stage--no-watermark');
}

applyViewerLayoutMode();
mobileMedia.addEventListener('change', applyViewerLayoutMode);

function updateProgress() {
  if (!progressBar) return;
  const total = slides.length || 1;
  const value = ((activeIndex + 1) / total) * 100;
  progressBar.style.width = `${value}%`;
}

function updateCounter() {
  if (!slideCounter) return;
  slideCounter.textContent = `${activeIndex + 1}/${slides.length}`;
}

function updateDots() {
  if (!navDots) return;
  const buttons = Array.from(navDots.querySelectorAll('button'));
  buttons.forEach((button, index) => {
    const isActive = index === activeIndex;
    button.classList.toggle('is-active', isActive);
    button.setAttribute('aria-selected', String(isActive));
    button.tabIndex = isActive ? 0 : -1;
  });
}

const CODE128_PATTERNS = [
  '212222', '222122', '222221', '121223', '121322', '131222', '122213',
  '122312', '132212', '221213', '221312', '231212', '112232', '122132',
  '122231', '113222', '123122', '123221', '223211', '221132', '221231',
  '213212', '223112', '312131', '311222', '321122', '321221', '312212',
  '322112', '322211', '212123', '212321', '232121', '111323', '131123',
  '131321', '112313', '132113', '132311', '211313', '231113', '231311',
  '112133', '112331', '132131', '113123', '113321', '133121', '313121',
  '211331', '231131', '213113', '213311', '213131', '311123', '311321',
  '331121', '312113', '312311', '332111', '314111', '221411', '431111',
  '111224', '111422', '121124', '121421', '141122', '141221', '112214',
  '112412', '122114', '122411', '142112', '142211', '241211', '221114',
  '413111', '241112', '134111', '111242', '121142', '121241', '114212',
  '124112', '124211', '411212', '421112', '421211', '212141', '214121',
  '412121', '111143', '111341', '131141', '114113', '114311', '411113',
  '411311', '113141', '114131', '311141', '411131', '211412', '211214',
  '211232', '2331112',
];

function encodeCode128B(text) {
  const startCode = 104;
  const codes = [startCode];
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i) - 32;
    if (code < 0 || code > 95) {
      throw new Error('Carácter no soportado para Code 128 B');
    }
    codes.push(code);
  }
  let checksum = startCode;
  for (let i = 1; i < codes.length; i += 1) {
    checksum += codes[i] * i;
  }
  codes.push(checksum % 103);
  codes.push(106);
  return codes;
}

function buildBarcodeSvg(text) {
  const codes = encodeCode128B(text);
  const quiet = 10;
  const module = 4;
  let widthModules = quiet * 2;
  const patterns = codes.map((code) => CODE128_PATTERNS[code]);
  patterns.forEach((pattern) => {
    widthModules += pattern.split('').reduce((sum, n) => sum + Number(n), 0);
  });

  const width = widthModules * module;
  const height = 150;
  let x = quiet * module;
  let svg = `<svg viewBox="0 0 ${width} ${height}" xmlns="http://www.w3.org/2000/svg" role="img" aria-label="${text}">`;

  patterns.forEach((pattern) => {
    const parts = pattern.split('').map(Number);
    for (let i = 0; i < parts.length; i += 1) {
      const w = parts[i] * module;
      if (i % 2 === 0) {
        svg += `<rect x="${x}" y="0" width="${w}" height="${height}" fill="#111" />`;
      }
      x += w;
    }
  });

  svg += '</svg>';
  return svg;
}

function renderBarcodes() {
  document.querySelectorAll('.barcode-bars[data-barcode]').forEach((el) => {
    const value = el.getAttribute('data-barcode');
    if (!value) return;
    try {
      el.innerHTML = buildBarcodeSvg(value);
    } catch (error) {
      console.error(error);
    }
  });
}

function renderDots() {
  if (!navDots) return;
  navDots.innerHTML = '';
  slides.forEach((slide, index) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'nav__dot';
    button.setAttribute('role', 'tab');
    button.setAttribute('aria-label', `Ir a la diapositiva ${index + 1}`);
    if (!isViewer) {
      button.addEventListener('click', () => updateSlides(index));
    }
    navDots.appendChild(button);
  });
}

function updateSlides(nextIndex, options = {}) {
  const { broadcast = true } = options;
  slides[activeIndex].classList.remove('is-active');
  activeIndex = (nextIndex + slides.length) % slides.length;
  slides[activeIndex].classList.add('is-active');
  if (stage) {
    stage.classList.toggle('stage--no-watermark', slides[activeIndex].classList.contains('slide--no-watermark'));
  }
  updateProgress();
  updateCounter();
  updateDots();
  if (broadcast && syncEnabled && !isViewer) {
    queueSyncState(activeIndex);
  }
}

function setMirrorMode(remote) {
  if (remote) {
    if (liveVideo) liveVideo.style.display = 'none';
    if (liveMirror) liveMirror.style.display = 'block';
  } else {
    if (liveMirror) liveMirror.style.display = 'none';
    if (liveVideo) liveVideo.style.display = 'block';
  }
}

function setSyncStatus(mode, detail = '') {
  if (!syncStatus) return;
  syncStatus.classList.remove('is-ok', 'is-offline');
  if (!syncEnabled) {
    syncStatus.textContent = 'SYNC OFF';
    return;
  }
  const role = isViewer ? 'VIEW' : 'HOST';
  if (mode === 'ok') {
    syncStatus.classList.add('is-ok');
    syncStatus.textContent = `${role} SYNC OK`;
    return;
  }
  if (mode === 'offline') {
    syncStatus.classList.add('is-offline');
    syncStatus.textContent = detail ? `${role} ${detail}` : `${role} SIN CONEXION`;
    return;
  }
  syncStatus.textContent = `${role} SYNC...`;
}

function applyRemoteState(data) {
  const remoteVersion = Number(data?.version || 0);
  const remoteIndex = Number(data?.index || 0);
  const remoteSource = String(data?.source || '');
  if (remoteVersion <= syncVersion) return;
  syncVersion = remoteVersion;
  if (!Number.isFinite(remoteIndex)) return;
  if (remoteSource === clientId) return;
  if (remoteIndex === activeIndex) return;
  updateSlides(remoteIndex, { broadcast: false });
}

function queueSyncState(index) {
  pendingIndex = index;
  if (pushInFlight) return;
  void flushSyncQueue();
}

async function flushSyncQueue() {
  if (pushInFlight) return;
  while (pendingIndex !== null) {
    const index = pendingIndex;
    pendingIndex = null;
    pushInFlight = true;
  try {
    const response = await fetch('/sync/update', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        room: roomName,
        index,
        source: clientId,
      }),
    });
    if (!response.ok) throw new Error(`sync update ${response.status}`);
    const data = await response.json();
    syncVersion = Math.max(syncVersion, Number(data?.version || 0));
    syncFailCount = 0;
    setSyncStatus('ok');
  } catch (_) {
    syncFailCount += 1;
    if (syncFailCount >= 2) setSyncStatus('offline');
  } finally {
    pushInFlight = false;
    }
  }
}

async function pullSyncState() {
  if (syncPullInFlight) return;
  syncPullInFlight = true;
  try {
    const response = await fetch(`/sync/state?room=${encodeURIComponent(roomName)}&t=${Date.now()}`, {
      cache: 'no-store',
    });
    if (!response.ok) throw new Error(`sync state ${response.status}`);
    const data = await response.json();
    syncFailCount = 0;
    setSyncStatus('ok');
    applyRemoteState(data);
  } catch (_) {
    syncFailCount += 1;
    if (syncFailCount >= 2) {
      setSyncStatus('offline');
    }
  } finally {
    syncPullInFlight = false;
  }
}

function connectSyncStream() {
  if (!syncEnabled || typeof EventSource === 'undefined') return;
  if (syncStream) {
    syncStream.close();
  }
  syncStream = new EventSource(`/sync/stream?room=${encodeURIComponent(roomName)}`);
  syncStream.onmessage = (event) => {
    try {
      const data = JSON.parse(event.data);
      syncFailCount = 0;
      setSyncStatus('ok');
      applyRemoteState(data);
    } catch (_) {
      // Ignore malformed stream packets.
    }
  };
  syncStream.onerror = () => {
    syncFailCount += 1;
    if (syncFailCount >= 2) setSyncStatus('offline');
  };
}

async function startSync() {
  if (!syncEnabled) {
    setSyncStatus('idle');
    return;
  }
  setSyncStatus('idle');
  connectSyncStream();
  await pullSyncState();
  queueSyncState(activeIndex);
  syncTimer = window.setInterval(() => {
    void pullSyncState();
  }, SYNC_POLL_MS);
  if (rtcEnabled) {
    void pollRtcLoop();
    if (!isHost) {
      void startViewerOffer();
      window.setInterval(() => {
        const hasRemote = !!(viewerRemoteStream && viewerRemoteStream.getTracks().length);
        if (!hasRemote) {
          void startViewerOffer();
        }
      }, 5000);
    }
  }
}

async function pushFrameSnapshot() {
  if (!syncEnabled || !mediaStream || !liveVideo || !frameContext) return;
  if (framePushInFlight) return;
  if (liveVideo.readyState < 2) return;
  framePushInFlight = true;
  try {
    const sourceWidth = liveVideo.videoWidth || 540;
    const sourceHeight = liveVideo.videoHeight || 960;
    const scale = Math.min(1, FRAME_MAX_WIDTH / sourceWidth);
    const width = Math.max(240, Math.round(sourceWidth * scale));
    const height = Math.max(360, Math.round(sourceHeight * scale));
    frameCanvas.width = width;
    frameCanvas.height = height;
    frameContext.drawImage(liveVideo, 0, 0, width, height);
    const blob = await canvasToBlob(frameCanvas, 0.42);
    if (!blob || blob.size === 0) return;
    const response = await fetchWithTimeout(
      `/sync/frame?room=${encodeURIComponent(roomName)}&source=${encodeURIComponent(clientId)}`,
      {
      method: 'POST',
      headers: { 'Content-Type': 'image/jpeg' },
      body: blob,
      },
    );
    if (!response.ok) return;
  } catch (_) {
    // Keep local capture even if frame sync fails.
  } finally {
    framePushInFlight = false;
  }
}

async function fetchFrameImage() {
  if (!liveMirror || frameFetchInFlight) return;
  if (framePendingVersion <= frameVersion) return;
  frameFetchInFlight = true;
  try {
    const targetVersion = framePendingVersion;
    const src = `/sync/frame?room=${encodeURIComponent(roomName)}&raw=1&v=${targetVersion}&t=${Date.now()}`;
    setMirrorMode(true);
    liveMirror.src = src;
    frameVersion = targetVersion;
    livePlaceholder.style.display = 'none';
  } catch (_) {
    // Ignore transient frame fetch failures.
  } finally {
    frameFetchInFlight = false;
  }
}

async function pullFrameSnapshot() {
  if (!syncEnabled || !liveMirror) return;
  if (mediaStream) return;
  if (framePullInFlight) return;
  framePullInFlight = true;
  try {
    const response = await fetchWithTimeout(`/sync/frame?room=${encodeURIComponent(roomName)}&meta=1&t=${Date.now()}`, {
      cache: 'no-store',
    });
    if (!response.ok) return;
    const data = await response.json();
    const version = Number(data?.version || 0);
    if (!Number.isFinite(version) || version <= 0) {
      if (!mediaStream) {
        setMirrorMode(false);
        livePlaceholder.style.display = 'grid';
      }
      return;
    }
    if (version <= frameVersion) return;
    framePendingVersion = version;
    await fetchFrameImage();
  } catch (_) {
    // Ignore transient network issues.
  } finally {
    framePullInFlight = false;
  }
}

function startFrameSync() {
  if (!syncEnabled) return;
  if (!isViewer) return;
  if (rtcEnabled) return;
  if (USE_MJPEG_STREAM && isViewer && !mediaStream) {
    setMirrorMode(true);
    if (liveMirror) {
      liveMirror.src = `/sync/frame/stream?room=${encodeURIComponent(roomName)}&t=${Date.now()}`;
    }
    if (livePlaceholder) {
      livePlaceholder.style.display = 'none';
    }
    return;
  }
  if (framePullTimer) window.clearInterval(framePullTimer);
  framePullTimer = window.setInterval(() => {
    void pullFrameSnapshot();
  }, FRAME_PULL_MS);
}

function stopFramePush() {
  if (framePushTimer) {
    window.clearInterval(framePushTimer);
    framePushTimer = null;
  }
}

async function startLiveCapture() {
  if (!navigator.mediaDevices?.getDisplayMedia) {
    livePlaceholder.innerHTML = '<p>Captura no disponible</p><span>Usa Chrome o Edge y permite el acceso.</span>';
    return;
  }

  try {
    mediaStream = await navigator.mediaDevices.getDisplayMedia({
      video: {
        frameRate: 30,
        width: { ideal: 1080 },
        height: { ideal: 1920 },
      },
      audio: false,
    });

    liveVideo.srcObject = mediaStream;
    setMirrorMode(false);
    livePlaceholder.style.display = 'none';
    liveVideo.play?.().catch(() => {});
    stopFramePush();
    if (!rtcEnabled) {
      framePushTimer = window.setInterval(() => {
        void pushFrameSnapshot();
      }, FRAME_PUSH_MS);
      void pushFrameSnapshot();
    } else if (isHost) {
      for (const [viewerId, pc] of hostPeerMap.entries()) {
        await ensureHostTracksAndMaybeRenegotiate(viewerId, pc, true);
      }
    }

    const [track] = mediaStream.getVideoTracks();
    track.addEventListener('ended', () => {
      stopLiveCapture();
    });
  } catch (error) {
    console.error(error);
    livePlaceholder.innerHTML = '<p>Captura cancelada</p><span>Permite el acceso o intenta nuevamente.</span>';
    livePlaceholder.style.display = 'grid';
  }
}

function stopLiveCapture() {
  stopFramePush();
  if (mediaStream) {
    mediaStream.getTracks().forEach((track) => track.stop());
    mediaStream = null;
  }
  liveVideo.srcObject = null;
  if (liveMirror) {
    if (!rtcEnabled && USE_MJPEG_STREAM && isViewer) {
      liveMirror.src = `/sync/frame/stream?room=${encodeURIComponent(roomName)}&t=${Date.now()}`;
    } else {
      liveMirror.src = '';
    }
  }
  setMirrorMode(!rtcEnabled && USE_MJPEG_STREAM && isViewer);
  livePlaceholder.style.display = (!rtcEnabled && USE_MJPEG_STREAM && isViewer) ? 'none' : 'grid';
}

prevSlide?.addEventListener('click', () => {
  if (isViewer) return;
  updateSlides(activeIndex - 1);
});
nextSlide?.addEventListener('click', () => {
  if (isViewer) return;
  updateSlides(activeIndex + 1);
});
startCapture?.addEventListener('click', startLiveCapture);
stopCapture?.addEventListener('click', stopLiveCapture);

window.addEventListener('keydown', (event) => {
  if (isViewer) {
    return;
  }
  const key = event.key;
  const goNext = key === 'ArrowRight' || key === 'ArrowDown' || key === 'PageDown' || key === ' ' || key === 'Spacebar' || key === 'Enter';
  const goPrev = key === 'ArrowLeft' || key === 'ArrowUp' || key === 'PageUp' || key === 'Backspace';
  if (goNext) {
    event.preventDefault();
    updateSlides(activeIndex + 1);
    return;
  }
  if (goPrev) {
    event.preventDefault();
    updateSlides(activeIndex - 1);
  }
});

renderBarcodes();
void renderJoinQr();
renderDots();
updateProgress();
updateCounter();
updateDots();
setSyncStatus('idle');
void startSync();
startFrameSync();

window.addEventListener('beforeunload', () => {
  rtcPollAbort = true;
  if (syncTimer) {
    window.clearInterval(syncTimer);
  }
  if (framePullTimer) {
    window.clearInterval(framePullTimer);
  }
  stopFramePush();
  if (syncStream) {
    syncStream.close();
  }
  if (viewerPc) {
    try { viewerPc.close(); } catch (_) {}
  }
  for (const [, pc] of hostPeerMap.entries()) {
    try { pc.close(); } catch (_) {}
  }
});
