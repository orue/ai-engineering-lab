/* Homelab Dashboard — app.js */

(function () {
    "use strict";

    // --- Service definitions ---
    var SERVICES = [
        { id: "pgadmin",    name: "pgAdmin",        port: 5050,  protocol: "http", healthEndpoint: "/api/health/pgadmin" },
        { id: "webserver",  name: "Web Server",     port: 8080,  protocol: "http", healthEndpoint: "/api/health/webserver" },
        { id: "python",     name: "Python Backend", port: 8100,  protocol: "http", healthEndpoint: "/api/health/python" },
        { id: "jupyterhub", name: "JupyterHub",     port: 8000,  protocol: "http", healthEndpoint: "/api/health/jupyterhub" },
        { id: "ollama",     name: "Ollama",         port: 11434, protocol: "http", healthEndpoint: "/api/health/ollama" },
        { id: "postgresql", name: "PostgreSQL",     port: 5432,  protocol: "tcp",  healthEndpoint: null },
        { id: "mongodb",    name: "MongoDB",        port: 27017, protocol: "tcp",  healthEndpoint: null }
    ];

    // --- Documentation files ---
    var DOCS = [
        { file: "README.md",               label: "README" },
        { file: "LAN-ACCESS.md",           label: "LAN Access" },
        { file: "MULTI-SERVER.md",         label: "Multi-Server" },
        { file: "REMOTE-ACCESS.md",        label: "Remote Access" },
        { file: "CONTAINER-NETWORKING.md", label: "Networking" },
        { file: "PYTHON-BACKEND.md",       label: "Python Backend" },
        { file: "INSTALL-PODMAN.md",       label: "Install Podman" }
    ];

    var config = {};
    var refreshTimer = null;

    // --- Helpers ---

    function el(id) { return document.getElementById(id); }

    function getServiceHost(serviceId) {
        // Try host from config.json, fall back to page hostname
        if (config.hosts && config.hosts[serviceId]) {
            var h = config.hosts[serviceId];
            if (h !== "localhost" && h !== "127.0.0.1") return h;
        }
        return window.location.hostname;
    }

    // --- Config panel ---

    function renderConfig(data) {
        var container = el("config-content");
        var items = [];

        items.push(configItem("Mode", data.deployment_mode || "single"));
        items.push(configItem("Server", data.this_server || "localhost"));

        if (data.servers) {
            data.servers.forEach(function (s) {
                items.push(configItem(s.name, s.ip + " — " + s.stacks));
            });
        }

        container.innerHTML = items.join("");
    }

    function configItem(label, value) {
        return '<div class="config-item">' +
            '<span class="label">' + escapeHtml(label) + '</span>' +
            '<span class="value">' + escapeHtml(value) + '</span>' +
            '</div>';
    }

    // --- Service cards ---

    function renderServiceCards() {
        var grid = el("services-grid");
        grid.innerHTML = SERVICES.map(function (svc) {
            var host = getServiceHost(svc.id);
            var url = svc.protocol === "http"
                ? "http://" + host + ":" + svc.port
                : null;
            var linkHtml = url
                ? '<div class="card-link"><a href="' + escapeHtml(url) + '" target="_blank">' + escapeHtml(url) + '</a></div>'
                : '<div class="card-detail">Port ' + svc.port + '</div>';

            var statusClass = svc.healthEndpoint ? "checking" : "tcp";
            var statusText = svc.healthEndpoint ? "Checking..." : "TCP — check via CLI";

            return '<div class="service-card" data-service="' + svc.id + '">' +
                '<div class="card-header">' +
                    '<h3>' + escapeHtml(svc.name) + '</h3>' +
                    '<span class="status-dot ' + statusClass + '"></span>' +
                '</div>' +
                linkHtml +
                '<div class="card-status-text">' + statusText + '</div>' +
                '</div>';
        }).join("");
    }

    // --- Health checks ---

    function checkHealth() {
        var indicator = el("refresh-indicator");
        indicator.classList.add("fetching");

        var pending = 0;

        SERVICES.forEach(function (svc) {
            if (!svc.healthEndpoint) return;
            pending++;

            var controller = new AbortController();
            var timeout = setTimeout(function () { controller.abort(); }, 5000);

            fetch(svc.healthEndpoint, { signal: controller.signal })
                .then(function (res) {
                    clearTimeout(timeout);
                    setServiceStatus(svc.id, res.ok ? "up" : "down");
                })
                .catch(function () {
                    clearTimeout(timeout);
                    setServiceStatus(svc.id, "down");
                })
                .finally(function () {
                    pending--;
                    if (pending === 0) indicator.classList.remove("fetching");
                });
        });

        if (pending === 0) indicator.classList.remove("fetching");
    }

    function setServiceStatus(serviceId, status) {
        var card = document.querySelector('.service-card[data-service="' + serviceId + '"]');
        if (!card) return;
        var dot = card.querySelector(".status-dot");
        var text = card.querySelector(".card-status-text");
        dot.className = "status-dot " + status;
        text.textContent = status === "up" ? "Healthy" : "Unreachable";
    }

    // --- Docs viewer ---

    function renderDocsTabs() {
        var tabBar = el("docs-tabs");
        tabBar.innerHTML = DOCS.map(function (doc) {
            return '<button data-doc="' + doc.file + '">' + escapeHtml(doc.label) + '</button>';
        }).join("");

        tabBar.addEventListener("click", function (e) {
            if (e.target.tagName !== "BUTTON") return;
            tabBar.querySelectorAll("button").forEach(function (b) { b.classList.remove("active"); });
            e.target.classList.add("active");
            loadDoc(e.target.getAttribute("data-doc"));
        });
    }

    function loadDoc(filename) {
        var viewer = el("docs-content");
        viewer.innerHTML = '<p class="muted">Loading...</p>';

        fetch("/docs/" + filename)
            .then(function (res) {
                if (!res.ok) throw new Error("Not found");
                return res.text();
            })
            .then(function (md) {
                if (typeof marked !== "undefined" && marked.parse) {
                    viewer.innerHTML = marked.parse(md);
                } else {
                    viewer.innerHTML = "<pre>" + escapeHtml(md) + "</pre>";
                }
            })
            .catch(function () {
                viewer.innerHTML = '<p class="muted">Could not load document.</p>';
            });
    }

    // --- Utility ---

    function escapeHtml(str) {
        var div = document.createElement("div");
        div.appendChild(document.createTextNode(str));
        return div.innerHTML;
    }

    // --- Init ---

    function init() {
        renderServiceCards();
        renderDocsTabs();

        // Load config
        fetch("/config.json")
            .then(function (res) { return res.json(); })
            .then(function (data) {
                config = data;
                renderConfig(data);
                // Re-render cards now that we have host info
                renderServiceCards();
                checkHealth();
            })
            .catch(function () {
                el("config-content").innerHTML = '<p class="muted">No configuration found.</p>';
                checkHealth();
            });

        // Auto-refresh health every 30 seconds
        refreshTimer = setInterval(checkHealth, 30000);
    }

    document.addEventListener("DOMContentLoaded", init);
})();
