(function () {
    "use strict";

    var body = document.body;
    var root = document.documentElement;

    function toggleSidebar(force) {
        var open = typeof force === "boolean" ? force : !body.classList.contains("sidebar-open");
        body.classList.toggle("sidebar-open", open);
    }

    document.querySelectorAll("[data-sidebar-toggle]").forEach(function (button) {
        button.addEventListener("click", function () { toggleSidebar(); });
    });
    document.querySelectorAll("[data-sidebar-close]").forEach(function (overlay) {
        overlay.addEventListener("click", function () { toggleSidebar(false); });
    });

    function cssVar(name) {
        return getComputedStyle(root).getPropertyValue(name).trim();
    }

    function applyTheme(theme) {
        root.setAttribute("data-theme", theme);
        try { localStorage.setItem("mr-theme", theme); } catch (error) { /* storage unavailable */ }
    }

    function currentTheme() {
        return root.getAttribute("data-theme") || "light";
    }

    function toggleTheme() {
        var theme = currentTheme();
        if (theme === "system") {
            theme = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
        }
        applyTheme(theme === "dark" ? "light" : "dark");
    }

    document.querySelectorAll("[data-theme-toggle]").forEach(function (button) {
        button.addEventListener("click", toggleTheme);
    });

    document.querySelectorAll("[data-dismiss]").forEach(function (button) {
        button.addEventListener("click", function () {
            var flash = button.closest(".flash");
            if (flash) flash.remove();
        });
    });

    function focusSearch() {
        var input = document.querySelector('.global-search input[name="q"]') || document.querySelector('input[name="q"]');
        if (input) {
            input.focus();
            input.select();
        }
    }

    function buildHelp() {
        if (document.getElementById("hotkeyHelp")) return;
        var panel = document.createElement("div");
        panel.id = "hotkeyHelp";
        panel.className = "hotkey-help";
        panel.innerHTML =
            '<div class="hotkey-help-card">' +
            '<div class="hotkey-help-head"><strong>Горячие клавиши</strong>' +
            '<button type="button" class="hotkey-help-close">Закрыть</button></div>' +
            '<div class="hotkey-grid">' +
            '<div><kbd>Ctrl</kbd> + <kbd>K</kbd><span>Поиск</span></div>' +
            '<div><kbd>?</kbd><span>Эта подсказка</span></div>' +
            '<div><kbd>N</kbd><span>Новый договор</span></div>' +
            '<div><kbd>C</kbd><span>Новый клиент</span></div>' +
            '<div><kbd>I</kbd><span>Новый инструмент</span></div>' +
            '<div><kbd>R</kbd><span>Новое бронирование</span></div>' +
            '<div><kbd>G</kbd> <kbd>D</kbd><span>Панель</span></div>' +
            '<div><kbd>G</kbd> <kbd>C</kbd><span>Клиенты</span></div>' +
            '<div><kbd>G</kbd> <kbd>I</kbd><span>Инструменты</span></div>' +
            '<div><kbd>G</kbd> <kbd>R</kbd><span>Бронирования</span></div>' +
            '<div><kbd>Alt</kbd> + <kbd>T</kbd><span>Сменить тему</span></div>' +
            '<div><kbd>Esc</kbd><span>Закрыть</span></div>' +
            '</div></div>';
        document.body.appendChild(panel);
        panel.querySelector(".hotkey-help-close").addEventListener("click", function () { panel.remove(); });
        panel.addEventListener("click", function (event) {
            if (event.target === panel) panel.remove();
        });
    }

    function isTyping(target) {
        if (!target) return false;
        var tag = target.tagName;
        return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || target.isContentEditable;
    }

    var lastKey = "";
    var lastKeyAt = 0;
    document.addEventListener("keydown", function (event) {
        if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k") {
            event.preventDefault();
            focusSearch();
            return;
        }
        if (event.altKey && event.key.toLowerCase() === "t") {
            event.preventDefault();
            toggleTheme();
            return;
        }
        if (event.key === "Escape") {
            toggleSidebar(false);
            var help = document.getElementById("hotkeyHelp");
            if (help) help.remove();
            return;
        }
        if (isTyping(event.target) || event.ctrlKey || event.metaKey || event.altKey) return;

        var key = event.key.toLowerCase();
        if (event.key === "?") {
            event.preventDefault();
            buildHelp();
            return;
        }
        if (event.key === "/") {
            event.preventDefault();
            focusSearch();
            return;
        }
        if (key === "g") {
            lastKey = key;
            lastKeyAt = Date.now();
            return;
        }
        if (lastKey === "g" && Date.now() - lastKeyAt < 1200) {
            var routes = { d: "/dashboard", c: "/clients/", i: "/instruments/", r: "/reservations/" };
            if (routes[key]) {
                event.preventDefault();
                window.location.href = routes[key];
            }
            lastKey = "";
            return;
        }
        var direct = { n: "/rentals/new", c: "/clients/new", i: "/instruments/new", r: "/reservations/new" };
        if (direct[key]) {
            event.preventDefault();
            window.location.href = direct[key];
        }
    });

    document.querySelectorAll("[data-demo-user]").forEach(function (chip) {
        chip.addEventListener("click", function () {
            var scope = chip.closest(".auth-card") || document;
            var form = scope.querySelector("form");
            if (!form) return;
            var userInput = form.querySelector('input[name="username"]');
            var passInput = form.querySelector('input[name="password"]');
            if (userInput) userInput.value = chip.dataset.demoUser;
            if (passInput) passInput.value = chip.dataset.demoPass;
            if (userInput) userInput.focus();
        });
    });

    var chartInstances = {};
    function makeChart(id, config) {
        var canvas = document.getElementById(id);
        if (!canvas || typeof Chart === "undefined") return;
        if (chartInstances[id]) chartInstances[id].destroy();
        Chart.defaults.font.family = "Segoe UI, Roboto, Arial, sans-serif";
        Chart.defaults.color = cssVar("--muted") || "#6e758a";
        chartInstances[id] = new Chart(canvas, config);
    }

    function palette(index) {
        var colors = [cssVar("--primary"), cssVar("--accent"), "#06b6d4", "#8b5cf6", "#84cc16", "#f43f5e", "#3b82f6", "#eab308"];
        return colors[index % colors.length] || "#4f46e5";
    }

    function lineConfig(labels, datasets) {
        return {
            type: "line",
            data: { labels: labels, datasets: datasets },
            options: {
                responsive: true,
                maintainAspectRatio: false,
                interaction: { intersect: false, mode: "index" },
                plugins: { legend: { position: "bottom" } },
                scales: {
                    y: { beginAtZero: true, grid: { color: cssVar("--border") } },
                    x: { grid: { display: false } }
                }
            }
        };
    }

    function doughnutConfig(labels, values) {
        return {
            type: "doughnut",
            data: {
                labels: labels,
                datasets: [{
                    data: values,
                    backgroundColor: labels.map(function (label, index) { return palette(index); }),
                    borderWidth: 0
                }]
            },
            options: {
                responsive: true,
                maintainAspectRatio: false,
                cutout: "62%",
                plugins: { legend: { position: "bottom" } }
            }
        };
    }

    function barConfig(labels, values, label) {
        return {
            type: "bar",
            data: {
                labels: labels,
                datasets: [{
                    label: label,
                    data: values,
                    backgroundColor: labels.map(function (item, index) { return palette(index); }),
                    borderRadius: 6
                }]
            },
            options: {
                responsive: true,
                maintainAspectRatio: false,
                plugins: { legend: { display: false } },
                scales: {
                    y: { beginAtZero: true, grid: { color: cssVar("--border") } },
                    x: { grid: { display: false } }
                }
            }
        };
    }

    window.MRCharts = {
        dashboard: function (data) {
            if (!data) return;
            makeChart("revenueChart", lineConfig(data.revenue.labels, [{
                label: "Выручка",
                data: data.revenue.values,
                borderColor: cssVar("--primary"),
                backgroundColor: cssVar("--primary-soft"),
                fill: true,
                tension: 0.35,
                pointRadius: 3
            }]));
            makeChart("categoryChart", doughnutConfig(data.categories.labels, data.categories.values));
            makeChart("statusChart", doughnutConfig(data.statuses.labels, data.statuses.values));
        },
        reports: function (data) {
            if (!data) return;
            makeChart("reportRevenueChart", lineConfig(data.monthly.labels, [
                {
                    label: "Аренда",
                    data: data.monthly.revenue,
                    borderColor: cssVar("--primary"),
                    backgroundColor: cssVar("--primary"),
                    tension: 0.3
                },
                {
                    label: "Пени",
                    data: data.monthly.penalty,
                    borderColor: cssVar("--accent"),
                    backgroundColor: cssVar("--accent"),
                    tension: 0.3
                }
            ]));
            makeChart("reportCategoryChart", doughnutConfig(data.categories.labels, data.categories.values));
            makeChart("reportUtilizationChart", barConfig(data.utilization.labels, data.utilization.values, "Загрузка, %"));
            makeChart("reportFunnelChart", doughnutConfig(data.funnel.labels, data.funnel.values));
        }
    };
})();
