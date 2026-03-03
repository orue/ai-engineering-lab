/* Homelab Dashboard — app.js */

(function () {
    "use strict";

    // --- SVG icons (inline, 20x20) ---
    var ICONS = {
        postgresql: '<svg viewBox="0 0 25.6 25.6" width="20" height="20"><g fill="none" stroke="currentColor" stroke-width="1.4"><path d="M18.983 18.636c.163-1.357.114-1.555 1.124-1.336l.257.023c.777.035 1.793-.125 2.4-.587 1.264-.96.46-2.572-.494-2.502-.953.07-1.395-.107-1.746-.705-.592-1.01.058-3.27.054-5.1-.002-1.03-.143-1.96-.637-2.376-.479-.404-1.31-.186-1.856-.186 0 0 .158-1.097-.187-1.782-.345-.685-.834-1.232-1.554-1.782C15.06 1.244 13.035.958 12.194 1.01c-.666.04-2.233-.07-3.6.738C7.803.943 6.516 1.3 6.086 1.432c-.44.135-1.242.678-1.74 1.56-.332.585-.51 1.18-.55 2.137-.04.932.343 2.82.698 4.12l.059.212c.2.672.396 1.248.678 1.76.327.593.6.855.925 1.037.392.22.688.098 1.09-.06.338-.131.633-.454.854-.782.022-.033.044-.059.064-.068.022-.01.05-.006.093.018.14.087.115.38.088.564-.028.187-.175 1.16-.073 1.755.082.476.518 1.487 1.603 1.775 1.022.272 1.63-.112 1.86-.292.23-.18.45-.46.59-.727 0 0-.007.64.023 1.047.03.41.03 1.4.172 1.92.14.52.35.88.73 1.245.215.205.466.373.776.506.328.14.93.24 1.42.14.42-.084.742-.244 1.062-.582.32-.338.49-.556.66-1.16.261-.918.39-2.103.416-3.2.015-.62-.007-.588.3-.588l.073.003c.39.024.7-.02 1.037-.14.337-.12.715-.354.912-.644.18-.266.355-.712.402-1.09z"/><path d="M17.168 18.46c-.07 1.266-.1 2.457-.286 3.098-.186.642-.377 1.108-.815 1.48"/><path d="M12.84 22.015c.096.53.306 1.06.512 1.32.206.26.7.636 1.432.636.73 0 1.06-.212 1.362-.53.302-.32.502-.838.558-1.306" stroke-width="1.2"/></g></svg>',
        pgadmin: '<svg viewBox="0 0 24 24" width="20" height="20"><path d="M4 5c0-1.1.9-2 2-2h12a2 2 0 012 2v14a2 2 0 01-2 2H6a2 2 0 01-2-2V5z" fill="none" stroke="currentColor" stroke-width="1.4"/><path d="M8 10h8M8 14h5" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/><circle cx="16" cy="14" r="1.5" fill="currentColor"/></svg>',
        mongodb: '<svg viewBox="0 0 24 24" width="20" height="20"><path d="M12 2C9.243 2 7 6.477 7 12s2.243 10 5 10 5-4.477 5-10S14.757 2 12 2z" fill="none" stroke="currentColor" stroke-width="1.4"/><path d="M12 2v20" stroke="currentColor" stroke-width="1.4"/><path d="M11.5 18h1v3h-1z" fill="currentColor" opacity="0.5"/></svg>',
        webserver: '<svg viewBox="0 0 24 24" width="20" height="20"><path d="M12 2L3 7v10l9 5 9-5V7l-9-5z" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round"/><path d="M12 22V12M3 7l9 5 9-5" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linejoin="round"/></svg>',
        python: '<svg viewBox="0 0 24 24" width="20" height="20"><path d="M12 2c-1.7 0-3.2.2-4.3.6C5.4 3.4 5 4.5 5 5.8V8h7v1H4.6C3.2 9 2 10.2 2 12.3c0 2 1.2 3.4 2.6 3.4H7v-2.7c0-1.6 1.4-3 3-3h6c1.3 0 2.3-1.1 2.3-2.3V5.8C18.3 4.2 16.4 2 12 2zm-3.3 2.3a1 1 0 110 2 1 1 0 010-2z" fill="currentColor"/><path d="M12 22c1.7 0 3.2-.2 4.3-.6 2.3-.8 2.7-1.9 2.7-3.2V16h-7v-1h7.4c1.4 0 2.6-1.2 2.6-3.3 0-2-1.2-3.4-2.6-3.4H17v2.7c0 1.6-1.4 3-3 3h-6c-1.3 0-2.3 1.1-2.3 2.3v1.9c0 1.6 1.9 3.8 6.3 3.8zm3.3-2.3a1 1 0 110-2 1 1 0 010 2z" fill="currentColor" opacity="0.6"/></svg>',
        jupyterhub: '<svg viewBox="0 0 24 24" width="20" height="20"><circle cx="12" cy="12" r="10" fill="none" stroke="currentColor" stroke-width="1.4"/><circle cx="12" cy="5" r="1.5" fill="currentColor"/><circle cx="12" cy="19" r="1.5" fill="currentColor"/><circle cx="12" cy="12" r="1.5" fill="currentColor"/><path d="M8 8.5c2.5 1 5.5 1 8 0M8 15.5c2.5-1 5.5-1 8 0" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/></svg>',
        ollama: '<svg viewBox="0 0 24 24" width="20" height="20"><ellipse cx="12" cy="14" rx="8" ry="6" fill="none" stroke="currentColor" stroke-width="1.4"/><ellipse cx="12" cy="10" rx="5" ry="4" fill="none" stroke="currentColor" stroke-width="1.4"/><circle cx="10" cy="10" r="0.8" fill="currentColor"/><circle cx="14" cy="10" r="0.8" fill="currentColor"/><path d="M10.5 12c.8.6 2.2.6 3 0" stroke="currentColor" stroke-width="1" stroke-linecap="round" fill="none"/></svg>'
    };

    // --- Service definitions ---
    var HTTP_SERVICES = [
        { id: "pgadmin",    name: "pgAdmin",        port: 5050,  healthEndpoint: "/api/health/pgadmin" },
        { id: "webserver",  name: "Node.js",        port: 8080,  healthEndpoint: "/api/health/webserver" },
        { id: "python",     name: "Python",         port: 8100,  healthEndpoint: "/api/health/python" },
        { id: "jupyterhub", name: "JupyterHub",     port: 8000,  healthEndpoint: "/api/health/jupyterhub" },
        { id: "ollama",     name: "Ollama",         port: 11434, healthEndpoint: "/api/health/ollama" }
    ];

    var TCP_SERVICES = [
        { id: "postgresql", name: "PostgreSQL", port: 5432 },
        { id: "mongodb",    name: "MongoDB",    port: 27017 }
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
    var healthCounts = { up: 0, down: 0 };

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

        html += '<div class="server-card">' +
            '<span class="server-label">Hostname</span>' +
            '<span class="server-value accent">' + escapeHtml(serverName) + '</span>' +
            '</div>';

        html += '<div class="server-card">' +
            '<span class="server-label">Dashboard</span>' +
            '<span class="server-value">' + escapeHtml(hostname) + '</span>' +
            '<span class="server-detail">Port 8090</span>' +
            '</div>';

        var modeClass = mode === "multi" ? "multi" : "single";
        var modeLabel = mode === "multi" ? "Multi-Server" : "Single Server";
        html += '<div class="server-card">' +
            '<span class="server-label">Architecture</span>' +
            '<span class="mode-badge ' + modeClass + '">' +
            '<span class="status-dot up"></span>' +
            escapeHtml(modeLabel) +
            '</span>' +
            '</div>';

        var totalServices = HTTP_SERVICES.length + TCP_SERVICES.length;
        html += '<div class="server-card">' +
            '<span class="server-label">Services</span>' +
            '<span class="server-value">' + totalServices + ' configured</span>' +
            '</div>';

        html += '</div>';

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
        grid.innerHTML = HTTP_SERVICES.map(function (svc) {
            var host = getServiceHost(svc.id);
            var url = "http://" + host + ":" + svc.port;

            return '<div class="service-card" data-service="' + svc.id + '">' +
                '<div class="card-header">' +
                    '<div class="card-title">' +
                        '<span class="card-icon">' + ICONS[svc.id] + '</span>' +
                        '<h3>' + escapeHtml(svc.name) + '</h3>' +
                    '</div>' +
                    '<span class="status-badge checking">' +
                        '<span class="status-dot checking"></span>' +
                        'Checking...' +
                    '</span>' +
                '</div>' +
                '<a class="card-link" href="' + escapeHtml(url) + '" target="_blank">' + escapeHtml(host + ":" + svc.port) + '</a>' +
                '</div>';
        }).join("");

        var dbGrid = el("databases-grid");
        dbGrid.innerHTML = TCP_SERVICES.map(function (svc) {
            var host = getServiceHost(svc.id);

            return '<div class="service-card tcp" data-service="' + svc.id + '">' +
                '<div class="card-header">' +
                    '<div class="card-title">' +
                        '<span class="card-icon">' + ICONS[svc.id] + '</span>' +
                        '<h3>' + escapeHtml(svc.name) + '</h3>' +
                    '</div>' +
                    '<span class="status-badge tcp">' +
                        '<span class="status-dot tcp"></span>' +
                        'TCP' +
                    '</span>' +
                '</div>' +
                '<span class="card-detail">' + escapeHtml(host) + ':' + svc.port + '</span>' +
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

        healthCounts = { up: 0, down: 0 };
        var pending = 0;

        HTTP_SERVICES.forEach(function (svc) {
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
