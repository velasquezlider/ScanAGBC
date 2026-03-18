const slides = Array.from(document.querySelectorAll('.slide'));
const prevButton = document.getElementById('prevSlide');
const nextButton = document.getElementById('nextSlide');
const startCapture = document.getElementById('startCapture');
const stopCapture = document.getElementById('stopCapture');
const liveVideo = document.getElementById('liveVideo');
const livePlaceholder = document.getElementById('livePlaceholder');

let activeIndex = 0;
let mediaStream = null;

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
      throw new Error('Caracter no soportado para Code 128 B');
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
  let svg = `<svg viewBox=\"0 0 ${width} ${height}\" xmlns=\"http://www.w3.org/2000/svg\" role=\"img\" aria-label=\"${text}\">`;

  patterns.forEach((pattern) => {
    const parts = pattern.split('').map(Number);
    for (let i = 0; i < parts.length; i += 1) {
      const w = parts[i] * module;
      if (i % 2 === 0) {
        svg += `<rect x=\"${x}\" y=\"0\" width=\"${w}\" height=\"${height}\" fill=\"#111\" />`;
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

function updateSlides(nextIndex) {
  slides[activeIndex].classList.remove('is-active');
  activeIndex = (nextIndex + slides.length) % slides.length;
  slides[activeIndex].classList.add('is-active');
}

prevButton?.addEventListener('click', () => {
  updateSlides(activeIndex - 1);
});

nextButton?.addEventListener('click', () => {
  updateSlides(activeIndex + 1);
});

async function startLiveCapture() {
  if (!navigator.mediaDevices?.getDisplayMedia) {
    alert('El navegador no soporta captura. Usa Chrome o Edge.');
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
    livePlaceholder.style.display = 'none';

    const [track] = mediaStream.getVideoTracks();
    track.addEventListener('ended', () => {
      stopLiveCapture();
    });
  } catch (error) {
    console.error(error);
  }
}

function stopLiveCapture() {
  if (mediaStream) {
    mediaStream.getTracks().forEach((track) => track.stop());
    mediaStream = null;
  }
  liveVideo.srcObject = null;
  livePlaceholder.style.display = 'grid';
}

startCapture?.addEventListener('click', startLiveCapture);
stopCapture?.addEventListener('click', stopLiveCapture);

window.addEventListener('keydown', (event) => {
  if (event.key === 'ArrowRight') {
    updateSlides(activeIndex + 1);
  }
  if (event.key === 'ArrowLeft') {
    updateSlides(activeIndex - 1);
  }
});

renderBarcodes();
