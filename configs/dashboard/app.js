// Reads catalog.json (the stack catalog) and status.json (what runs on this
// server, written by the lab's scripts). No framework, no network beyond those
// two files; all text goes in through textContent.
(function () {
  "use strict";
  var STATE_LABEL = {
    "running": "● running", "partial": "◐ partly running", "stopped": "○ stopped",
    "failed": "✗ failed", "not-installed": "– not installed",
    "elsewhere": "→ on another server", "planned": "… coming soon",
    "external": "→ external provider" };

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }
  function row(dl, label, node) {
    dl.appendChild(el("dt", null, label));
    var dd = el("dd");
    if (typeof node === "string") dd.textContent = node; else dd.appendChild(node);
    dl.appendChild(dd);
  }
  function gb(mb) { return (mb / 1024).toFixed(1) + " GB"; }
  function get(url) {
    return fetch(url, { cache: "no-store" }).then(function (r) {
      if (!r.ok) throw new Error(url + ": " + r.status);
      return r.json();
    });
  }

  function stateOf(status, key, stack) {
    if (stack.status === "planned") return "planned";
    var s = status.stacks && status.stacks[key];
    return s ? s.state : "not-installed";
  }
  function isInstalled(state) { return state !== "not-installed" && state !== "planned" && state !== "elsewhere" && state !== "external"; }

  function hostFor(status, key) {
    var s = status.stacks && status.stacks[key];
    var h = s && s.host;
    return (!h || h === "localhost" || h === "127.0.0.1") ? location.hostname : h;
  }

  function renderRam(cat, status) {
    var box = document.getElementById("ram");
    var used = 0;
    cat.stacks.forEach(function (st) {
      if (isInstalled(stateOf(status, st.key, st))) used += st.ram_mb;
    });
    var host = status.host_ram_mb || 0;
    var pct = host ? Math.min(100, Math.round(used * 100 / host)) : 0;
    var bar = el("div", "bar" + (pct > 85 ? " bad" : pct > 70 ? " warn" : ""));
    bar.setAttribute("role", "meter");
    bar.setAttribute("aria-valuemin", "0");
    bar.setAttribute("aria-valuemax", String(host));
    bar.setAttribute("aria-valuenow", String(used));
    bar.setAttribute("aria-label", "Estimated RAM of installed stacks");
    var fill = el("span"); fill.style.width = pct + "%"; bar.appendChild(fill);
    box.replaceChildren(bar, el("p", "muted", host
      ? "About " + gb(used) + " of " + gb(host) + " (" + pct + "%) for the stacks installed here. Estimates, not measurements."
      : "About " + gb(used) + " for the stacks installed here (host RAM unknown)."));
  }

  function byKey(cat) { var m = {}; cat.stacks.forEach(function (s) { m[s.key] = s; }); return m; }

  // The first stack not installed, by tier then catalog order; if it needs
  // something that isn't installed, that comes first.
  function nextStack(cat, status) {
    var map = byKey(cat), rank = { minimum: 0, recommended: 1, optional: 2 };
    var cands = cat.stacks.filter(function (s) {
      return s.status === "available" && stateOf(status, s.key, s) === "not-installed";
    });
    cands.sort(function (a, b) { return rank[a.tier] - rank[b.tier]; });
    function firstMissing(s, seen) {
      for (var i = 0; i < s.depends.length; i++) {
        var d = map[s.depends[i]];
        if (d && !seen[d.key] && stateOf(status, d.key, d) === "not-installed") {
          seen[d.key] = true;
          return firstMissing(d, seen);
        }
      }
      return s;
    }
    return cands.length ? firstMissing(cands[0], {}) : null;
  }

  function renderNext(cat, status) {
    var box = document.getElementById("next"), n = nextStack(cat, status);
    if (!n) { box.replaceChildren(el("p", null, "Everything installable here is installed.")); return; }
    var p = el("p");
    p.appendChild(el("strong", null, n.name));
    p.appendChild(document.createTextNode(" — " + n.summary + " (about " + gb(n.ram_mb) + ")"));
    box.replaceChildren(p, el("p", "muted", "Install it from the menu: ./ai-engineering-lab.sh → Install a stack."));
  }

  function card(st, status) {
    var state = stateOf(status, st.key, st);
    var c = el("article", "card");
    var h = el("h4"); h.appendChild(el("span", null, st.name));
    h.appendChild(el("span", "badge " + state, STATE_LABEL[state] || state)); c.appendChild(h);
    c.appendChild(el("p", null, st.summary));
    var dl = el("dl");
    var ports = el("span");
    st.services.forEach(function (sv, i) {
      if (!sv.port) return;
      if (ports.childNodes.length) ports.appendChild(document.createTextNode(", "));
      var url = "http://" + hostFor(status, st.key) + ":" + sv.port;
      if (sv.protocol === "http" && isInstalled(state)) {
        var a = el("a", null, sv.name + " :" + sv.port); a.href = url; ports.appendChild(a);
      } else {
        ports.appendChild(document.createTextNode(sv.name + " :" + sv.port));
      }
    });
    if (ports.childNodes.length) row(dl, "Ports", ports);
    row(dl, "RAM", "≈ " + gb(st.ram_mb));
    row(dl, "Needs", st.depends.length ? st.depends.join(", ") : "nothing");
    var tags = el("span", "tags");
    st.skills.forEach(function (s) { tags.appendChild(el("span", "tag", s)); });
    row(dl, "Skills", tags);
    row(dl, "Cloud", st.cloud_equivalent);
    var doc = el("a", null, "Documentation"); doc.href = st.docs_url; doc.rel = "noopener noreferrer";
    row(dl, "Docs", doc);
    c.appendChild(dl);
    return c;
  }

  function renderCatalog(cat, status) {
    var root = document.getElementById("catalog");
    root.replaceChildren();
    cat.tiers.forEach(function (tier) {
      var inTier = cat.stacks.filter(function (s) { return s.tier === tier.id; });
      if (!inTier.length) return;
      var sec = el("section", null);
      sec.appendChild(el("h2", null, tier.label));
      sec.appendChild(el("p", "muted tier-note", tier.note));
      cat.phases.forEach(function (ph) {
        var inPhase = inTier.filter(function (s) { return s.phase === ph; });
        if (!inPhase.length) return;
        sec.appendChild(el("h3", null, "Phase " + ph));
        var g = el("div", "grid");
        inPhase.forEach(function (s) { g.appendChild(card(s, status)); });
        sec.appendChild(g);
      });
      root.appendChild(sec);
    });
  }

  Promise.all([get("catalog.json"), get("status.json").catch(function () { return null; })])
    .then(function (r) {
      var cat = r[0], status = r[1] || { stacks: {}, host_ram_mb: 0 };
      var meta = document.getElementById("meta");
      meta.textContent = r[1]
        ? "Runtime: " + status.runtime + " · status updated " + status.updated
        : "No status.json yet: states show as not installed.";
      renderRam(cat, status);
      renderNext(cat, status);
      renderCatalog(cat, status);
    })
    .catch(function (e) {
      document.getElementById("meta").textContent = "Couldn't load the catalog: " + e.message;
    });
})();
