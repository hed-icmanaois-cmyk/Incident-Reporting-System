// Runs before the page paints so there is no light/dark flash.
// Kept as a separate file (not inline in index.html) so the Content-Security-Policy can forbid inline scripts.
(function () {
  var saved = null;
  try { saved = localStorage.getItem("irs-theme"); } catch (e) {}
  var prefersDark = window.matchMedia("(prefers-color-scheme: dark)").matches;
  document.documentElement.dataset.theme = saved || (prefersDark ? "dark" : "light");
})();
