// Devil Music on iPhone follows the system appearance instead of the desktop theme collection: the light
// base theme by day, the dark one at night, chosen before the first paint (theme-init.js has just applied the
// stored desktop theme). mobile.css repaints both in the phone's flat colours; boot.js follows later changes.
(() => {
  const root = document.documentElement;
  const light = matchMedia("(prefers-color-scheme: light)").matches;
  root.dataset.theme = light ? "glass-light" : "ambient";
  delete root.dataset.variant;
  root.style.colorScheme = light ? "light" : "dark";
})();
