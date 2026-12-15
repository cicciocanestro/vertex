(function () {
  "use strict";
  var root = document.documentElement;

  // Language toggle
  var langBtn = document.getElementById("langToggle");
  langBtn.addEventListener("click", function () {
    var next = root.getAttribute("data-lang") === "it" ? "en" : "it";
    root.setAttribute("data-lang", next);
    root.setAttribute("lang", next);
    try { localStorage.setItem("vertex-lang", next); } catch (e) {}
  });

  // Copy-to-clipboard buttons
  document.querySelectorAll(".copy").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var text = btn.getAttribute("data-copy");
      if (!navigator.clipboard) return;
      navigator.clipboard.writeText(text).then(function () {
        btn.classList.add("copied");
        setTimeout(function () { btn.classList.remove("copied"); }, 1600);
      });
    });
  });

  // Fail-closed demo
  var toggle = document.getElementById("tunnelToggle");
  var diagram = document.getElementById("diagram");
  toggle.addEventListener("click", function () {
    var up = toggle.getAttribute("aria-pressed") !== "true";
    toggle.setAttribute("aria-pressed", String(up));
    diagram.setAttribute("data-up", String(up));
  });

  // Light / dark compare slider
  var cmp = document.getElementById("compare");
  if (cmp) {
    var range = cmp.querySelector("input");
    range.addEventListener("input", function () { cmp.style.setProperty("--pos", range.value + "%"); });
  }

  // Reveal on scroll
  var items = document.querySelectorAll(".reveal, .card, .dl, .split");
  if ("IntersectionObserver" in window) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) { e.target.classList.add("in"); io.unobserve(e.target); }
      });
    }, { threshold: 0.12 });
    items.forEach(function (el) { el.classList.add("will-reveal"); io.observe(el); });
  }

  // Latest version from GitHub (falls back to the static value)
  fetch("https://api.github.com/repos/cicciocanestro/vertex/releases/latest")
    .then(function (r) { return r.ok ? r.json() : null; })
    .then(function (data) {
      if (!data || !data.tag_name) return;
      var v = data.tag_name.replace(/^v/, "");
      document.querySelectorAll(".ver").forEach(function (el) { el.textContent = v; });
    })
    .catch(function () {});
})();
