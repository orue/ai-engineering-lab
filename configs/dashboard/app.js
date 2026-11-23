/* Homelab Dashboard — app.js */

(function () {
    "use strict";

    // --- SVG icons (recognizable product logos, 20x20) ---
    var ICONS = {
        // PostgreSQL — elephant head (Slonik)
        postgresql: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none"><path d="M17.5 14.2c.2-1 .7-1.3 1.3-1.3.5 0 .9.2 1.1.5.3.5.1 1.2-.3 1.6-.4.4-1 .5-1.5.4l-.3-.1c-.2.8-.5 1.8-.8 2.5-.4.8-.9 1.3-1.6 1.5-.5.2-1 .1-1.3-.1" stroke="currentColor" stroke-width="1.3"/><path d="M6.2 18.5c.4.5 1.2.7 2 .5.8-.2 1.4-.8 1.7-1.6.2-.6.3-1.5.3-2.5" stroke="currentColor" stroke-width="1.3"/><path d="M15.8 3.5C14.5 2.5 13 2 11.5 2 9 2 7 3 5.8 4.8 4.8 6.3 4.5 8.2 5 10c.4 1.5.9 2.7 1.6 3.5.5.6 1 .8 1.5.6.4-.2.7-.6.9-1" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/><path d="M9 13c0 .8.1 1.8.3 2.5.3.8.8 1.2 1.5 1.2.6 0 1.1-.3 1.4-.8.3-.5.5-1.2.5-2" stroke="currentColor" stroke-width="1.3"/><path d="M15.8 3.5c1 .6 1.7 1.5 2 2.8.3 1.2.2 2.8-.1 4.5-.2 1-.4 1.8-.5 2.4" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/><circle cx="9.5" cy="7.5" r="0.8" fill="currentColor"/></svg>',
        // pgAdmin — database with gear
        pgadmin: '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.3"><ellipse cx="12" cy="6" rx="7" ry="3"/><path d="M5 6v5c0 1.66 3.13 3 7 3"/><path d="M19 6v2"/><circle cx="17" cy="15" r="4"/><circle cx="17" cy="15" r="1.5" fill="currentColor" stroke="none"/><path d="M17 10v1.5M17 18.5V20M21 15h-1.5M13 15h-1.5M19.8 12.2l-1 1M14.2 17.8l-1 1M19.8 17.8l-1-1M14.2 12.2l-1-1" stroke-width="1.1"/></svg>',
    };

    // --- Service definitions ---
    var HTTP_SERVICES = [
        { id: "pgadmin",    name: "pgAdmin",        port: 5050,  healthEndpoint: "/api/health/pgadmin" }
    ];

    var TCP_SERVICES = [
        { id: "postgresql", name: "PostgreSQL", port: 5432 }
    ];

    // --- Documentation files ---
    var DOCS = [
        { file: "README.md",               label: "README" },
        { file: "LAN-ACCESS.md",           label: "LAN Access" },
        { file: "MULTI-SERVER.md",         label: "Multi-Server" },
        { file: "REMOTE-ACCESS.md",        label: "Remote Access" },
        { file: "CONTAINER-NETWORKING.md", label: "Networking" },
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
                    var html = marked.parse(md);
                    viewer.innerHTML = typeof DOMPurify !== "undefined" ? DOMPurify.sanitize(html) : html;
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
