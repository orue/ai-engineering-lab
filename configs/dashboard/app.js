/* Homelab Dashboard — app.js */

(function () {
    "use strict";

    // --- Service definitions ---
    var SERVICES = [
        { id: "postgresql", name: "PostgreSQL",     port: 5432,  protocol: "tcp",  healthEndpoint: null,                    icon: "\uD83D\uDDC4" },
        { id: "pgadmin",    name: "pgAdmin",        port: 5050,  protocol: "http", healthEndpoint: "/api/health/pgadmin",    icon: "\uD83D\uDCCA" },
        { id: "mongodb",    name: "MongoDB",        port: 27017, protocol: "tcp",  healthEndpoint: null,                    icon: "\uD83C\uDF43" },
        { id: "webserver",  name: "Web Server",     port: 8080,  protocol: "http", healthEndpoint: "/api/health/webserver",  icon: "\uD83C\uDF10" },
        { id: "python",     name: "Python",         port: 8100,  protocol: "http", healthEndpoint: "/api/health/python",     icon: "\uD83D\uDC0D" },
        { id: "jupyterhub", name: "JupyterHub",     port: 8000,  protocol: "http", healthEndpoint: "/api/health/jupyterhub", icon: "\uD83D\uDCD3" },
        { id: "ollama",     name: "Ollama",         port: 11434, protocol: "http", healthEndpoint: "/api/health/ollama",     icon: "\uD83E\uDD99" }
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
    var healthCounts = { up: 0, down: 0, unknown: 0 };

    // --- Helpers ---

    function el(id) { return document.getElementById(id); }

    function getServiceHost(serviceId) {
        if (config.hosts && config.hosts[serviceId]) {
            var h = config.hosts[serviceId];
            if (h !== "localhost" && h !== "127.0.0.1") return h;
        }
        return window.location.hostname;
    }

    function escapeHtml(str) {
        var div = document.createElement("div");
        div.appendChild(document.createTextNode(str));
        return div.innerHTML;
    }

    // --- Server panel ---

    function renderServerInfo(data) {
        var container = el("server-content");
        var mode = data.deployment_mode || "single";
        var serverName = data.this_server || "localhost";
        var hostname = window.location.hostname;

        var html = '<div class="server-grid">';

        // Server name
        html += '<div class="server-card">' +
            '<span class="server-label">Hostname</span>' +
            '<span class="server-value accent">' + escapeHtml(serverName) + '</span>' +
            '</div>';

        // Dashboard URL
        html += '<div class="server-card">' +
            '<span class="server-label">Dashboard</span>' +
            '<span class="server-value">' + escapeHtml(hostname) + '</span>' +
            '<span class="server-detail">Port 8090</span>' +
            '</div>';

        // Mode
        var modeClass = mode === "multi" ? "multi" : "single";
        var modeLabel = mode === "multi" ? "Multi-Server" : "Single Server";
        html += '<div class="server-card">' +
            '<span class="server-label">Architecture</span>' +
            '<span class="mode-badge ' + modeClass + '">' +
            '<span class="status-dot up"></span>' +
            escapeHtml(modeLabel) +
            '</span>' +
            '</div>';

        // Service count
        var totalServices = SERVICES.length;
        html += '<div class="server-card">' +
            '<span class="server-label">Services</span>' +
            '<span class="server-value">' + totalServices + ' configured</span>' +
            '</div>';

        html += '</div>';

        // Multi-server nodes
        if (mode === "multi" && data.servers && data.servers.length > 0) {
            html += '<div class="server-nodes">';
            data.servers.forEach(function (s) {
                var isCurrent = s.name === serverName;
                html += '<div class="server-node' + (isCurrent ? ' current' : '') + '">';
                html += '<div class="server-node-header">';
                html += '<span class="server-node-name">' + escapeHtml(s.name) + '</span>';
                if (isCurrent) {
                    html += '<span class="server-node-badge">this machine</span>';
                }
                html += '</div>';
                html += '<div class="server-node-ip">' + escapeHtml(s.ip) + '</div>';
                if (s.stacks) {
                    html += '<div class="server-node-stacks">';
                    s.stacks.split(",").forEach(function (stack) {
                        html += '<span class="stack-chip">' + escapeHtml(stack.trim()) + '</span>';
                    });
                    html += '</div>';
                }
                html += '</div>';
            });
            html += '</div>';
        }

        container.innerHTML = html;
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
                ? '<a class="card-link" href="' + escapeHtml(url) + '" target="_blank">' + escapeHtml(host + ":" + svc.port) + '</a>'
                : '<span class="card-detail">Port ' + svc.port + '</span>';

            var statusClass = svc.healthEndpoint ? "checking" : "tcp";
            var statusText = svc.healthEndpoint ? "Checking..." : "TCP only";

            return '<div class="service-card" data-service="' + svc.id + '">' +
                '<div class="card-header">' +
                    '<h3><span class="card-icon">' + svc.icon + '</span>' + escapeHtml(svc.name) + '</h3>' +
                    '<span class="status-badge ' + statusClass + '">' +
                        '<span class="status-dot ' + statusClass + '"></span>' +
                        statusText +
                    '</span>' +
                '</div>' +
                linkHtml +
                '</div>';
        }).join("");
    }

    // --- Health checks ---

    function updateSummary() {
        var summary = el("service-summary");
        if (!summary) return;
        var parts = [];
        if (healthCounts.up > 0)
            parts.push('<span class="summary-item"><span class="summary-dot up"></span>' + healthCounts.up + ' healthy</span>');
        if (healthCounts.down > 0)
            parts.push('<span class="summary-item"><span class="summary-dot down"></span>' + healthCounts.down + ' down</span>');
        summary.innerHTML = parts.join("");
    }

    function checkHealth() {
        var indicator = el("refresh-indicator");
        indicator.classList.add("fetching");

        healthCounts = { up: 0, down: 0, unknown: 0 };
        var pending = 0;

        SERVICES.forEach(function (svc) {
            if (!svc.healthEndpoint) return;
            pending++;

            var controller = new AbortController();
            var timeout = setTimeout(function () { controller.abort(); }, 5000);

            fetch(svc.healthEndpoint, { signal: controller.signal })
                .then(function (res) {
                    clearTimeout(timeout);
                    var status = res.ok ? "up" : "down";
                    setServiceStatus(svc.id, status);
                    healthCounts[status]++;
                })
                .catch(function () {
                    clearTimeout(timeout);
                    setServiceStatus(svc.id, "down");
                    healthCounts.down++;
                })
                .finally(function () {
                    pending--;
                    if (pending === 0) {
                        indicator.classList.remove("fetching");
                        updateSummary();
                    }
                });
        });

        if (pending === 0) {
            indicator.classList.remove("fetching");
            updateSummary();
        }
    }

    function setServiceStatus(serviceId, status) {
        var card = document.querySelector('.service-card[data-service="' + serviceId + '"]');
        if (!card) return;
        var badge = card.querySelector(".status-badge");
        var dot = badge.querySelector(".status-dot");
        badge.className = "status-badge " + status;
        dot.className = "status-dot " + status;
        badge.childNodes[1].textContent = status === "up" ? "Healthy" : "Unreachable";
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

    // --- Init ---

    function init() {
        renderServiceCards();
        renderDocsTabs();

        fetch("/config.json")
            .then(function (res) { return res.json(); })
            .then(function (data) {
                config = data;
                renderServerInfo(data);
                renderServiceCards();
                checkHealth();
            })
            .catch(function () {
                renderServerInfo({});
                checkHealth();
            });

        refreshTimer = setInterval(checkHealth, 30000);
    }

    document.addEventListener("DOMContentLoaded", init);
})();
