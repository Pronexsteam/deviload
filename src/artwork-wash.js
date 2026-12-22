// The cover behind the app, blurred once into a small picture and stretched over the window. Blurring the
// full-size layer in CSS cost a pass over the whole window on every frame the music moved it.
const WIDTH = 240;
/** The blur in CSS pixels as it looks on the window. */
export const WASH_BLUR = 72;

export const washAddress = value => /^url\(("|')?(.+?)\1\)$/.exec(value || "")?.[2] || "";

/** Where a picture is drawn to cover a box from its centre, with [bleed] pixels past every edge. */
export function coverRect(width, height, boxWidth, boxHeight, bleed = 0) {
  const scale = Math.max((boxWidth + bleed * 2) / width, (boxHeight + bleed * 2) / height);
  return {
    x: (boxWidth - width * scale) / 2,
    y: (boxHeight - height * scale) / 2,
    width: width * scale,
    height: height * scale,
  };
}

function paint(canvas, image, host) {
  const box = host.getBoundingClientRect(),
    wide = box.width || globalThis.innerWidth || 1280,
    high = box.height || globalThis.innerHeight || 800,
    context = canvas.getContext("2d");
  canvas.width = WIDTH;
  canvas.height = Math.max(1, Math.round((WIDTH * high) / wide));
  const blur = (WASH_BLUR * WIDTH) / wide,
    at = coverRect(image.naturalWidth, image.naturalHeight, canvas.width, canvas.height, blur * 2);
  context.filter = `blur(${blur.toFixed(2)}px)`;
  context.drawImage(image, at.x, at.y, at.width, at.height);
}

// Crossfade the pictures without animating layout or reading pixels.
export function createArtworkWash(host) {
  let current = null,
    source = "",
    timer = 0;
  function show(node) {
    clearTimeout(timer);
    for (const old of [...host.children]) if (old !== current) old.remove();
    const previous = current;
    current = node;
    if (node) host.append(node);
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
      previous?.remove();
      return;
    }
    node?.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 420, easing: "ease-out" });
    if (previous) {
      previous.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 420, fill: "forwards" });
      timer = setTimeout(() => previous.remove(), 430);
    }
  }
  return {
    update(value) {
      if (value === source) return;
      source = value;
      const address = washAddress(value);
      if (!address) return show(null);
      const image = new Image();
      image.decoding = "async";
      image.referrerPolicy = "no-referrer";
      image.onload = () => {
        // A later song may have asked for its own cover meanwhile.
        if (source !== value) return;
        const canvas = document.createElement("canvas");
        paint(canvas, image, host);
        show(canvas);
      };
      image.src = address;
    },
    dispose() {
      clearTimeout(timer);
      source = "";
      host.remove();
    },
  };
}
